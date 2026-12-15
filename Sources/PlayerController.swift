import Foundation
import AVFoundation

/// Hashable navigation payload for the player (episode lists are plain
/// strings, so routes stay value types).
struct PlayerRoute: Hashable {
    var title: String
    var providerId: String
    var ep: String
    var mode: String
    var poster: String
    var anilist: String
    var episodes: [String]
}

// Owns the AVPlayer, the ranked source rows for the current episode, and
// the subtitle track chosen by the cue-count scoring ported from
// PlayerActivity.loadSubs/fetchAndParseSubs.
@MainActor
final class PlayerController: ObservableObject {
    let player = AVPlayer()

    @Published var cueText: String = ""
    @Published var isPlaying: Bool = false
    @Published var loading: Bool = true
    @Published var status: String = ""
    @Published var rows: [Resolver.PlayRow] = []
    @Published var rowIndex: Int = 0
    @Published var currentEp: String
    @Published var episodes: [String]
    @Published var timeMs: Int = 0
    @Published var durationMs: Int = 0

    let title: String
    let providerId: String
    let mode: String
    let poster: String
    let anilist: String

    private weak var store: Store?
    private var cues: [Subs.Cue] = []
    private var started = false
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var lastSavedMs: Int = -1
    private var pendingSeekMs: Int? = nil
    private var loadTask: Task<Void, Never>?

    init(route: PlayerRoute) {
        title = route.title
        providerId = route.providerId
        mode = route.mode
        poster = route.poster
        anilist = route.anilist
        currentEp = route.ep
        episodes = route.episodes.isEmpty ? [route.ep] : route.episodes
        installObservers()
    }

    func attach(store: Store) { self.store = store }

