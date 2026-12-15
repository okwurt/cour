import Foundation

// Small NSRegularExpression helpers so the ports from the Java client read
// close to their sources (Java's Matcher/Pattern idioms map onto these).
enum Rx {
    static func make(_ pattern: String, dotAll: Bool = false) -> NSRegularExpression {
        // Patterns are ported constants; a malformed one is a programmer
        // error and should fail loudly in development, never in release.
        return try! NSRegularExpression(pattern: pattern,
                                        options: dotAll ? [.dotMatchesLineSeparators] : [])
    }

    /// First match's capture groups (index 0 is the whole match); nil when
    /// there is no match. Non-participating groups come back as nil.
    static func firstGroups(_ pattern: String, in s: String, dotAll: Bool = false) -> [String?]? {
        let re = make(pattern, dotAll: dotAll)
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return groups(of: m, in: ns)
    }

    /// Every match's capture groups, in order.
    static func allGroups(_ pattern: String, in s: String, dotAll: Bool = false) -> [[String?]] {
        let re = make(pattern, dotAll: dotAll)
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { groups(of: $0, in: ns) }
    }

    static func groups(of m: NSTextCheckingResult, in ns: NSString) -> [String?] {
        var out: [String?] = []
        for i in 0..<m.numberOfRanges {
            let r = m.range(at: i)
            out.append(r.location == NSNotFound ? nil : ns.substring(with: r))
        }
        return out
    }
}

extension String {
    /// Java String.replaceAll: regex replace over the whole string.
    func replacingRegex(_ pattern: String, with template: String) -> String {
        let re = Rx.make(pattern)
        return re.stringByReplacingMatches(in: self,
                                           range: NSRange(location: 0, length: (self as NSString).length),
                                           withTemplate: template)
    }

    /// Java String.matches: the pattern must cover the whole string.
    func fullMatches(_ pattern: String) -> Bool {
        guard let g = Rx.firstGroups(pattern, in: self) else { return false }
        return g[0] == self
    }

    func containsRegex(_ pattern: String) -> Bool {
        Rx.firstGroups(pattern, in: self) != nil
    }
}
