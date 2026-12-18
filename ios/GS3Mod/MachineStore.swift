import Foundation
import Observation
import GS3Core

/// App-wide model: holds the machine link, the latest state and shot history.
@MainActor
@Observable
final class MachineStore {
    private(set) var state: MachineState = .disconnected
    private(set) var history: [ShotRecord] = []
    var lastError: String?

    /// Simulator speed for boiler warm-up (shots always run in real time).
    var simulatorSpeed: Double = 10 {
        didSet { Task { await simulator?.setTimeScale(simulatorSpeed) } }
    }

    private var link: MachineLink?
    private var simulator: SimulatedMachine?
    private var streamTask: Task<Void, Never>?
    private let historyURL: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        historyURL = docs.appendingPathComponent("shot-history.json")
        loadHistory()
    }

    /// Connect to the simulator. The APEC board link plugs in here once hardware arrives.
    func connect() {
        guard link == nil else { return }
        let sim = SimulatedMachine(timeScale: simulatorSpeed)
        simulator = sim
        link = sim
        streamTask = Task { [weak self] in
            for await snapshot in sim.states() {
                self?.receive(snapshot)
            }
        }
    }

    func send(_ command: MachineCommand) {
        guard let link else { lastError = MachineLinkError.notConnected.errorDescription; return }
        Task {
            do {
                try await link.send(command)
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    func deleteShots(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        saveHistory()
    }

    private func receive(_ snapshot: MachineState) {
        if let shot = snapshot.lastShot, shot.id != state.lastShot?.id, !history.contains(where: { $0.id == shot.id }) {
            history.insert(shot, at: 0)
            saveHistory()
        }
        state = snapshot
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        history = (try? decoder.decode([ShotRecord].self, from: data)) ?? []
    }

    private func saveHistory() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(history) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }
}
