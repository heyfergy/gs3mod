import Foundation

/// Small deterministic random generator so simulator tests are repeatable.
public struct SeededRandom: Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed }

    /// Uniform in 0..<1.
    public mutating func next() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 11) / Double(1 << 53)
    }

    public mutating func uniform(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * next()
    }
}

/// A rough physical model of a GS3 AV with an APEC-style controller and a Bluetooth scale.
///
/// It is a plain value type stepped by `step(dt:)`, so it can be tested without timers.
/// Numbers are tuned to look plausible in the app, not to match a real GS3 exactly.
public struct MachineSimulation: Sendable {
    public private(set) var state: MachineState
    public private(set) var brewByWeight: BrewByWeight

    public var ambient = 22.0
    public var coffeeHeatRate = 0.6      // °C/s with the element on
    public var steamHeatRate = 0.8
    public var coolingRate = 0.002       // per second, × (T − ambient)
    public var hysteresis = 0.2
    public var hardShotLimit = 60.0

    private var random: SeededRandom
    private var cupWeight = 0.0          // true weight in the cup
    private var puckFactor = 1.0         // how fast this shot runs
    private var flowAtStop = 0.0
    private var date: @Sendable () -> Date

    public init(seed: UInt64 = 1, startHot: Bool = false, date: @escaping @Sendable () -> Date = { Date() }) {
        random = SeededRandom(seed: seed)
        self.date = date
        brewByWeight = BrewByWeight()
        let coffeeTemp = startHot ? 93.0 : 22.0
        let steamTemp = startHot ? 123.0 : 22.0
        state = MachineState(
            connection: .connected,
            poweredOn: startHot,
            coffeeBoiler: BoilerState(temperature: coffeeTemp, setpoint: 93, enabled: startHot),
            steamBoiler: BoilerState(temperature: steamTemp, setpoint: 123, enabled: startHot),
            scale: ScaleState(connected: true, name: "BOOKOO_SC Mini (simulated)"),
            brewByWeight: BrewByWeightSettings(enabled: true, targetWeight: brewByWeight.targetWeight,
                                               dripOffset: brewByWeight.dripOffset))
    }

    // MARK: Commands

    public mutating func apply(_ command: MachineCommand) throws {
        switch command {
        case .setPower(let on):
            if !on, state.shot?.phase == .brewing { stopShot(.manual) }
            state.poweredOn = on
            state.coffeeBoiler.enabled = on
            state.steamBoiler.enabled = on
        case .setCoffeeSetpoint(let t):
            guard (80...100).contains(t) else { throw MachineLinkError.rejected("Brew temperature must be 80–100 °C.") }
            state.coffeeBoiler.setpoint = t
        case .setSteamSetpoint(let t):
            guard (110...130).contains(t) else { throw MachineLinkError.rejected("Steam temperature must be 110–130 °C.") }
            state.steamBoiler.setpoint = t
        case .setSteamEnabled(let on):
            guard state.poweredOn else { throw MachineLinkError.rejected("The machine is off.") }
            state.steamBoiler.enabled = on
        case .startShot:
            guard state.poweredOn else { throw MachineLinkError.rejected("The machine is off.") }
            guard state.shot == nil else { throw MachineLinkError.rejected("A shot is already running.") }
            startShot()
        case .stopShot:
            guard state.shot?.phase == .brewing else { throw MachineLinkError.rejected("No shot is running.") }
            stopShot(.manual)
        case .setBrewByWeightEnabled(let on):
            state.brewByWeight.enabled = on
        case .setTargetWeight(let w):
            guard (10...100).contains(w) else { throw MachineLinkError.rejected("Target weight must be 10–100 g.") }
            brewByWeight.targetWeight = w
            syncSettings()
        case .resetDripOffset:
            brewByWeight.dripOffset = BrewByWeight.defaultOffset
            syncSettings()
        }
    }

    // MARK: Time

    public mutating func step(dt: Double) {
        state.coffeeBoiler = stepped(state.coffeeBoiler, rate: coffeeHeatRate, dt: dt)
        state.steamBoiler = stepped(state.steamBoiler, rate: steamHeatRate, dt: dt)
        if state.shot != nil { stepShot(dt: dt) }
    }

    private func stepped(_ input: BoilerState, rate: Double, dt: Double) -> BoilerState {
        var boiler = input
        let on = state.poweredOn && boiler.enabled
        if !on {
            boiler.heating = false
        } else if boiler.temperature < boiler.setpoint - hysteresis {
            boiler.heating = true
        } else if boiler.temperature >= boiler.setpoint {
            boiler.heating = false
        }
        var t = boiler.temperature
        if boiler.heating { t += rate * dt }
        t -= coolingRate * (t - ambient) * dt
        boiler.temperature = t
        return boiler
    }

    private mutating func startShot() {
        cupWeight = 0   // auto-tare
        puckFactor = random.uniform(0.85...1.15)
        let bbwOn = state.brewByWeight.enabled && state.scale.connected
        state.shot = ShotState(phase: .brewing, targetWeight: bbwOn ? brewByWeight.targetWeight : nil)
    }

    private mutating func stopShot(_ reason: StopReason) {
        guard var shot = state.shot else { return }
        shot.phase = .dripping
        shot.stopReason = reason
        shot.stoppedAt = shot.elapsed
        flowAtStop = shot.latest?.flow ?? 0
        state.shot = shot
    }

