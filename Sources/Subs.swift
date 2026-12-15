import Foundation

// Port of Subs.java. Parses VTT, SRT and ASS/SSA subtitle files into cues.
// Providers mislabel formats (ASS shipped as "vtt"), so the content is
// sniffed, never the label — same rule as the Android client.
enum Subs {
    struct Cue: Equatable {
        var start: Int // ms
        var end: Int   // ms
        var text: String
    }

    static func parse(_ content: String?) -> [Cue] {
        guard let content else { return [] }
        let norm = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        if norm.contains("[Events]") || norm.contains("\nDialogue:") {
            let ass = parseAss(norm)
            if !ass.isEmpty { return ass }
        }
        // VTT and SRT share the "start --> end" cue shape once headers are skipped.
        let pattern = "(\\d{1,2}:\\d{2}:\\d{2}[.,]\\d{1,3}|\\d{1,2}:\\d{2}[.,]\\d{1,3})\\s+-->\\s+(\\d{1,2}:\\d{2}:\\d{2}[.,]\\d{1,3}|\\d{1,2}:\\d{2}[.,]\\d{1,3})"
        let re = Rx.make(pattern)
        let ns = norm as NSString
        let matches = re.matches(in: norm, range: NSRange(location: 0, length: ns.length))
        var out: [Cue] = []
        for (i, m) in matches.enumerated() {
            let from = m.range.location + m.range.length
            var to = ns.length
            if i + 1 < matches.count {
                to = backToTextStart(ns, arrowStart: matches[i + 1].range.location)
            }
            if to <= from { continue }
            var raw = ns.substring(with: NSRange(location: from, length: to - from))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // drop trailing cue index numbers of the next SRT cue
            raw = raw.replacingRegex("\\n\\d+\\s*$", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            let text = clean(raw)
            if text.isEmpty { continue }
            let start = toMs(ns.substring(with: m.range(at: 1)))
            let end = toMs(ns.substring(with: m.range(at: 2)))
            out.append(Cue(start: start, end: end, text: text))
        }
        out.sort { $0.start < $1.start }
        return out
    }

    // ASS/SSA: Dialogue: Layer,Start,End,Style,Name,MarginL,MarginR,MarginV,Effect,Text
    // Times are H:MM:SS.cc (centiseconds). Text may contain {\override} tags,
    // \N line breaks and \h hard spaces, all stripped or converted here.
    static func parseAss(_ norm: String) -> [Cue] {
        var out: [Cue] = []
        for line in norm.components(separatedBy: "\n") {
            let l = line.trimmingCharacters(in: .whitespaces)
            guard l.hasPrefix("Dialogue:") else { continue }
            let body = String(l.dropFirst("Dialogue:".count)).trimmingCharacters(in: .whitespaces)
            // Split into at most 10 fields; the text field keeps its commas.
            var fields: [String] = []
            var rest = body
            for _ in 0..<9 {
                guard let idx = rest.firstIndex(of: ",") else { break }
                fields.append(String(rest[..<idx]))
                rest = String(rest[rest.index(after: idx)...])
            }
            fields.append(rest)
            guard fields.count >= 10 else { continue }
            let start = assTime(fields[1].trimmingCharacters(in: .whitespaces))
            let end = assTime(fields[2].trimmingCharacters(in: .whitespaces))
            if end <= start { continue }
            var text = fields[9].replacingRegex("\\{[^}]*\\}", with: "")
            text = text.replacingOccurrences(of: "\\N", with: "\n")
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\h", with: " ")
            text = clean(text)
            if text.isEmpty { continue }
            out.append(Cue(start: start, end: end, text: text))
        }
        out.sort { $0.start < $1.start }
        return out
    }

    static func assTime(_ t: String) -> Int {
        let parts = t.components(separatedBy: ":")
        guard parts.count == 3,
              let h = Int(parts[0]), let min = Int(parts[1]),
              let sec = Double(parts[2]) else { return 0 }
        return h * 3_600_000 + min * 60_000 + Int(sec * 1000)
    }

    /// The text of a cue ends where the next cue's index/timestamp begins.
    static func backToTextStart(_ s: NSString, arrowStart: Int) -> Int {
        // SRT cue index sits on its own line just before the timestamp line
        let before = s.substring(to: max(0, arrowStart - 1)) as NSString
        let nl = before.lastIndex(of: "\n")
        if nl < 0 { return arrowStart }
        let prevBefore = s.substring(to: max(0, nl - 1)) as NSString
        let lineStart = prevBefore.lastIndex(of: "\n") + 1
        let between = s.substring(with: NSRange(location: lineStart, length: nl - lineStart))
            .trimmingCharacters(in: .whitespaces)
        if between.fullMatches("\\d+") { return lineStart }
        return arrowStart
    }

    static func clean(_ raw: String) -> String {
        var t = raw.replacingRegex("<[^>]+>", with: "") // keep the words, drop <i>/<b>/font tags
        t = t.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
        var lines: [String] = []
        for line in t.components(separatedBy: "\n") {
            let l = line.trimmingCharacters(in: .whitespaces)
            if !l.isEmpty { lines.append(l) }
        }
        return lines.joined(separator: "\n")
    }

    static func toMs(_ t: String) -> Int {
        let parts = t.replacingOccurrences(of: ",", with: ".").components(separatedBy: ":")
        if parts.count == 3 {
            guard let h = Int(parts[0]), let min = Int(parts[1]), let sec = Double(parts[2]) else { return 0 }
            return h * 3_600_000 + min * 60_000 + Int(sec * 1000)
        } else if parts.count == 2 {
            guard let min = Int(parts[0]), let sec = Double(parts[1]) else { return 0 }
            return min * 60_000 + Int(sec * 1000)
        }
        return 0
    }

    /// The cue on screen at posMs (binary search, as in Subs.at).
    static func at(_ cues: [Cue], posMs: Int) -> Cue? {
        var lo = 0, hi = cues.count - 1, ans = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if cues[mid].start <= posMs { ans = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        if ans >= 0 && posMs <= cues[ans].end { return cues[ans] }
        return nil
    }
}

private extension NSString {
    func lastIndex(of needle: String) -> Int {
        let r = range(of: needle, options: .backwards)
        return r.location == NSNotFound ? -1 : r.location
    }
}
