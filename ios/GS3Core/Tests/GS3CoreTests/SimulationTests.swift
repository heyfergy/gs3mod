import XCTest
@testable import GS3Core

final class SimulationTests: XCTestCase {
    private func run(_ sim: inout MachineSimulation, seconds: Double, dt: Double = 0.1) {
        for _ in 0..<Int(seconds / dt) { sim.step(dt: dt) }
    }

    func testWarmsUpToSetpoint() {
        var sim = MachineSimulation(seed: 7)
        try? sim.apply(.setPower(true))
        run(&sim, seconds: 300)
        XCTAssertTrue(sim.state.coffeeBoiler.isReady, "coffee at \(sim.state.coffeeBoiler.temperature)")
        XCTAssertTrue(sim.state.steamBoiler.isReady, "steam at \(sim.state.steamBoiler.temperature)")
    }

    func testCannotBrewWhenOff() {
        var sim = MachineSimulation(seed: 7)
        XCTAssertThrowsError(try sim.apply(.startShot))
    }

    func testBrewByWeightLandsNearTargetAndLearns() throws {
        var sim = MachineSimulation(seed: 42, startHot: true)
        var misses: [Double] = []
        for _ in 0..<8 {
            try sim.apply(.startShot)
            run(&sim, seconds: 70)
            XCTAssertNil(sim.state.shot)
            let shot = try XCTUnwrap(sim.state.lastShot)
            XCTAssertEqual(shot.stopReason, .targetWeight)
            misses.append(try XCTUnwrap(shot.error))
        }
        // After a few shots of learning, the cup should land within about a gram.
        for miss in misses.suffix(4) {
            XCTAssertLessThan(abs(miss), 1.2, "misses: \(misses)")
        }
    }

    func testManualStopWithoutBrewByWeight() throws {
        var sim = MachineSimulation(seed: 3, startHot: true)
        try sim.apply(.setBrewByWeightEnabled(false))
        try sim.apply(.startShot)
        run(&sim, seconds: 20)
        XCTAssertEqual(sim.state.shot?.phase, .brewing)
        try sim.apply(.stopShot)
        run(&sim, seconds: 4)
        let shot = try XCTUnwrap(sim.state.lastShot)
        XCTAssertEqual(shot.stopReason, .manual)
        XCTAssertNil(shot.targetWeight)
        XCTAssertEqual(shot.duration, 20, accuracy: 0.15)
    }

    func testRejectsOutOfRangeSettings() {
        var sim = MachineSimulation()
        XCTAssertThrowsError(try sim.apply(.setCoffeeSetpoint(120)))
        XCTAssertThrowsError(try sim.apply(.setTargetWeight(500)))
    }

    func testSimulatedMachineStreamsState() async throws {
        let machine = SimulatedMachine(seed: 1, startHot: true, tick: 0.01)
        var iterator = machine.states().makeAsyncIterator()
        let first = try XCTUnwrap(await iterator.next())
        XCTAssertEqual(first.connection, .connected)
        try await machine.send(.startShot)
        var sawShot = false
        for _ in 0..<20 {
            if let s = await iterator.next(), s.shot != nil { sawShot = true; break }
        }
        XCTAssertTrue(sawShot)
    }
}
