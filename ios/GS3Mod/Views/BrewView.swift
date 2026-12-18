import SwiftUI
import GS3Core

struct BrewView: View {
    @Environment(MachineStore.self) private var store

    var body: some View {
        let state = store.state
        let shot = state.shot
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Readout(value: (shot?.elapsed ?? state.lastShot?.duration ?? 0).seconds, caption: "Time")
                        Readout(value: (shot?.latest?.weight ?? state.lastShot?.finalWeight ?? 0).grams, caption: "Weight")
                        Readout(value: String(format: "%.1f", shot?.latest?.flow ?? 0), caption: "Flow g/s")
                        Readout(value: String(format: "%.1f", shot?.latest?.pressure ?? 0), caption: "Bar")
                    }
                    .padding(.vertical, 8)
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))

                    ShotChart(samples: shot?.samples ?? state.lastShot?.samples ?? [],
                              targetWeight: shot?.targetWeight ?? (shot == nil ? state.lastShot?.targetWeight : nil),
                              predictedStop: shot?.phase == .brewing ? shot?.predictedStop : nil)
                        .frame(height: 260)

                    statusLine(state)

                    brewButton(state)

                    brewByWeightCard(state)
                }
                .padding()
            }
            .navigationTitle("Brew")
        }
    }

    @ViewBuilder private func statusLine(_ state: MachineState) -> some View {
        if let shot = state.shot {
            switch shot.phase {
            case .brewing:
                if let predicted = shot.predictedStop {
                    Text("Brew-by-weight will stop at about \(predicted.seconds)")
                } else if shot.targetWeight != nil {
                    Text("Waiting for the first 10 g to predict the stop…")
                } else {
                    Text("Brewing. Tap Stop when you're done.")
                }
            case .dripping:
                Text("Stopped. Letting the cup settle before the final weight…")
            }
        } else if let last = state.lastShot {
            VStack(spacing: 4) {
                Text("Last shot: \(last.finalWeight.grams) in \(last.duration.seconds)")
                    .font(.headline)
                if let error = last.error {
                    Text(String(format: "%+.1f g from target", error))
                        .foregroundStyle(abs(error) <= 0.5 ? Color.green : Color.orange)
                }
            }
        } else {
            Text(state.poweredOn ? "Ready when you are." : "Turn the machine on to brew.")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func brewButton(_ state: MachineState) -> some View {
        let brewing = state.shot?.phase == .brewing
        Button {
            store.send(brewing ? .stopShot : .startShot)
        } label: {
            Label(brewing ? "Stop" : "Start shot", systemImage: brewing ? "stop.fill" : "play.fill")
                .font(.title3.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .tint(brewing ? Color.red : Color.brown)
        .disabled(!state.poweredOn || state.shot?.phase == .dripping)
    }

    private func brewByWeightCard(_ state: MachineState) -> some View {
        let bbw = state.brewByWeight
        return VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(get: { bbw.enabled }, set: { store.send(.setBrewByWeightEnabled($0)) })) {
                Label("Brew by weight", systemImage: "scalemass")
            }
            Stepper(value: Binding(get: { bbw.targetWeight },
                                   set: { store.send(.setTargetWeight(($0 * 2).rounded() / 2)) }),
                    in: 10...100, step: 0.5) {
                Text("Target \(bbw.targetWeight.grams)").monospacedDigit()
            }
            .disabled(!bbw.enabled)
            Text("Drip compensation: stops \(bbw.dripOffset.grams) early, learned from your last shot.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .disabled(state.shot != nil)
    }
}
