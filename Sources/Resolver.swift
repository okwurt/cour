import Foundation

// Port of Resolver.java. Miruro (miruro.cx) renders its catalog and watch
// data into the page HTML as JS literals; search, episode lists and stream
// sources are scraped from those literals, exactly as on Android.
enum Resolver {
    static let base = "https://miruro.cx"

    final class Show {
        var providerId: String = ""
        var title: String = ""
        var mal: String? = nil
        var anilist: String? = nil
        var poster: String? = nil
    }

    final class Source {
        var server: String = ""
        var streamUrl: String = ""
        var referer: String = ""
        var origin: String = ""
        var subUrl: String = ""
        var subFormat: String = ""
        var provider: String = ""
        // Every English subtitle file this provider offers, best first.
        // Providers ship multiple English tracks (full dialogue, signs-only,
        // SDH captions) and mislabel formats, so the player scores them by
        // parsed cue count instead of trusting the default flag.
        var subCandidates: [String] = []
        func label() -> String { "\(provider) / \(server)" }
    }

    /// One episode's playable row, ranked by buildRows.
    struct PlayRow {
        var server: String
        var meta: String
        var streamUrl: String
        var referer: String
        var origin: String
        var subUrl: String
        var height: Int
        var candidates: [String]
    }

    enum ResolverError: Error, CustomStringConvertible {
        case message(String)
        var description: String {
            switch self { case .message(let m): return m }
        }
    }

    static func search(_ query: String) async throws -> [Show] {
        let html = try await Http.get("\(base)/search?q=\(Http.enc(query))")
        guard let block = Rx.firstGroups("items:\\[(.*?)\\],entityItems:", in: html, dotAll: true)?[1] else {
            throw ResolverError.message("No search data in page (blocked or site changed)")
        }
        var out: [Show] = []
        for part in block.components(separatedBy: "},{id:\"") {
            let s = Show()
            // The id is the value of the leading id:"..." (the split removed
            // the delimiter from every part after the first).
            var idPart = part
            if let r = idPart.range(of: "id:\"") { idPart = String(idPart[r.upperBound...]) }
            guard let end = idPart.firstIndex(of: "\"") else { continue }
            s.providerId = String(idPart[..<end])
            if s.providerId.isEmpty { continue }
            if let en = Rx.firstGroups("english:\"([^\"]+)\"", in: part)?[1] {
                s.title = en
            } else if let ro = Rx.firstGroups("romaji:\"([^\"]*)\"", in: part)?[1] {
                s.title = ro
            } else { continue }
            s.mal = Rx.firstGroups("mal:\\[\"([^\"]+)\"\\]", in: part)?[1] ?? nil
            s.anilist = Rx.firstGroups("anilist:\\[\"([^\"]+)\"\\]", in: part)?[1] ?? nil
            out.append(s)
        }
        if out.isEmpty { throw ResolverError.message("No results found") }
        // Poster art: AniList CDN cover URLs are rendered into the page as
        // .../cover/large/bx<anilistId>-<hash>.jpg — match each show to its art.
        for s in out {
            guard let al = s.anilist, !al.isEmpty else { continue }
            if let poster = Rx.firstGroups("https://[^\"' ]*?/bx\(al)-[^\"' ]+", in: html)?[0] {
                s.poster = poster
            }
        }
        return out
    }

    static func episodes(_ providerId: String) async throws -> [String] {
        let html = try await Http.get("\(base)/watch/\(providerId)/x?ep=1")
        var nums = Set<Double>()
        for g in Rx.allGroups("[,{;]number:([0-9]+(?:\\.[0-9]+)?)|\\.number=([0-9]+(?:\\.[0-9]+)?)", in: html) {
            let v = g[1] ?? g[2]
            if let v, let d = Double(v) { nums.insert(d) }
        }
        let sorted = nums.sorted()
        let out: [String] = sorted.map { d in
            d == d.rounded() ? String(Int(d)) : String(d)
        }
        if out.isEmpty { throw ResolverError.message("No episodes found") }
        return out
    }

