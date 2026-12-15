import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: Store

    @State private var trending: [AniList.Entry] = []
    @State private var trendingError: String? = nil
    @State private var query: String = ""
    @State private var groups: [(key: String, entries: [Resolver.Show])] = []
    @State private var searched = false
    @State private var searching = false
    @State private var searchError: String? = nil
    @State private var openingId: Int? = nil
    @State private var routePath = NavigationPath()

    private let columns = [GridItem(.adaptive(minimum: 108), spacing: 12)]

    var body: some View {
        NavigationStack(path: $routePath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    searchBar
                    if searching {
                        HStack { Spacer(); ProgressView(); Spacer() }
                    } else if searched {
                        searchResults
                    } else {
                        if !store.continueWatching.isEmpty {
                            continueSection
                        }
                        trendingSection
                    }
                }
                .padding(.vertical, 12)
            }
            .navigationTitle("Cour")
            .navigationDestination(for: GroupRoute.self) { r in
                ShowView(route: r)
            }
            .navigationDestination(for: PlayerRoute.self) { r in
                PlayerView(route: r)
            }
            .task {
                if trending.isEmpty { await loadTrending() }
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search anime", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { Task { await runSearch() } }
                if !query.isEmpty {
                    Button {
                        query = ""
                        searched = false
                        groups = []
                        searchError = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            Button("Search") { Task { await runSearch() } }
                .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || searching)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var searchResults: some View {
        if let searchError {
            Text(searchError)
                .font(.callout)
                .foregroundStyle(.red)
                .padding(.horizontal, 16)
        } else if groups.isEmpty {
            Text("Nothing in this layer.")
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                    let base = Franchise.baseOf(g.entries)
                    NavigationLink(value: GroupRoute(shows: g.entries.map { ShowDto.from($0) })) {
                        HStack(spacing: 12) {
                            PosterImage(urlString: base.poster, aspect: 2.0 / 3.0)
                                .frame(width: 52)
                                .cornerRadius(4)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(base.title)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                Text(g.entries.count == 1 ? "1 entry" : "\(g.entries.count) entries")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    Divider().padding(.leading, 80)
                }
            }
        }
    }

    private var continueSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Continue Watching")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(store.continueWatching) { entry in
                        NavigationLink(value: PlayerRoute(
                            title: entry.Title, providerId: entry.ProviderId, ep: entry.Ep,
                            mode: entry.Mode, poster: entry.Poster, anilist: entry.Anilist,
                            episodes: [entry.Ep]
                        )) {
                            VStack(alignment: .leading, spacing: 4) {
                                PosterImage(urlString: entry.Poster, aspect: 16.0 / 9.0)
                                    .frame(width: 168)
                                    .cornerRadius(6)
                                Text(entry.Title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .frame(width: 168, alignment: .leading)
                                Text("Episode \(entry.Ep)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private var trendingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Trending")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 16)
            if let trendingError {
                Text(trendingError)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            } else if trending.isEmpty {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(trending, id: \.anilistId) { entry in
                        Button {
                            Task { await openTrending(entry) }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                PosterImage(urlString: entry.poster, aspect: 2.0 / 3.0)
                                    .cornerRadius(6)
                                    .overlay {
                                        if openingId == entry.anilistId {
                                            ProgressView().tint(.white)
                                        }
                                    }
                                Text(entry.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                if !entry.subLine.isEmpty {
                                    Text(entry.subLine)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(openingId != nil)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func loadTrending() async {
        do {
            trending = try await AniList.fetchTrending()
            trendingError = nil
        } catch {
            trendingError = "Trending is unavailable right now."
        }
    }

    private func runSearch() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        searchError = nil
        do {
            let results = try await Resolver.search(q)
            groups = Franchise.group(results)
            searched = true
        } catch {
            searchError = "\(error)"
            groups = []
            searched = true
        }
        searching = false
    }

    /// Trending rows are AniList entries with no provider id: resolve the
    /// title through Miruro search, consolidate, and open the first group.
    private func openTrending(_ entry: AniList.Entry) async {
        openingId = entry.anilistId
        defer { openingId = nil }
        do {
            let results = try await Resolver.search(entry.title)
            let grouped = Franchise.group(results)
            if let first = grouped.first {
                routePath.append(GroupRoute(shows: first.entries.map { ShowDto.from($0) }))
            }
        } catch {
            searchError = "\(error)"
            searched = true
        }
    }
}
