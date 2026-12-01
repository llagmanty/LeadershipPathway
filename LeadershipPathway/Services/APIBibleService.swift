import Foundation

/// Loads NBLA (Nueva Biblia de las Américas) memory-verse text from API.Bible.
///
/// The API key is read from `APIBibleKey.txt` in the app bundle; that file is kept out of git. The
/// key's account needs the NBLA added to its Bibles (free for non-commercial apps on the Starter plan).
/// API.Bible's rules: show the copyright next to the text, cache fewer than 500 consecutive verses,
/// and refresh the cache at least every 14 days.
@MainActor
final class APIBibleService: ObservableObject {
    static let shared = APIBibleService()

    /// Shown until API.Bible returns the publisher's own notice.
    static let fallbackCopyright = "Nueva Biblia de las Américas™ (NBLA™) © The Lockman Foundation. Used by permission. All rights reserved."

    @Published private(set) var texts: [String: String] = [:]
    @Published private(set) var loading: Set<String> = []
    @Published private(set) var failures: [String: String] = [:]
    @Published private(set) var copyright: String

    let apiKey: String? = {
        guard let url = Bundle.main.url(forResource: "APIBibleKey", withExtension: "txt"),
              let key = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return key
    }()

    var hasKey: Bool { apiKey != nil }

    private static let base = URL(string: "https://rest.api.bible/v1/")!
    private static let cacheKey = "nblaTextCache"
    private static let bibleIDKey = "nblaBibleID"
    private static let copyrightKey = "nblaCopyright"
    private static let maxAge: TimeInterval = 14 * 24 * 60 * 60

    private struct Cached: Codable {
        let text: String
        let savedAt: Date
    }

    private var savedAt: [String: Date] = [:]

    private init() {
        copyright = UserDefaults.standard.string(forKey: Self.copyrightKey) ?? Self.fallbackCopyright
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let cached = try? JSONDecoder().decode([String: Cached].self, from: data) {
            // Anything older than 14 days is fetched again.
            let fresh = cached.filter { Date().timeIntervalSince($0.value.savedAt) < Self.maxAge }
            texts = fresh.mapValues(\.text)
            savedAt = fresh.mapValues(\.savedAt)
        }
    }

    func text(for reference: String) -> String? { texts[reference] }

    /// Fetches a reference such as "Colossians 3:1–7" and keeps it for offline practice.
    func load(_ reference: String) async {
        guard texts[reference] == nil, !loading.contains(reference), let apiKey else { return }
        guard let passageID = Self.passageID(for: reference) else {
            failures[reference] = "This reference couldn't be read."
            return
        }
        loading.insert(reference)
        defer { loading.remove(reference) }

        do {
            guard let bibleID = try await nblaBibleID(apiKey: apiKey) else {
                failures[reference] = "Your API.Bible account doesn't include the NBLA yet. Add it to your Bibles at api.bible."
                return
            }
            var components = URLComponents(url: Self.base.appendingPathComponent("bibles/\(bibleID)/passages/\(passageID)"),
                                           resolvingAgainstBaseURL: false)!
            components.queryItems = [
                URLQueryItem(name: "content-type", value: "text"),
                URLQueryItem(name: "include-notes", value: "false"),
                URLQueryItem(name: "include-titles", value: "false"),
                URLQueryItem(name: "include-chapter-numbers", value: "false"),
                URLQueryItem(name: "include-verse-numbers", value: "false"),
                URLQueryItem(name: "include-verse-spans", value: "false"),
            ]
            let data = try await get(components.url!, apiKey: apiKey)
            let passage = try JSONDecoder().decode(PassageResponse.self, from: data).data
            let text = Self.clean(passage.content)
            guard !text.isEmpty else {
                failures[reference] = "This passage wasn't found in the NBLA."
                return
            }
            texts[reference] = text
            savedAt[reference] = Date()
            failures[reference] = nil
            if let notice = passage.copyright?.trimmingCharacters(in: .whitespacesAndNewlines), !notice.isEmpty {
                copyright = notice
                UserDefaults.standard.set(notice, forKey: Self.copyrightKey)
            }
            saveCache()
        } catch APIError.unauthorized {
            failures[reference] = "API.Bible didn't accept the key. Check APIBibleKey.txt."
        } catch APIError.notFound {
            failures[reference] = "This passage wasn't found in the NBLA."
        } catch {
            failures[reference] = "Couldn't load the verse. Check your connection."
        }
    }

