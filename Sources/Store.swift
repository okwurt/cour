import Foundation
import Combine

// The one store.json, same schema as the PC and Android clients:
//   Settings:  {String: String}
//   Positions: {"<title>\t<ep>": ms}
//   History:   [{Title, Ep, ProviderId, Mode, Poster, Anilist}] newest first
//   Library:   [{BaseTitle, Shows: [{Title, ProviderId, Poster, Anilist}]}]
// Keys are the PascalCase property names, so the file stays interchangeable
// with the other clients (and with cour-sync's state.json mapping in M2).
// M1 keeps the file local, in the app's Documents directory.
struct HistoryEntry: Codable, Equatable, Identifiable {
    var Title: String = ""
    var Ep: String = ""
    var ProviderId: String = ""
    var Mode: String = "sub"
    var Poster: String = ""
    var Anilist: String = ""
    var id: String { "\(ProviderId)|\(Ep)|\(Title)" }
}

struct ShowDto: Codable, Equatable, Hashable {
    var Title: String = ""
    var ProviderId: String = ""
    var Poster: String = ""
    var Anilist: String = ""

    static func from(_ s: Resolver.Show) -> ShowDto {
        ShowDto(Title: s.title, ProviderId: s.providerId, Poster: s.poster ?? "", Anilist: s.anilist ?? "")
    }

    func toShow() -> Resolver.Show {
        let s = Resolver.Show()
        s.title = Title
        s.providerId = ProviderId
        s.poster = Poster.isEmpty ? nil : Poster
        s.anilist = Anilist.isEmpty ? nil : Anilist
        return s
    }
}

struct LibraryEntry: Codable, Equatable, Identifiable {
    var BaseTitle: String = ""
    var Shows: [ShowDto] = []
    var id: String { BaseTitle }
}

struct StoreData: Codable {
    var Settings: [String: String] = [:]
    var Positions: [String: Int] = [:]
    var History: [HistoryEntry] = []
    var Library: [LibraryEntry] = []
}

final class Store: ObservableObject {
    @Published private(set) var data: StoreData

    private let fileURL: URL

    init() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = dir.appendingPathComponent("store.json")
        if let raw = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(StoreData.self, from: raw) {
            data = decoded
        } else {
            data = StoreData()
        }
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let raw = try? encoder.encode(data) {
            try? raw.write(to: fileURL, options: .atomic)
        }
        objectWillChange.send()
    }

    // MARK: Positions

    static func posKey(_ title: String, _ ep: String) -> String { "\(title)\t\(ep)" }

    func position(_ title: String, _ ep: String) -> Int {
        data.Positions[Store.posKey(title, ep)] ?? 0
    }

    func setPosition(_ title: String, _ ep: String, ms: Int) {
        data.Positions[Store.posKey(title, ep)] = ms
        save()
    }

    func clearPosition(_ title: String, _ ep: String) {
        data.Positions.removeValue(forKey: Store.posKey(title, ep))
        save()
    }

    // MARK: History / Continue Watching

    /// Record a watch: the entry moves to the front; Continue holds one
    /// record per show (keyed by provider, as on the other clients).
    func touchHistory(_ e: HistoryEntry) {
        data.History.removeAll { h in
            (!e.ProviderId.isEmpty && h.ProviderId == e.ProviderId) || (h.Title == e.Title && h.Ep == e.Ep)
        }
        data.History.insert(e, at: 0)
        save()
    }

    var continueWatching: [HistoryEntry] { data.History }

    func clearHistory() {
        data.History = []
        data.Positions = [:]
        save()
    }

    // MARK: Library

    func inLibrary(_ baseTitle: String) -> Bool {
        data.Library.contains { $0.BaseTitle == baseTitle }
    }

    func addLibrary(_ entry: LibraryEntry) {
        data.Library.removeAll { $0.BaseTitle == entry.BaseTitle }
        data.Library.insert(entry, at: 0)
        save()
    }

    func removeLibrary(_ baseTitle: String) {
        data.Library.removeAll { $0.BaseTitle == baseTitle }
        save()
    }

    func toggleLibrary(_ entry: LibraryEntry) {
        if inLibrary(entry.BaseTitle) { removeLibrary(entry.BaseTitle) } else { addLibrary(entry) }
    }
}
