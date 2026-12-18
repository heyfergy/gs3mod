import Testing
@testable import GS3Core

@Suite struct SimulationTests {
    private func run(_ sim: inout MachineSimulation, seconds: Double, dt: Double = 0.1) {
        for _ in 0..<Int(seconds / dt) { sim.step(dt: dt) }
    }

    @Test func warmsUpToSetpoint() throws {
        var sim = MachineSimulation(seed: 7)
        try sim.apply(.setPower(true))
        run(&sim, seconds: 300)
        #expect(sim.state.coffeeBoiler.isReady, "coffee at \(sim.state.coffeeBoiler.temperature)")
        #expect(sim.state.steamBoiler.isReady, "steam at \(sim.state.steamBoiler.temperature)")
    }

    @Test func cannotBrewWhenOff() {
        var sim = MachineSimulation(seed: 7)
        #expect(throws: MachineLinkError.self) { try sim.apply(.startShot) }
    }

    @Test func brewByWeightLandsNearTargetAndLearns() throws {
        var sim = MachineSimulation(seed: 42, startHot: true)
        var misses: [Double] = []
        for _ in 0..<8 {
            try sim.apply(.startShot)
            run(&sim, seconds: 70)
            #expect(sim.state.shot == nil)
            let shot = try #require(sim.state.lastShot)
            #expect(shot.stopReason == .targetWeight)
            misses.append(try #require(shot.error))
        }
        // After a few shots of learning, the cup should land within about a gram.
        for miss in misses.suffix(4) {
            #expect(abs(miss) < 1.2, "misses: \(misses)")
        }
    }

    @Test func manualStopWithoutBrewByWeight() throws {
        var sim = MachineSimulation(seed: 3, startHot: true)
        try sim.apply(.setBrewByWeightEnabled(false))
        try sim.apply(.startShot)
        run(&sim, seconds: 20)
        #expect(sim.state.shot?.phase == .brewing)
        try sim.apply(.stopShot)
        run(&sim, seconds: 4)
        let shot = try #require(sim.state.lastShot)
        #expect(shot.stopReason == .manual)
        #expect(shot.targetWeight == nil)
        #expect(abs(shot.duration - 20) < 0.15)
    }

    @Test func rejectsOutOfRangeSettings() {
        var sim = MachineSimulation()
        #expect(throws: MachineLinkError.self) { try sim.apply(.setCoffeeSetpoint(120)) }
        #expect(throws: MachineLinkError.self) { try sim.apply(.setTargetWeight(500)) }
    }

    @Test func simulatedMachineStreamsState() async throws {
        let machine = SimulatedMachine(seed: 1, startHot: true, tick: 0.01)
        var iterator = machine.states().makeAsyncIterator()
        let first = try #require(await iterator.next())
        #expect(first.connection == .connected)
        try await machine.send(.startShot)
        var sawShot = false
        for _ in 0..<20 {
            if let s = await iterator.next(), s.shot != nil { sawShot = true; break }
        }
        #expect(sawShot)
    }
}