    private func pressureCurve(_ t: Double) -> Double {
        if t < 4 { return 3 * t / 4 }                 // pre-infusion ramp
        if t < 7 { return 3 + 6 * (t - 4) / 3 }       // ramp to 9 bar
        return max(9 - 0.03 * (t - 7), 7.5)           // slow decline as the puck erodes
    }

    private func flowCurve(_ t: Double) -> Double {
        if t < 5 { return 0 }                          // puck saturating, nothing in the cup
        if t < 8 { return 1.8 * (t - 5) / 3 * puckFactor }
        return (1.8 + 0.03 * (t - 8)) * puckFactor
    }

    private mutating func stepShot(dt: Double) {
        guard var shot = state.shot else { return }
        shot.elapsed += dt
        let t = shot.elapsed
        let flow: Double
        let pressure: Double

        switch shot.phase {
        case .brewing:
            flow = flowCurve(t)
            pressure = pressureCurve(t)
            state.coffeeBoiler.temperature -= 0.05 * flow * dt
        case .dripping:
            let since = t - (shot.stoppedAt ?? t)
            flow = flowAtStop * exp(-since / 0.75)
            pressure = max(0, (shot.latest?.pressure ?? 0) * exp(-dt / 0.3))
        }

        cupWeight += flow * dt
        let reading = ((cupWeight + random.uniform(-0.05...0.05)) * 10).rounded() / 10
        shot.samples.append(ShotSample(time: t, weight: max(0, reading), flow: flow, pressure: pressure))

        if shot.phase == .brewing {
            if shot.targetWeight != nil {
                shot.predictedStop = brewByWeight.predictedStopTime(shot.samples)
                state.shot = shot
                if case .stop(let reason) = brewByWeight.decide(elapsed: t, samples: shot.samples) {
                    stopShot(reason)
                    return
                }
            } else if t >= hardShotLimit {
                state.shot = shot
                stopShot(.timeLimit)
                return
            }
            state.shot = shot
        } else {
            state.shot = shot
            if let stoppedAt = shot.stoppedAt, t - stoppedAt >= brewByWeight.dripDelay {
                finishShot()
            }
        }
    }

    private mutating func finishShot() {
        guard let shot = state.shot, let stoppedAt = shot.stoppedAt, let reason = shot.stopReason else { return }
        let finalWeight = shot.latest?.weight ?? 0
        let offsetUsed = shot.targetWeight == nil ? nil : brewByWeight.dripOffset
        if shot.targetWeight != nil, reason == .targetWeight {
            brewByWeight.learn(finalWeight: finalWeight)
            syncSettings()
        }
        state.lastShot = ShotRecord(
            date: date(), duration: stoppedAt, finalWeight: finalWeight,
            targetWeight: shot.targetWeight, dripOffsetUsed: offsetUsed, stopReason: reason,
            brewTemperature: state.coffeeBoiler.setpoint,
            peakPressure: shot.samples.map(\.pressure).max() ?? 0,
            samples: shot.samples)
        state.shot = nil
    }

    private mutating func syncSettings() {
        state.brewByWeight.targetWeight = brewByWeight.targetWeight
        state.brewByWeight.dripOffset = brewByWeight.dripOffset
    }
}

/// Runs a `MachineSimulation` in real time and streams its state, like a real machine link.
public actor SimulatedMachine: MachineLink {
    private var simulation: MachineSimulation
    private var subscribers: [UUID: AsyncStream<MachineState>.Continuation] = [:]
    private var loop: Task<Void, Never>?
    private let tick: Double
    /// Simulated seconds per real second. Speeds up boiler warm-up in demos.
    public var timeScale: Double

    public init(seed: UInt64 = UInt64(Date().timeIntervalSince1970), startHot: Bool = false,
                tick: Double = 0.1, timeScale: Double = 1) {
        simulation = MachineSimulation(seed: seed, startHot: startHot)
        self.tick = tick
        self.timeScale = timeScale
    }

    public nonisolated func states() -> AsyncStream<MachineState> {
        AsyncStream { continuation in
            let id = UUID()
            continuation.onTermination = { [weak self] _ in
                Task { await self?.unsubscribe(id) }
            }
            Task { await self.subscribe(id, continuation) }
        }
    }

    public func send(_ command: MachineCommand) async throws {
        try simulation.apply(command)
        broadcast()
    }

    public func setTimeScale(_ scale: Double) { timeScale = max(0.1, min(scale, 20)) }

    private func subscribe(_ id: UUID, _ continuation: AsyncStream<MachineState>.Continuation) {
        subscribers[id] = continuation
        continuation.yield(simulation.state)
        if loop == nil { startLoop() }
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
        if subscribers.isEmpty {
            loop?.cancel()
            loop = nil
        }
    }

    private func startLoop() {
        let tick = self.tick
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(tick * 1_000_000_000))
                guard let self else { return }
                await self.advance()
            }
        }
    }

    private func advance() {
        // Shots always run in real time so the brew screen reads naturally;
        // only warm-up is sped up.
        let scale = simulation.state.shot == nil ? timeScale : 1
        simulation.step(dt: tick * scale)
        broadcast()
    }

    private func broadcast() {
        let state = simulation.state
        for continuation in subscribers.values { continuation.yield(state) }
    }
}
