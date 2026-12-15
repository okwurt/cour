import SwiftUI

@main
struct CourApp: App {
    @StateObject private var store = Store()

    /// Cour gold (#F2B134) — "gold means selected" across every client.
    private static let gold = Color(red: 0.949, green: 0.694, blue: 0.204)

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .tint(Self.gold)
        }
    }
}
