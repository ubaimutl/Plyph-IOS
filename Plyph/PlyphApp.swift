import SwiftUI

@main
struct PlyphApp: App {
    @StateObject private var state = AppState()
    @StateObject private var history = HistoryStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(state)
                .environmentObject(history)
                .preferredColorScheme(state.preferredColorScheme)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        state.reload()
                        history.reload()
                    }
                }
        }
    }
}
