import SwiftUI

@main
struct GS3ModApp: App {
    @State private var store = MachineStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .task { store.connect() }
        }
    }
}

struct ContentView: View {
    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Machine", systemImage: "cup.and.saucer.fill") }
            BrewView()
                .tabItem { Label("Brew", systemImage: "drop.fill") }
            HistoryView()
                .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .tint(.brown)
    }
}
