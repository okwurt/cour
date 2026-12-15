import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        NavigationStack {
            Group {
                if store.data.Library.isEmpty {
                    ContentUnavailableView(
                        "Library is empty",
                        systemImage: "books.vertical",
                        description: Text("Shelve a show from its page and it lives here.")
                    )
                } else {
                    List {
                        ForEach(store.data.Library) { entry in
                            NavigationLink(value: GroupRoute(shows: entry.Shows)) {
                                HStack(spacing: 12) {
                                    PosterImage(urlString: entry.Shows.first?.Poster, aspect: 2.0 / 3.0)
                                        .frame(width: 44)
                                        .cornerRadius(4)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.BaseTitle)
                                            .font(.callout.weight(.semibold))
                                        Text(entry.Shows.count == 1 ? "1 entry" : "\(entry.Shows.count) entries")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .onDelete { offsets in
                            for i in offsets {
                                store.removeLibrary(store.data.Library[i].BaseTitle)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Library")
            .navigationDestination(for: GroupRoute.self) { r in
                ShowView(route: r)
            }
            .navigationDestination(for: PlayerRoute.self) { r in
                PlayerView(route: r)
            }
        }
    }
}
