import SwiftUI
import GS3Core

struct HistoryView: View {
    @Environment(MachineStore.self) private var store

    var body: some View {
        NavigationStack {
            Group {
                if store.history.isEmpty {
                    ContentUnavailableView("No shots yet", systemImage: "cup.and.saucer",
                                           description: Text("Shots you pull will show up here."))
                } else {
                    List {
                        ForEach(store.history) { shot in
                            NavigationLink(value: shot.id) { ShotRow(shot: shot) }
                        }
                        .onDelete { store.deleteShots(at: $0) }
                    }
                }
            }
            .navigationTitle("History")
            .navigationDestination(for: UUID.self) { id in
                if let shot = store.history.first(where: { $0.id == id }) {
                    ShotDetailView(shot: shot)
                }
            }
        }
    }
}

private struct ShotRow: View {
    let shot: ShotRecord

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("\(shot.finalWeight.grams) in \(shot.duration.seconds)").font(.headline).monospacedDigit()
                Text(shot.date, format: .dateTime.month().day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let error = shot.error {
                Text(String(format: "%+.1f g", error))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(abs(error) <= 0.5 ? Color.green : Color.orange)
            }
        }
    }
}

struct ShotDetailView: View {
    let shot: ShotRecord

    var body: some View {
        List {
            Section {
                ShotChart(samples: shot.samples, targetWeight: shot.targetWeight)
                    .frame(height: 260)
            }
            Section("Summary") {
                LabeledContent("Yield", value: shot.finalWeight.grams)
                if let target = shot.targetWeight { LabeledContent("Target", value: target.grams) }
                LabeledContent("Time", value: shot.duration.seconds)
                LabeledContent("Peak pressure", value: shot.peakPressure.bar)
                LabeledContent("Brew temperature", value: shot.brewTemperature.celsius)
                if let offset = shot.dripOffsetUsed { LabeledContent("Drip compensation", value: offset.grams) }
                LabeledContent("Stopped by", value: stopText)
            }
        }
        .navigationTitle(Text(shot.date, format: .dateTime.month().day().hour().minute()))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var stopText: String {
        switch shot.stopReason {
        case .targetWeight: return "Brew by weight"
        case .manual: return "You"
        case .timeLimit: return "Time limit"
        }
    }
}
