import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        TabView(selection: $state.selectedTab) {
            Tab("Editor", systemImage: "square.and.pencil", value: MainTab.editor) {
                NavigationStack {
                    EditorView()
                }
            }

            Tab("Actions", systemImage: "wand.and.stars", value: MainTab.actions) {
                NavigationStack {
                    ActionsView()
                }
            }

            Tab("History", systemImage: "clock.arrow.circlepath", value: MainTab.history) {
                NavigationStack {
                    HistoryView()
                }
            }

            Tab("Settings", systemImage: "gearshape", value: MainTab.settings) {
                NavigationStack {
                    SettingsView()
                }
            }
        }
        .plyphTabBarMinimizeOnScroll()
        .sheet(
            isPresented: Binding(
                get: { state.activeAuthURL != nil },
                set: { if !$0 { state.cancelChatGptSignIn() } }
            )
        ) {
            if let url = state.activeAuthURL {
                SafariAuthView(url: url)
                    .ignoresSafeArea()
            }
        }
        .alert(
            "Plyph",
            isPresented: Binding(
                get: { !state.errorMessage.isEmpty },
                set: { if !$0 { state.errorMessage = "" } }
            )
        ) {
            Button("OK", role: .cancel) {
                state.errorMessage = ""
            }
        } message: {
            Text(state.errorMessage)
        }
    }
}