    static func media(_ providerId: String, ep: String, mode: String) async throws -> [Source] {
        let html = try await Http.get("\(base)/watch/\(providerId)/x?ep=\(ep)")
        guard let tracks = Rx.firstGroups("tracks:\\[(.*?)\\],config:", in: html, dotAll: true)?[1] else {
            throw ResolverError.message("No sources in page")
        }
        var kinds: [String] = []
        if mode == "dub" { kinds = ["dub"] } else { kinds = ["ssub", "sub", "dub"] }
        for kind in kinds {
            let found = parseTrack(tracks, kind: kind)
            if !found.isEmpty {
                // Subtitles are episode-level: if some providers carry none,
                // borrow the English candidate list from a sibling provider
                // or track instead of leaving those sources silently subless.
                var anySub = "", anyFmt = ""
                var anyCandidates: [String] = []
                for s in found where !s.subUrl.isEmpty {
                    anySub = s.subUrl; anyFmt = s.subFormat; anyCandidates = s.subCandidates
                    break
                }
                if anySub.isEmpty {
                    outer: for other in kinds where other != kind {
                        for s in parseTrack(tracks, kind: other) where !s.subUrl.isEmpty {
                            anySub = s.subUrl; anyFmt = s.subFormat; anyCandidates = s.subCandidates
                            break outer
                        }
                    }
                }
                if !anySub.isEmpty {
                    for s in found where s.subUrl.isEmpty {
                        s.subUrl = anySub; s.subFormat = anyFmt; s.subCandidates = anyCandidates
                    }
                }
                // Episode-level UNION: a provider whose only English file is
                // a signs-only track must not strand the source it serves
                // when a sibling provider carries the full dialogue track.
                // Every source's candidate list becomes the union — own
                // candidates first, then everyone else's, this kind then
                // sibling kinds — and the player's cue-count scoring picks
                // the real track.
                var union: [String] = []
                for s in found { for u in s.subCandidates where !union.contains(u) { union.append(u) } }
                for other in kinds where other != kind {
                    for s in parseTrack(tracks, kind: other) {
                        for u in s.subCandidates where !union.contains(u) { union.append(u) }
                    }
                }
                if !union.isEmpty {
                    for s in found {
                        var merged = s.subCandidates
                        for u in union where !merged.contains(u) { merged.append(u) }
                        s.subCandidates = merged
                        if s.subUrl.isEmpty && !merged.isEmpty { s.subUrl = merged[0] }
                    }
                }
                return found
            }
        }
        throw ResolverError.message("No playable sources found for \(mode)")
    }

    static func parseTrack(_ tracks: String, kind: String) -> [Source] {
        var out: [Source] = []
        guard let start = tracks.range(of: "{track:\"\(kind)\"") else { return out }
        var chunk = String(tracks[start.lowerBound...])
        if let next = chunk.range(of: "{track:\"", range: chunk.index(chunk.startIndex, offsetBy: 10)..<chunk.endIndex) {
            chunk = String(chunk[..<next.lowerBound])
        }
        let provParts = chunk.components(separatedBy: "{provider:\"")
        for pc in provParts.dropFirst() {
            let provider = String(pc.prefix { $0 != "\"" })
            // Subtitles for this provider: collect EVERY English file, the
            // flagged default first, the rest in listed order.
            var subUrl = "", subFormat = ""
            var subCandidates: [String] = []
            if let subs = Rx.firstGroups("subtitles:\\[(.*?)\\]", in: pc)?[1] {
                let entries = subs.components(separatedBy: "},{")
                var defFile = "", defFmt = ""
                for e in entries {
                    guard let lang = Rx.firstGroups("language:\"([^\"]+)\"", in: e)?[1],
                          let file = Rx.firstGroups("file:\"([^\"]+)\"", in: e)?[1] else { continue }
                    let lower = lang.lowercased()
                    if lower == "en" || lower.hasPrefix("en-") || lower == "english" || lower == "eng" {
                        if e.contains("default:true") && defFile.isEmpty {
                            defFile = file
                            defFmt = Rx.firstGroups("format:\"([^\"]+)\"", in: e)?[1] ?? ""
                        } else if !subCandidates.contains(file) {
                            subCandidates.append(file)
                        }
                    }
                }
                if !defFile.isEmpty && !subCandidates.contains(defFile) { subCandidates.insert(defFile, at: 0) }
                if !subCandidates.isEmpty { subUrl = subCandidates[0]; subFormat = defFmt }
            }
            // Servers
            let srvParts = pc.components(separatedBy: "{server:\"")
            for sc in srvParts.dropFirst() {
                let s = Source()
                s.provider = provider
                s.server = String(sc.prefix { $0 != "\"" })
                s.origin = Rx.firstGroups("Origin:\"([^\"]*)\"", in: sc)?[1] ?? ""
                s.referer = Rx.firstGroups("Referer:\"([^\"]*)\"", in: sc)?[1] ?? ""
                guard let url = Rx.firstGroups("streams:\\[\\{url:\"([^\"]+)\"", in: sc)?[1] else { continue }
                s.streamUrl = url
                s.subUrl = subUrl; s.subFormat = subFormat
                s.subCandidates = subCandidates
                out.append(s)
            }
        }
        return out
    }

