import Foundation

// Port of Franchise.java. Groups search results into franchises: seasons,
// movies and OVAs of one show collapse into a single entry. Miruro gives
// no relation data, so this is title heuristics — a shared "Franchise:"
// prefix when several results share one, otherwise the title with its
// season suffix stripped, then prefix, stem and containment merges.
enum Franchise {
    typealias Show = Resolver.Show

    static func norm(_ t: String) -> String {
        t.lowercased()
            .replacingRegex("[^a-z0-9 ]", with: " ")
            .replacingRegex("\\s+", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    static func seasonStrip(_ n: String) -> String {
        var s = n
        // Cut at a season marker wherever it sits: "Season 2" at the end
        // or mid-title ("Season 2 -Arise from the Shadow-") both go.
        s = s.replacingRegex("\\s+season\\s+\\d+.*$", with: "")
        s = s.replacingRegex("\\s+\\d+(st|nd|rd|th) season.*$", with: "")
        s = s.replacingRegex("\\s+\\d+(st|nd|rd|th) cour$", with: "")
        s = s.replacingRegex("\\s+(ii|iii|iv|v|vi)$", with: "")
        s = s.replacingRegex("\\s+\\d+$", with: "")
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func keyOf(_ s: Show, colonCounts: [String: Int]) -> String {
        if let colon = s.title.firstIndex(of: ":"), colon > s.title.startIndex {
            let prefix = String(s.title[..<colon])
            // Java: index of ':' must be > 3 (chars from the start).
            if s.title.distance(from: s.title.startIndex, to: colon) > 3 {
                // Spaces squashed so "Umamusume:" and "Uma Musume:" land together.
                let kb = norm(prefix).replacingOccurrences(of: " ", with: "")
                if (colonCounts[kb] ?? 0) > 1 { return "fr:" + kb }
            }
        }
        return "t:" + seasonStrip(norm(s.title))
    }

    /// Ordered groups (insertion order preserved, as in the Java
    /// LinkedHashMap): [(groupKey, entries)] with entries sorted.
    static func group(_ shows: [Show]) -> [(key: String, entries: [Show])] {
        var colonCounts: [String: Int] = [:]
        for s in shows {
            guard let colon = s.title.firstIndex(of: ":") else { continue }
            if s.title.distance(from: s.title.startIndex, to: colon) > 3 {
                let k = norm(String(s.title[..<colon])).replacingOccurrences(of: " ", with: "")
                colonCounts[k, default: 0] += 1
            }
        }
        var order: [String] = []
        var map: [String: [Show]] = [:]
        func put(_ key: String, _ s: Show) {
            if map[key] == nil { order.append(key); map[key] = [] }
            map[key]?.append(s)
        }
        for s in shows { put(keyOf(s, colonCounts: colonCounts), s) }

        // Prefix merge: a plain base title absorbs longer titles that begin
        // with it word-for-word.
        do {
            var rep: [String: String] = [:]
            for k in order { rep[k] = seasonStrip(norm(baseOf(map[k]!).title)) }
            let keys = order.sorted { (rep[$0] ?? "").components(separatedBy: " ").count < (rep[$1] ?? "").components(separatedBy: " ").count }
            var gone = Set<String>()
            for lk in keys {
                if gone.contains(lk) { continue }
                let lr = rep[lk] ?? ""
                for sk in keys {
                    if sk == lk || gone.contains(sk) { continue }
                    let sr = rep[sk] ?? ""
                    if sr.count >= 4 && (lr == sr || lr.hasPrefix(sr + " ")) {
                        map[sk]?.append(contentsOf: map[lk] ?? [])
                        map.removeValue(forKey: lk)
                        order.removeAll { $0 == lk }
                        gone.insert(lk)
                        break
                    }
                }
            }
        }
        // Stem merge: groups whose base titles share at least 5 opening
        // words covering at least two thirds of the shorter title.
        do {
            var rep2: [String: [String]] = [:]
            for k in order {
                let r = seasonStrip(norm(baseOf(map[k]!).title))
                rep2[k] = r.isEmpty ? [] : r.components(separatedBy: " ")
            }
            let keys2 = order
            var gone2 = Set<String>()
            for lk in keys2 {
                if gone2.contains(lk) { continue }
                for sk in keys2 {
                    if sk == lk || gone2.contains(sk) { continue }
                    let a = rep2[lk] ?? [], b = rep2[sk] ?? []
                    var common = 0
                    while common < a.count && common < b.count && a[common] == b[common] { common += 1 }
                    let shorter = min(a.count, b.count)
                    if common >= 5 && common * 3 >= shorter * 2 {
                        map[sk]?.append(contentsOf: map[lk] ?? [])
                        map.removeValue(forKey: lk)
                        order.removeAll { $0 == lk }
                        gone2.insert(lk)
                        break
                    }
                }
            }
        }
        // Containment merge: when one group's base title (at least 4 words,
        // word boundaries) appears whole inside another group's titles, the
        // embedding group joins the embedded one.
        do {
            var rep3: [String: String] = [:]
            for k in order { rep3[k] = " " + seasonStrip(norm(baseOf(map[k]!).title)) + " " }
            let keys3 = order
            var gone3 = Set<String>()
            for lk in keys3 {
                if gone3.contains(lk) { continue }
                for sk in keys3 {
                    if sk == lk || gone3.contains(sk) { continue }
                    let anchor = rep3[sk] ?? ""
                    if anchor.trimmingCharacters(in: .whitespaces).components(separatedBy: " ").count < 4 { continue }
                    var embeds = false
                    for e in map[lk] ?? [] {
                        if (" " + norm(e.title) + " ").contains(anchor) { embeds = true; break }
                    }
                    if embeds {
                        map[sk]?.append(contentsOf: map[lk] ?? [])
                        map.removeValue(forKey: lk)
                        order.removeAll { $0 == lk }
                        gone3.insert(lk)
                        break
                    }
                }
            }
        }
        var out: [(key: String, entries: [Show])] = []
        for k in order {
            var entries = map[k] ?? []
            sortEntries(&entries)
            out.append((key: k, entries: entries))
        }
        return out
    }

    // Canonical order for a franchise group: main-line seasons first,
    // numerically (a season's second cour rides at N.5), then everything
    // else by AniList id, which tracks air order closely enough.
    static func sortEntries(_ g: inout [Show]) {
        let base = baseOf(g)
        g.sort { a, b in
            let na = seasonOf(shortLabel(base, a))
            let nb = seasonOf(shortLabel(base, b))
            let ta = na >= 0 ? 0 : 1, tb = nb >= 0 ? 0 : 1
            if ta != tb { return ta < tb }
            if na != nb { return na < nb }
            let ia = idOf(a), ib = idOf(b)
            let ka = ia == 0 ? Int.max : ia, kb = ib == 0 ? Int.max : ib
            if ka != kb { return ka < kb }
            return a.title < b.title
        }
    }

    static let mainline = "\u{1}main"

    // Which series inside a franchise an entry belongs to. Pure season
    // markers are the main line; a named entry keeps its stem with
    // cour/part suffixes stripped.
    static func seriesKey(_ base: Show, _ s: Show) -> String {
        let lab = shortLabel(base, s)
        if lab.fullMatches("(?i)Season \\d+") || lab.fullMatches("(?i)S\\d+( \u{B7} .*)?") { return mainline }
        var k = lab.replacingRegex("(?i)\\s+\\d+(st|nd|rd|th)\\s+Cour$", with: "")
        k = k.replacingRegex("(?i)\\s+Cour\\s+\\d+$", with: "")
        k = k.replacingRegex("(?i)\\s+Part\\s+\\d+$", with: "")
        k = k.replacingRegex("(?i)\\s+Season\\s+\\d+$", with: "")
        k = k.replacingRegex("(?i)\\s+S\\d+$", with: "")
        k = k.trimmingCharacters(in: .whitespaces)
        if k.isEmpty || base.title.lowercased().hasSuffix(k.lowercased()) { return mainline }
        return k
    }

    // Display name for the main line: the base title minus the prefix
    // every entry in the group shares.
    static func mainlineName(_ g: [Show]) -> String {
        let base = baseOf(g)
        var prefix = Array(g[0].title)
        for sh in g {
            let t = Array(sh.title)
            var cut = 0
            while cut < prefix.count && cut < t.count && prefix[cut] == t[cut] { cut += 1 }
            prefix = Array(prefix[..<cut])
        }
        var prefixStr = String(prefix)
        prefixStr = prefixStr.replacingRegex("[\\s:\\-\u{2013}\u{2014}]+$", with: "")
        var name = String(base.title.dropFirst(prefixStr.count))
        name = name.replacingRegex("^[\\s:\\-\u{2013}\u{2014}]+", with: "")
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? base.title : name
    }

    static func seasonOf(_ label: String) -> Double {
        if label == "Season 1" { return 1 }
        guard let g = Rx.firstGroups("^S(\\d+)(\\s| \u{B7}|$)", in: label), let nStr = g[1], var n = Double(nStr) else { return -1 }
        if label.containsRegex("(?i)\\bcour\\b") { n += 0.5 }
        return n
    }

    // The plainest entry in a group: no season suffix; among equals the
    // earliest AniList id, else shortest title.
    static func baseOf(_ g: [Show]) -> Show {
        var best = g[0]
        for s in g {
            let sPlain = seasonStrip(norm(s.title)) == norm(s.title)
            let bPlain = seasonStrip(norm(best.title)) == norm(best.title)
            if sPlain && !bPlain { best = s }
            else if sPlain == bPlain {
                let sId = idOf(s), bId = idOf(best)
                if sId > 0 && bId > 0 { if sId < bId { best = s } }
                else if s.title.count < best.title.count { best = s }
            }
        }
        return best
    }

    static func idOf(_ s: Show) -> Int {
        if let al = s.anilist, !al.trimmingCharacters(in: .whitespaces).isEmpty,
           let v = Int(al.trimmingCharacters(in: .whitespaces)) { return v }
        if let poster = s.poster, let g = Rx.firstGroups("/bx(\\d+)-", in: poster), let idStr = g[1], let v = Int(idStr) {
            return v
        }
        return 0
    }

    // Short label for one entry inside its group: "S2", "Cinderella Gray",
    // "Beginning of a New Era". The base entry itself reads "Season 1".
    static func shortLabel(_ base: Show, _ s: Show) -> String {
        if s.title == base.title { return "Season 1" }
        let t = Array(s.title), b = Array(base.title)
        var cut = 0
        while cut < t.count && cut < b.count && t[cut] == b[cut] { cut += 1 }
        var rest = String(t[cut...])
        rest = rest.replacingRegex("^[\\s:\\-]+", with: "")
        rest = rest.replacingRegex("[\u{2013}\u{2014}-]+$", with: "")
        rest = rest.trimmingCharacters(in: .whitespaces)
        if rest.isEmpty { rest = s.title }
        if !rest.isEmpty { rest = rest.prefix(1).uppercased() + rest.dropFirst() }
        if let g = Rx.firstGroups("(?i)^season\\s+(\\d+)$", in: rest), let n = g[1] {
            return "S\(n)"
        }
        if let g = Rx.firstGroups("(?i)^season\\s+(\\d+)\\s*[-\u{2013}\u{2014}:]?\\s*(.+)$", in: rest),
           let n = g[1], let tail = g[2] {
            let cleaned = tail.replacingRegex("[\u{2013}\u{2014}-]+$", with: "").trimmingCharacters(in: .whitespaces)
            return "S\(n) \u{B7} \(cleaned)"
        }
        if let g = Rx.firstGroups("(?i)^(.+?)\\s+season\\s+(\\d+)$", in: rest), let head = g[1], let n = g[2] {
            return "\(head) S\(n)"
        }
        return rest
    }
}
