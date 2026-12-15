import SwiftUI

/// Navigation payload for a franchise group (DTOs keep the route Hashable;
/// the view rebuilds Resolver.Shows from them).
struct GroupRoute: Hashable {
    var shows: [ShowDto]
}

struct ShowView: View {
    @EnvironmentObject private var store: Store
    private let group: [Resolver.Show]
    private let base: Resolver.Show

    @State private var selectedProviderId: String
    @State private var mode: String = "sub"
    @State private var episodes: [String] = []
    @State private var meta: AniList.Meta? = nil
    @State private var loadingEpisodes = false
    @State private var errorText: String? = nil

    init(route: GroupRoute) {
        let shows = route.shows.map { $0.toShow() }
        group = shows
        base = shows.isEmpty ? Resolver.Show() : Franchise.baseOf(shows)
        _selectedProviderId = State(initialValue: base.providerId)
    }

    private var selected: Resolver.Show {
        group.first { $0.providerId == selectedProviderId } ?? base
    }

    private var inLibrary: Bool { store.inLibrary(base.title) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if group.count > 1 {
                    entryChips
                }
                Picker("Mode", selection: $mode) {
                    Text("Sub").tag("sub")
                    Text("Dub").tag("dub")
                }
                .pickerStyle(.segmented)

                libraryButton

                if let meta, !meta.genres.isEmpty {
                    Text(meta.genres.joined(separator: "  ·  "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let desc = meta?.description, !desc.isEmpty {
                    Text(desc)
                        .font(.callout)
                        .foregroundStyle(.primary)
                }

                Divider()

                episodeSection
            }
            .padding(.bottom, 24)
        }
        .navigationTitle(base.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: selectedProviderId) {
            await loadSelected()
        }
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            PosterImage(urlString: meta?.banner ?? selected.poster ?? base.poster, aspect: 16.0 / 9.0)
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom, spacing: 12) {
                PosterImage(urlString: meta?.coverXL ?? selected.poster ?? base.poster, aspect: 2.0 / 3.0)
                    .frame(width: 84)
                    .cornerRadius(6)
                VStack(alignment: .leading, spacing: 4) {
                    Text(base.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .shadow(radius: 3)
                    if let meta, !meta.metaLine.isEmpty {
                        Text(meta.metaLine)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.85))
                            .shadow(radius: 3)
                    }
                }
            }
            .padding(12)
        }
    }

    private var entryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(group, id: \.providerId) { entry in
                    let isSel = entry.providerId == selectedProviderId
                    Button {
                        selectedProviderId = entry.providerId
                    } label: {
                        Text(Franchise.shortLabel(base, entry))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(isSel ? Color.accentColor : Color.secondary.opacity(0.18))
                            .foregroundStyle(isSel ? .white : .primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var libraryButton: some View {
        Button {
            let entry = LibraryEntry(BaseTitle: base.title, Shows: group.map { ShowDto.from($0) })
            store.toggleLibrary(entry)
        } label: {
            Label(inLibrary ? "In Library — tap to remove" : "Add to Library",
                  systemImage: inLibrary ? "checkmark.circle.fill" : "plus.circle")
                .font(.callout.weight(.semibold))
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var episodeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Episodes")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 16)
            if loadingEpisodes {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .padding()
            } else if let errorText {
                Text(errorText)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(episodes, id: \.self) { ep in
                        NavigationLink(value: PlayerRoute(
                            title: selected.title,
                            providerId: selected.providerId,
                            ep: ep,
                            mode: mode,
                            poster: selected.poster ?? base.poster ?? "",
                            anilist: selected.anilist ?? base.anilist ?? "",
                            episodes: episodes
                        )) {
                            episodeRow(ep)
                        }
                        Divider().padding(.leading, 16)
                    }
                }
            }
        }
    }

    private func episodeRow(_ ep: String) -> some View {
        HStack(spacing: 12) {
            if let thumb = meta?.episodeThumbs[ep] {
                PosterImage(urlString: thumb, aspect: 16.0 / 9.0)
                    .frame(width: 104)
                    .cornerRadius(4)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Episode \(ep)")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.primary)
                if let t = meta?.episodeTitles[ep], !t.isEmpty {
                    Text(t)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                let pos = store.position(selected.title, ep)
                if pos > 0 {
                    Text("Resume at \(timeLabel(pos))")
                        .font(.caption2)
                        .foregroundStyle(Color.accentColor)
                }
            }
            Spacer()
            Image(systemName: "play.circle")
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func loadSelected() async {
        loadingEpisodes = true
        errorText = nil
        episodes = []
        meta = nil
        let entry = selected
        do {
            episodes = try await Resolver.episodes(entry.providerId)
        } catch {
            errorText = "\(error)"
        }
        loadingEpisodes = false
        let anilistId = entry.anilist ?? base.anilist ?? ""
        if !anilistId.isEmpty, let m = try? await AniList.fetch(anilistId) {
            meta = m
        }
    }

    private func timeLabel(_ ms: Int) -> String {
        let total = max(ms, 0) / 1000
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