    // MARK: - API

    private enum APIError: Error { case unauthorized, notFound, server }

    private func get(_ url: URL, apiKey: String) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue(apiKey, forHTTPHeaderField: "api-key")
        let (data, response) = try await URLSession.shared.data(for: request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 401, 403: throw APIError.unauthorized
        case 404: throw APIError.notFound
        default: throw APIError.server
        }
    }

    /// API.Bible's id for the NBLA in this account, looked up once and remembered.
    private func nblaBibleID(apiKey: String) async throws -> String? {
        if let id = UserDefaults.standard.string(forKey: Self.bibleIDKey) { return id }
        var components = URLComponents(url: Self.base.appendingPathComponent("bibles"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "language", value: "spa")]
        let data = try await get(components.url!, apiKey: apiKey)
        let bibles = try JSONDecoder().decode(BibleList.self, from: data).data
        let match = bibles.first { bible in
            bible.abbreviation?.uppercased() == "NBLA" || bible.abbreviationLocal?.uppercased() == "NBLA"
        } ?? bibles.first { bible in bible.name.localizedCaseInsensitiveContains("Nueva Biblia de las Am") }
        if let id = match?.id { UserDefaults.standard.set(id, forKey: Self.bibleIDKey) }
        return match?.id
    }

    private func saveCache() {
        var entries: [String: Cached] = [:]
        for (reference, text) in texts {
            entries[reference] = Cached(text: text, savedAt: savedAt[reference] ?? Date())
        }
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: Self.cacheKey)
        }
    }

    // MARK: - References

    /// "Colossians 3:1–7" → "COL.3.1-COL.3.7"; "Colossians 3:7" → "COL.3.7".
    static func passageID(for reference: String) -> String? {
        guard let split = BibleLink.splitBook(reference), let code = BibleLink.usfmCode(for: split.book) else { return nil }
        let normalized = split.reference.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: " ", with: "")
        let parts = normalized.split(separator: "-", maxSplits: 1).map(String.init)
        guard let first = parts.first else { return nil }
        let start = first.split(separator: ":").map(String.init)
        guard let chapter = start.first, !chapter.isEmpty else { return nil }
        let startID = start.count > 1 ? "\(code).\(chapter).\(start[1])" : "\(code).\(chapter)"
        guard parts.count > 1 else { return startID }
        let end = parts[1].split(separator: ":").map(String.init)
        let endID: String
        if end.count > 1 {
            endID = "\(code).\(end[0]).\(end[1])"
        } else if start.count > 1 {
            endID = "\(code).\(chapter).\(end[0])"
        } else {
            endID = "\(code).\(end[0])"
        }
        return "\(startID)-\(endID)"
    }

    /// One line of plain words: no paragraph marks or stray verse numbers.
    static func clean(_ content: String) -> String {
        content
            .replacingOccurrences(of: "¶", with: " ")
            .replacingOccurrences(of: #"\[\d+\]"#, with: " ", options: .regularExpression)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private struct PassageResponse: Decodable {
        struct Passage: Decodable {
            let content: String
            let copyright: String?
        }
        let data: Passage
    }

    private struct BibleList: Decodable {
        struct Bible: Decodable {
            let id: String
            let name: String
            let abbreviation: String?
            let abbreviationLocal: String?
        }
        let data: [Bible]
    }
}
