import Foundation

// Port of AniList.java. AniList's public GraphQL API (no key, no account)
// supplies the real show metadata the streaming pages never carry: banner
// art, genres, score, year, format, episode count, studio and a synopsis.
enum AniList {
    struct Meta {
        var banner: String? = nil
        var coverXL: String? = nil
        var description: String? = nil
        var metaLine: String = ""
        var status: String? = nil
        var nextEp: Int = -1
        var nextAiringAt: Int64 = 0
        var episodeTitles: [String: String] = [:]
        var episodeThumbs: [String: String] = [:]
        var genres: [String] = []
        var studioName: String = ""
        var studioId: Int = 0
        var malId: Int = 0
    }

    /// One trending/genre row, same shape as the Java String[] rows:
    /// (anilistId, english, romaji, poster, year, format, score).
    struct Entry {
        var anilistId: Int = 0
        var english: String = ""
        var romaji: String = ""
        var poster: String = ""
        var year: String = ""
        var format: String = ""
        var score: String = ""
        var title: String { english.isEmpty ? romaji : english }
        var subLine: String {
            [year, format, score.isEmpty ? "" : "\u{2605} \(score)"]
                .filter { !$0.isEmpty }
                .joined(separator: "  \u{B7}  ")
        }
    }

    private static func gql(_ query: String, variables: [String: Any] = [:]) async throws -> [String: Any] {
        let payload: [String: Any] = ["query": query, "variables": variables]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)
        let body = String(data: bodyData, encoding: .utf8) ?? "{}"
        let resp = try await Http.post("https://graphql.anilist.co", body: body)
        let obj = try JSONSerialization.jsonObject(with: Data(resp.utf8))
        guard let dict = obj as? [String: Any] else { throw Http.HttpError.noResponse }
        return dict
    }

    static func fetch(_ anilistId: String) async throws -> Meta {
        guard let id = Int(anilistId.trimmingCharacters(in: .whitespaces)) else {
            throw Http.HttpError.badURL("anilist id \(anilistId)")
        }
        let query = "query($id:Int){Media(id:$id,type:ANIME){"
            + "idMal bannerImage coverImage{extraLarge} description genres averageScore "
            + "seasonYear format episodes duration status "
            + "nextAiringEpisode{episode airingAt} "
            + "streamingEpisodes{title thumbnail} "
            + "studios(isMain:true){nodes{id name}}}}"
        let resp = try await gql(query, variables: ["id": id])
        guard let media = (resp["data"] as? [String: Any])?["Media"] as? [String: Any] else {
            throw Http.HttpError.noResponse
        }
        var m = Meta()
        m.malId = media["idMal"] as? Int ?? 0
        m.banner = media["bannerImage"] as? String
        if let cover = media["coverImage"] as? [String: Any] {
            m.coverXL = cover["extraLarge"] as? String
        }
        if let d = media["description"] as? String {
            m.description = d
                .replacingRegex("(?i)<br\\s*/?>", with: "\n")
                .replacingRegex("<[^>]+>", with: "")
                .replacingOccurrences(of: "~!", with: "")
                .replacingOccurrences(of: "!~", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        m.genres = media["genres"] as? [String] ?? []
        m.status = media["status"] as? String
        if let na = media["nextAiringEpisode"] as? [String: Any] {
            m.nextEp = na["episode"] as? Int ?? -1
            if let at = na["airingAt"] as? Int { m.nextAiringAt = Int64(at) }
        }
        if let seps = media["streamingEpisodes"] as? [[String: Any]] {
            for (i, e) in seps.enumerated() {
                let t = e["title"] as? String ?? ""
                let g = Rx.firstGroups("^Episode\\s+([\\d.]+)\\s*[-\u{2013}:]\\s*(.+)$", in: t)
                let matched = g != nil
                let key = matched ? (g![1] ?? String(i + 1)) : String(i + 1)
                if let thumb = e["thumbnail"] as? String { m.episodeThumbs[key] = thumb }
                if t.isEmpty { continue }
                if matched, let num = g![1], let title = g![2] {
                    m.episodeTitles[num] = title.trimmingCharacters(in: .whitespaces)
                } else {
                    m.episodeTitles[String(i + 1)] = t
                }
            }
        }
        var parts: [String] = []
        if let y = media["seasonYear"] as? Int { parts.append(String(y)) }
        if let f = media["format"] as? String { parts.append(prettyFormat(f)) }
        if let ep = media["episodes"] as? Int { parts.append(ep == 1 ? "1 episode" : "\(ep) episodes") }
        if let sc = media["averageScore"] as? Int { parts.append("\u{2605} \(sc)") }
        if let st = media["status"] as? String { parts.append(prettyStatus(st)) }
        if let studios = media["studios"] as? [String: Any],
           let nodes = studios["nodes"] as? [[String: Any]], let main = nodes.first {
            if let name = main["name"] as? String {
                parts.append(name)
                m.studioName = name
            }
            m.studioId = main["id"] as? Int ?? 0
        }
        m.metaLine = parts.joined(separator: "  \u{B7}  ")
        return m
    }

    /// Batch formats for a franchise group (TV / MOVIE / OVA / ...), one
    /// GraphQL call for the whole group.
    static func formats(_ ids: [Int]) async throws -> [Int: String] {
        var out: [Int: String] = [:]
        if ids.isEmpty { return out }
        let list = ids.map(String.init).joined(separator: ",")
        let query = "query{Page(perPage:50){media(id_in:[\(list)],type:ANIME){id format}}}"
        let resp = try await gql(query)
        let media = ((resp["data"] as? [String: Any])?["Page"] as? [String: Any])?["media"] as? [[String: Any]] ?? []
        for m in media {
            if let id = m["id"] as? Int { out[id] = m["format"] as? String ?? "" }
        }
        return out
    }

    static func normTitle(_ t: String?) -> String {
        (t ?? "").lowercased().replacingRegex("[^a-z0-9]", with: "")
    }

    /// AniList cover for an exact title match (english or romaji), or "" —
    /// the backfill fallback when the provider has no poster.
    static func coverForTitle(_ title: String) async -> String {
        do {
            let query = "query($s:String){Page(perPage:5){media(search:$s,type:ANIME){title{english romaji} coverImage{extraLarge large}}}}"
            let resp = try await gql(query, variables: ["s": title])
            let media = ((resp["data"] as? [String: Any])?["Page"] as? [String: Any])?["media"] as? [[String: Any]] ?? []
            let want = normTitle(title)
            for m in media {
                let t = m["title"] as? [String: Any]
                if want != normTitle(t?["english"] as? String) && want != normTitle(t?["romaji"] as? String) { continue }
                guard let c = m["coverImage"] as? [String: Any] else { continue }
                let url = (c["extraLarge"] as? String) ?? ""
                if !url.isEmpty { return url }
                let large = (c["large"] as? String) ?? ""
                if !large.isEmpty { return large }
            }
        } catch { /* fallback stays empty */ }
        return ""
    }

    /// Home-page suggestions: what's trending on AniList right now.
    static func fetchTrending() async throws -> [Entry] {
        try await page(args: "sort:TRENDING_DESC,isAdult:false", perPage: 12)
    }

    /// One genre's most popular shows, same row shape as fetchTrending.
    static func fetchGenre(_ genre: String) async throws -> [Entry] {
        try await page(args: "sort:POPULARITY_DESC,isAdult:false,genre_in:[\"\(genre)\"]", perPage: 15)
    }

    private static func page(args: String, perPage: Int) async throws -> [Entry] {
        let query = "{Page(perPage:\(perPage)){media(type:ANIME,\(args)){"
            + "id title{english romaji} coverImage{large} seasonYear format averageScore}}}"
        let resp = try await gql(query)
        guard let media = ((resp["data"] as? [String: Any])?["Page"] as? [String: Any])?["media"] as? [[String: Any]] else {
            throw Http.HttpError.noResponse
        }
        return media.map { m in
            var e = Entry()
            e.anilistId = m["id"] as? Int ?? 0
            let t = m["title"] as? [String: Any]
            e.english = t?["english"] as? String ?? ""
            e.romaji = t?["romaji"] as? String ?? ""
            if let cover = m["coverImage"] as? [String: Any] {
                e.poster = cover["large"] as? String ?? ""
            }
            if let y = m["seasonYear"] as? Int { e.year = String(y) }
            if let f = m["format"] as? String { e.format = prettyFormat(f) }
            if let sc = m["averageScore"] as? Int { e.score = String(sc) }
            return e
        }
    }

    static func prettyFormat(_ f: String) -> String {
        switch f {
        case "TV": return "TV"
        case "TV_SHORT": return "TV Short"
        case "MOVIE": return "Movie"
        case "SPECIAL": return "Special"
        case "OVA": return "OVA"
        case "ONA": return "ONA"
        case "MUSIC": return "Music"
        default: return f
        }
    }

    static func prettyStatus(_ s: String) -> String {
        switch s {
        case "FINISHED": return "Finished"
        case "RELEASING": return "Airing now"
        case "NOT_YET_RELEASED": return "Not yet aired"
        case "CANCELLED": return "Cancelled"
        default: return s
        }
    }
}
