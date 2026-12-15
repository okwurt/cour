import SwiftUI

// M1 settings stub: no TMDB key and no sync yet (both are later
// milestones, per SCOPE.md). What lives here is the app identity, the
// local store's vital signs, and the one destructive action.
struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @State private var confirmingClear = false

    var body: some View {
        NavigationStack {
            List {
                Section("Cour for iOS") {
                    LabeledContent("Version", value: "0.1.0 (M1)")
                    LabeledContent("Bundle", value: "com.okwurt.courios")
                    LabeledContent("Delivery", value: "SideStore")
                }
                Section("On this phone") {
                    LabeledContent("Continue entries", value: "\(store.data.History.count)")
                    LabeledContent("Resume positions", value: "\(store.data.Positions.count)")
                    LabeledContent("Library shelves", value: "\(store.data.Library.count)")
                }
                Section {
                    Text("Sync, TMDB keys and AniSkip arrive in later milestones. Everything in M1 stays on this phone.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Button("Clear History", role: .destructive) {
                        confirmingClear = true
                    }
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Clear history and resume positions?", isPresented: $confirmingClear, titleVisibility: .visible) {
                Button("Clear History", role: .destructive) {
                    store.clearHistory()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}
