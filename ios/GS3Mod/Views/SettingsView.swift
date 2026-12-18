import SwiftUI
import GS3Core

struct SettingsView: View {
    @Environment(MachineStore.self) private var store

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Machine", value: "Simulator")
                    LabeledContent("APEC board", value: "Not available yet")
                } header: {
                    Text("Connection")
                } footer: {
                    Text("The app runs against a simulated GS3 until the APEC controller board is installed.")
                }

                Section {
                    VStack(alignment: .leading) {
                        Text("Warm-up speed: \(Int(store.simulatorSpeed))×")
                        Slider(value: $store.simulatorSpeed, in: 1...20, step: 1)
                    }
                } header: {
                    Text("Simulator")
                } footer: {
                    Text("Speeds up boiler heating so you don't wait 20 minutes. Shots always run in real time.")
                }

                Section {
                    LabeledContent("Current drip compensation", value: store.state.brewByWeight.dripOffset.grams)
                    Button("Reset drip compensation", role: .destructive) {
                        store.send(.resetDripOffset)
                    }
                } header: {
                    Text("Brew by weight")
                } footer: {
                    Text("Learned after each shot from how much the cup gained after the pump stopped. Reset it after changing cups, baskets or grind a lot.")
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                    Link("gs3mod on GitHub", destination: URL(string: "https://github.com/heyfergy/gs3mod")!)
                }
            }
            .navigationTitle("Settings")
        }
    }
}
