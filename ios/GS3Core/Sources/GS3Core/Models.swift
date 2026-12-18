import Foundation

/// Live state of one boiler.
public struct BoilerState: Codable, Equatable, Sendable {
    public var temperature: Double   // °C
    public var setpoint: Double      // °C
    public var enabled: Bool
    public var heating: Bool

    public init(temperature: Double, setpoint: Double, enabled: Bool, heating: Bool = false) {
        self.temperature = temperature
        self.setpoint = setpoint
        self.enabled = enabled
        self.heating = heating
    }

    /// Within half a degree of the setpoint.
    public var isReady: Bool { enabled && abs(temperature - setpoint) <= 0.5 }
}

/// One reading taken during a shot.
public struct ShotSample: Codable, Equatable, Sendable {
    public var time: Double      // seconds since the shot started
    public var weight: Double    // grams in the cup, as the scale reports it
    public var flow: Double      // g/s into the cup
    public var pressure: Double  // bar at the group

    public init(time: Double, weight: Double, flow: Double, pressure: Double) {
        self.time = time
        self.weight = weight
        self.flow = flow
        self.pressure = pressure
    }
}

public enum ShotPhase: String, Codable, Sendable {
    case brewing     // pump on, brew valve open
    case dripping    // pump off, waiting for the cup to settle before the final weight
}

public enum StopReason: String, Codable, Sendable {
    case targetWeight   // brew-by-weight cut the shot
    case manual         // the user stopped it
    case timeLimit      // hit the maximum shot time
}

/// The shot in progress.
public struct ShotState: Codable, Equatable, Sendable {
    public var phase: ShotPhase
    public var elapsed: Double
    public var samples: [ShotSample]
    public var targetWeight: Double?      // nil when brew-by-weight is off
    public var predictedStop: Double?     // seconds, from the brew-by-weight model
    public var stopReason: StopReason?
    public var stoppedAt: Double?

    public init(phase: ShotPhase = .brewing, elapsed: Double = 0, samples: [ShotSample] = [],
                targetWeight: Double? = nil, predictedStop: Double? = nil,
                stopReason: StopReason? = nil, stoppedAt: Double? = nil) {
        self.phase = phase
        self.elapsed = elapsed
        self.samples = samples
        self.targetWeight = targetWeight
        self.predictedStop = predictedStop
        self.stopReason = stopReason
        self.stoppedAt = stoppedAt
    }

    public var latest: ShotSample? { samples.last }
}

/// A finished shot, kept in history.
public struct ShotRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var duration: Double          // seconds from start to stop
    public var finalWeight: Double       // settled weight after the drip delay
    public var targetWeight: Double?
    public var dripOffsetUsed: Double?
    public var stopReason: StopReason
    public var brewTemperature: Double
    public var peakPressure: Double
    public var samples: [ShotSample]

    public init(id: UUID = UUID(), date: Date, duration: Double, finalWeight: Double,
                targetWeight: Double?, dripOffsetUsed: Double?, stopReason: StopReason,
                brewTemperature: Double, peakPressure: Double, samples: [ShotSample]) {
        self.id = id
        self.date = date
        self.duration = duration
        self.finalWeight = finalWeight
        self.targetWeight = targetWeight
        self.dripOffsetUsed = dripOffsetUsed
        self.stopReason = stopReason
        self.brewTemperature = brewTemperature
        self.peakPressure = peakPressure
        self.samples = samples
    }

    /// Final weight minus target, when there was a target.
    public var error: Double? { targetWeight.map { finalWeight - $0 } }
}

public struct ScaleState: Codable, Equatable, Sendable {
    public var connected: Bool
    public var name: String?

    public init(connected: Bool, name: String? = nil) {
        self.connected = connected
        self.name = name
    }
}

public struct BrewByWeightSettings: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var targetWeight: Double
    public var dripOffset: Double

    public init(enabled: Bool, targetWeight: Double, dripOffset: Double) {
        self.enabled = enabled
        self.targetWeight = targetWeight
        self.dripOffset = dripOffset
    }
}

public enum ConnectionStatus: String, Codable, Sendable {
    case disconnected, connecting, connected
}

/// Everything the app shows about the machine.
public struct MachineState: Codable, Equatable, Sendable {
    public var connection: ConnectionStatus
    public var poweredOn: Bool
    public var coffeeBoiler: BoilerState
    public var steamBoiler: BoilerState
    public var scale: ScaleState
    public var brewByWeight: BrewByWeightSettings
    public var shot: ShotState?
    /// The most recently finished shot. A new `id` means a new shot.
    public var lastShot: ShotRecord?

    public init(connection: ConnectionStatus, poweredOn: Bool, coffeeBoiler: BoilerState,
                steamBoiler: BoilerState, scale: ScaleState, brewByWeight: BrewByWeightSettings,
                shot: ShotState? = nil, lastShot: ShotRecord? = nil) {
        self.connection = connection
        self.poweredOn = poweredOn
        self.coffeeBoiler = coffeeBoiler
        self.steamBoiler = steamBoiler
        self.scale = scale
        self.brewByWeight = brewByWeight
        self.shot = shot
        self.lastShot = lastShot
    }

    public static let disconnected = MachineState(
        connection: .disconnected, poweredOn: false,
        coffeeBoiler: BoilerState(temperature: 0, setpoint: 93, enabled: false),
        steamBoiler: BoilerState(temperature: 0, setpoint: 123, enabled: false),
        scale: ScaleState(connected: false),
        brewByWeight: BrewByWeightSettings(enabled: true, targetWeight: 36, dripOffset: 1.5))
}

/// What the app can ask the machine to do.
public enum MachineCommand: Equatable, Sendable {
    case setPower(Bool)
    case setCoffeeSetpoint(Double)
    case setSteamSetpoint(Double)
    case setSteamEnabled(Bool)
    case startShot
    case stopShot
    case setBrewByWeightEnabled(Bool)
    case setTargetWeight(Double)
    case resetDripOffset
}

public enum MachineLinkError: Error, Equatable, LocalizedError {
    case rejected(String)
    case notConnected

    public var errorDescription: String? {
        switch self {
        case .rejected(let reason): return reason
        case .notConnected: return "Not connected to the machine."
        }
    }
}

/// A connection to a machine: the simulator today, the APEC board later.
public protocol MachineLink: AnyObject, Sendable {
    /// A stream of state snapshots. The current state is sent first.
    func states() -> AsyncStream<MachineState>
    func send(_ command: MachineCommand) async throws
}