    private func installObservers() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] t in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.tick(t)
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let item = note.object as? AVPlayerItem,
                  item == self.player.currentItem else { return }
            MainActor.assumeIsolated {
                self.episodeEnded()
            }
        }
    }

    private func tick(_ t: CMTime) {
        guard t.seconds.isFinite else { return }
        let ms = Int(t.seconds * 1000)
        timeMs = ms
        if let item = player.currentItem, item.duration.seconds.isFinite {
            durationMs = Int(item.duration.seconds * 1000)
        }
        isPlaying = player.timeControlStatus == .playing
        cueText = Subs.at(cues, posMs: ms)?.text ?? ""
        if abs(ms - lastSavedMs) >= 5000 {
            lastSavedMs = ms
            store?.setPosition(title, currentEp, ms: ms)
        }
    }

    func start() {
        guard !started else { return }
        started = true
        if episodes.count <= 1 {
            Task { [weak self] in
                guard let self else { return }
                if let eps = try? await Resolver.episodes(providerId), !eps.isEmpty {
                    self.episodes = eps
                }
            }
        }
        loadEpisode(currentEp)
    }

    func loadEpisode(_ ep: String) {
        loadTask?.cancel()
        currentEp = ep
        loading = true
        status = ""
        cues = []
        cueText = ""
        timeMs = 0
        durationMs = 0
        lastSavedMs = -1
        store?.touchHistory(HistoryEntry(Title: title, Ep: ep, ProviderId: providerId,
                                         Mode: mode, Poster: poster, Anilist: anilist))
        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let rows = try await Resolver.buildRows(providerId, ep: ep, mode: mode)
                if Task.isCancelled { return }
                self.rows = rows
                guard let first = rows.first else {
                    self.loading = false
                    self.status = "No playable sources for this episode."
                    return
                }
                self.rowIndex = 0
                self.play(row: first, seekMs: nil)
                await self.loadSubtitles(for: first)
            } catch {
                if Task.isCancelled { return }
                self.loading = false
                self.status = "\(error)"
            }
        }
    }

    func play(row: Resolver.PlayRow, seekMs: Int?) {
        guard let url = URL(string: row.streamUrl) else {
            status = "Bad stream URL."
            loading = false
            return
        }
        var headers: [String: String] = ["User-Agent": Http.ua]
        if !row.referer.isEmpty { headers["Referer"] = row.referer }
        if !row.origin.isEmpty { headers["Origin"] = row.origin }
        let asset = AVURLAsset(url: url, options: [AVURLAssetHTTPHeaderFieldsKey: headers])
        let item = AVPlayerItem(asset: asset)
        pendingSeekMs = seekMs ?? (store?.position(title, currentEp) ?? 0)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .readyToPlay else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                MainActor.assumeIsolated {
                    self.itemReady()
                }
            }
        }
        player.replaceCurrentItem(with: item)
    }

    private func itemReady() {
        loading = false
        if let target = pendingSeekMs {
            pendingSeekMs = nil
            if target > 3000 {
                player.seek(to: CMTime(value: Int64(target), timescale: 1000),
                            toleranceBefore: .zero, toleranceAfter: .zero)
            }
        }
        player.play()
    }

    func switchSource(_ index: Int) {
        guard rows.indices.contains(index), index != rowIndex else { return }
        rowIndex = index
        let row = rows[index]
        cues = []
        cueText = ""
        loading = true
        play(row: row, seekMs: timeMs)
        Task { [weak self] in
            await self?.loadSubtitles(for: row)
        }
    }

    // Score every English candidate by parsed cue count and keep the best.
    // Providers ship signs-only tracks (a dozen cues), SDH captions and full
    // dialogue side by side, and mislabel formats; the flagged default is
    // not always the dialogue track. Dub mode wants the SDH caption track
    // (dense with [sound] cues); Sub mode wants the translation track
    // (almost no bracketed cues). SDH test: >= 40 cues and >= 25% of cue
    // texts containing "[".
    func loadSubtitles(for row: Resolver.PlayRow) async {
        var candidates = row.candidates.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if candidates.isEmpty && !row.subUrl.isEmpty { candidates = [row.subUrl] }
        if candidates.isEmpty { return }
        let wantSdh = mode == "dub"
        var best: [Subs.Cue]? = nil
        var bestMatch: [Subs.Cue]? = nil
        for url in candidates {
            guard let parsed = await fetchAndParseSubs(url, referer: row.referer, origin: row.origin),
                  !parsed.isEmpty else { continue }
            if best == nil || parsed.count > best!.count { best = parsed }
            let bracketed = parsed.filter { $0.text.contains("[") }.count
            let sdh = parsed.count >= 40 && bracketed * 4 >= parsed.count
            if sdh == wantSdh {
                if bestMatch == nil || parsed.count > bestMatch!.count { bestMatch = parsed }
                if parsed.count >= 80 { break }
            }
        }
        let usedMatch = bestMatch != nil
        guard let result = bestMatch ?? best else {
            status = "Subtitle files had no readable cues. Try another source."
            return
        }
        cues = result
        let matched = usedMatch && wantSdh
        status = (matched ? "Dub captions loaded: " : "Subtitles loaded: ") + "\(result.count) cues"
    }

    // Referer fallback chain: some subtitle hosts reject the stream referer
    // but accept the site or no referer, and vice versa. Last entry: the
    // file host's own root domain.
    func fetchAndParseSubs(_ url: String, referer: String, origin: String) async -> [Subs.Cue]? {
        var refererList: [String] = [referer, origin.isEmpty ? "" : origin + "/", "https://miruro.cx/", ""]
        if let u = URL(string: url), let host = u.host {
            let parts = host.components(separatedBy: ".")
            let root = parts.count > 2 ? parts[parts.count - 2] + "." + parts[parts.count - 1] : host
            let selfRef = "\(u.scheme ?? "https")://\(root)/"
            if !refererList.contains(selfRef) { refererList.append(selfRef) }
        }
        var content: String? = nil
        for r in refererList {
            if let c = try? await Http.get(url, referer: r, origin: origin), !c.isEmpty {
                content = c
                break
            }
        }
        guard let content else { return nil }
        if content.contains("#EXTM3U") {
            // HLS subtitle playlist: fetch and merge its VTT segments.
            var parsed: [Subs.Cue] = []
            for line in content.components(separatedBy: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.isEmpty || t.hasPrefix("#") { continue }
                let segUrl = Resolver.resolve(t, base: url)
                if let seg = try? await Http.get(segUrl, referer: referer, origin: origin) {
                    parsed.append(contentsOf: Subs.parse(seg))
                }
            }
            parsed.sort { $0.start < $1.start }
            return parsed
        }
        return Subs.parse(content)
    }

    // MARK: Transport

    func togglePlay() {
        if player.timeControlStatus == .playing { player.pause() } else { player.play() }
    }

    func scrub(toMs ms: Int) {
        player.seek(to: CMTime(value: Int64(ms), timescale: 1000),
                    toleranceBefore: .zero, toleranceAfter: .zero)
    }

    var hasPrev: Bool {
        guard let i = episodes.firstIndex(of: currentEp) else { return false }
        return i > 0
    }

    var hasNext: Bool {
        guard let i = episodes.firstIndex(of: currentEp) else { return false }
        return i < episodes.count - 1
    }

    func prevEpisode() {
        guard let i = episodes.firstIndex(of: currentEp), i > 0 else { return }
        loadEpisode(episodes[i - 1])
    }

    func nextEpisode() {
        guard let i = episodes.firstIndex(of: currentEp), i < episodes.count - 1 else { return }
        loadEpisode(episodes[i + 1])
    }

    private func episodeEnded() {
        store?.clearPosition(title, currentEp)
        if hasNext {
            nextEpisode()
        } else {
            isPlaying = false
        }
    }

    func saveNow() {
        if timeMs > 0 { store?.setPosition(title, currentEp, ms: timeMs) }
    }

    func teardown() {
        saveNow()
        player.pause()
        loadTask?.cancel()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        statusObservation = nil
    }
}