    /// Inspect a source playlist once: (maxHeightLabel, hasSeparateAudio, isMaster).
    static func masterInfo(_ s: Source) async throws -> (String, Bool, Bool) {
        let pl = try await Http.get(s.streamUrl, referer: s.referer, origin: s.origin)
        let isMaster = pl.contains("#EXT-X-STREAM-INF")
        let sepAudio = pl.contains("TYPE=AUDIO")
        var best = 0
        var max = "default"
        for g in Rx.allGroups("RESOLUTION=[0-9]+x([0-9]+)", in: pl) {
            if let h = g[1], let hgt = Int(h), hgt > best { best = hgt; max = "\(hgt)p" }
        }
        return (max, sepAudio, isMaster)
    }

    /// Parse a master playlist into variants: [(heightLabel, url)].
    static func variants(_ s: Source) async throws -> [(String, String)] {
        var out: [(String, String)] = []
        let pl = try await Http.get(s.streamUrl, referer: s.referer, origin: s.origin)
        if !pl.contains("#EXT-X-STREAM-INF") {
            return [("default", s.streamUrl)]
        }
        let lines = pl.components(separatedBy: "\n")
        for i in lines.indices where lines[i].hasPrefix("#EXT-X-STREAM-INF") {
            var label = "variant"
            if let h = Rx.firstGroups("RESOLUTION=[0-9]+x([0-9]+)", in: lines[i])?[1] {
                label = "\(h)p"
            }
            for k in (i + 1)..<lines.count {
                let u = lines[k].trimmingCharacters(in: .whitespaces)
                if !u.isEmpty && !u.hasPrefix("#") {
                    out.append((label, resolve(u, base: s.streamUrl)))
                    break
                }
            }
        }
        if out.isEmpty { out.append(("default", s.streamUrl)) }
        return out
    }

    static func resolve(_ u: String, base: String) -> String {
        if u.hasPrefix("http") { return u }
        guard let b = URL(string: base), let scheme = b.scheme else { return u }
        if u.hasPrefix("//") { return "\(scheme):\(u)" }
        if u.hasPrefix("/") {
            let port = b.port.map { ":\($0)" } ?? ""
            return "\(scheme)://\(b.host ?? "")\(port)\(u)"
        }
        let dir = base.hasSuffix("/") ? base : String(base[..<(base.lastIndex(of: "/") ?? base.endIndex)])
        let withSlash = dir.hasSuffix("/") ? dir : dir + "/"
        return withSlash + u
    }

    // One episode's playable rows, ranked: subtitles first, then highest
    // quality, then Miruro's own order (the sort is stable, so ties keep it).
    static func buildRows(_ providerId: String, ep: String, mode: String) async throws -> [PlayRow] {
        let sources = try await media(providerId, ep: ep, mode: mode)
        var built: [PlayRow] = []
        for s in sources {
            var quality = "Auto quality"
            var height = 0
            if let mi = try? await masterInfo(s) {
                if mi.0 != "default" { quality = mi.0 }
                let digits = mi.0.filter { $0.isNumber }
                if let h = Int(digits) { height = h }
            }
            let hasSub = !s.subUrl.isEmpty
            let prov = s.provider.isEmpty ? "" : s.provider.prefix(1).uppercased() + s.provider.dropFirst()
            let meta = (prov.isEmpty ? "" : "\(prov)  ·  ") + quality + (hasSub ? "  ·  Subtitles" : "  ·  No subtitles")
            built.append(PlayRow(server: friendlyServer(s.server), meta: meta,
                                 streamUrl: s.streamUrl, referer: s.referer, origin: s.origin,
                                 subUrl: s.subUrl, height: height, candidates: s.subCandidates))
        }
        built.sort { a, b in
            if a.subUrl.isEmpty != b.subUrl.isEmpty { return !a.subUrl.isEmpty }
            return a.height > b.height
        }
        return built
    }

    // Some servers are named by hash (cf01a14a...-cloudflare-1). Nobody
    // needs to read a hash; show the network and its number instead.
    static func friendlyServer(_ name: String) -> String {
        guard let tail = Rx.firstGroups("^[0-9a-f]{16,}-(.+)$", in: name)?[1] else { return name }
        return tail.components(separatedBy: "-")
            .map { p in p.isEmpty ? p : p.prefix(1).uppercased() + p.dropFirst() }
            .joined(separator: " ")
    }
}
