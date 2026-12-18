import SwiftUI
import GS3Core

struct DashboardView: View {
    @Environment(MachineStore.self) private var store

    var body: some View {
        let state = store.state
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label(state.connection == .connected ? "Simulator connected" : "Not connected",
                              systemImage: state.connection == .connected ? "dot.radiowaves.left.and.right" : "wifi.slash")
                            .foregroundStyle(state.connection == .connected ? Color.green : Color.secondary)
                        Spacer()
                        statusBadge(state)
                    }
                    Toggle(isOn: Binding(get: { state.poweredOn }, set: { store.send(.setPower($0)) })) {
                        Label("Power", systemImage: "power")
                    }
                }

                Section("Coffee boiler") {
                    BoilerRow(boiler: state.coffeeBoiler)
                    Stepper(value: Binding(get: { state.coffeeBoiler.setpoint },
                                           set: { store.send(.setCoffeeSetpoint(($0 * 2).rounded() / 2)) }),
                            in: 80...100, step: 0.5) {
                        Text("Brew temperature \(state.coffeeBoiler.setpoint.celsius)").monospacedDigit()
                    }
                }

                Section("Steam boiler") {
                    BoilerRow(boiler: state.steamBoiler)
                    Toggle("Steam", isOn: Binding(get: { state.steamBoiler.enabled },
                                                  set: { store.send(.setSteamEnabled($0)) }))
                        .disabled(!state.poweredOn)
                    Stepper(value: Binding(get: { state.steamBoiler.setpoint },
                                           set: { store.send(.setSteamSetpoint($0.rounded())) }),
                            in: 110...130, step: 1) {
                        Text("Steam temperature \(state.steamBoiler.setpoint.celsius)").monospacedDigit()
                    }
                }

                Section("Scale") {
                    Label(state.scale.connected ? (state.scale.name ?? "Connected") : "No scale",
                          systemImage: state.scale.connected ? "scalemass.fill" : "scalemass")
                }
            }
            .navigationTitle("GS3")
            .alert("Couldn't do that", isPresented: Binding(get: { store.lastError != nil },
                                                             set: { if !$0 { store.lastError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.lastError ?? "")
            }
        }
    }

    @ViewBuilder private func statusBadge(_ state: MachineState) -> some View {
        if !state.poweredOn {
            Text("Off").badgeStyle(.gray)
        } else if state.shot != nil {
            Text("Brewing").badgeStyle(.orange)
        } else if state.coffeeBoiler.isReady {
            Text("Ready").badgeStyle(.green)
        } else {
            Text("Heating").badgeStyle(.red)
        }
    }
}

private struct BoilerRow: View {
    let boiler: BoilerState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(boiler.temperature.celsius)
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Spacer()
                if boiler.heating {
                    Label("Heating", systemImage: "flame.fill").foregroundStyle(.red).font(.caption)
                } else if boiler.isReady {
                    Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.caption)
                }
            }
            ProgressView(value: min(max((boiler.temperature - 20) / max(boiler.setpoint - 20, 1), 0), 1))
                .tint(boiler.isReady ? Color.green : Color.orange)
        }
        .padding(.vertical, 4)
    }
}

private extension Text {
    func badgeStyle(_ color: Color) -> some View {
        self.font(.caption.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.2), in: Capsule())
            .foregroundStyle(color)
    }
}
