import Foundation

/// Loads ESV verse text from Crossway's ESV API and keeps it on the device for offline practice.
///
/// The API key is read from `ESVKey.txt` in the app bundle. That file is kept out of git; without it
/// the app still works, and verses open in the Bible app instead.
@MainActor
final class ESVService: ObservableObject {
    static let shared = ESVService()

    /// Crossway's required notice for apps that show ESV text.
    static let copyrightNotice = "Scripture quotations are from the ESV® Bible (The Holy Bible, English Standard Version®), © 2001 by Crossway, a publishing ministry of Good News Publishers. Used by permission. All rights reserved."

    @Published private(set) var texts: [String: String]
    @Published private(set) var loading: Set<String> = []
    @Published private(set) var failures: [String: String] = [:]

    private static let cacheKey = "esvTextCache"

    let apiKey: String? = {
        guard let url = Bundle.main.url(forResource: "ESVKey", withExtension: "txt"),
              let key = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return key
    }()

    var hasKey: Bool { apiKey != nil }

    private init() {
        texts = UserDefaults.standard.dictionary(forKey: Self.cacheKey) as? [String: String] ?? [:]
    }

    func text(for reference: String) -> String? { texts[reference] }

    func load(_ reference: String) async {
        guard texts[reference] == nil, !loading.contains(reference), let apiKey else { return }
        loading.insert(reference)
        defer { loading.remove(reference) }

        var components = URLComponents(string: "https://api.esv.org/v3/passage/text/")!
        components.queryItems = [
            URLQueryItem(name: "q", value: reference.replacingOccurrences(of: "–", with: "-")),
            URLQueryItem(name: "include-passage-references", value: "false"),
            URLQueryItem(name: "include-verse-numbers", value: "false"),
            URLQueryItem(name: "include-first-verse-numbers", value: "false"),
            URLQueryItem(name: "include-footnotes", value: "false"),
            URLQueryItem(name: "include-footnote-body", value: "false"),
            URLQueryItem(name: "include-headings", value: "false"),
            URLQueryItem(name: "include-short-copyright", value: "false"),
            URLQueryItem(name: "include-selahs", value: "false"),
            URLQueryItem(name: "indent-paragraphs", value: "0"),
            URLQueryItem(name: "indent-poetry", value: "false"),
            URLQueryItem(name: "indent-declares", value: "0"),
            URLQueryItem(name: "indent-psalm-doxology", value: "0"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("Token \(apiKey)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                failures[reference] = "The ESV service didn't return this verse."
                return
            }
            let decoded = try JSONDecoder().decode(PassageResponse.self, from: data)
            let text = decoded.passages.joined(separator: " ")
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            guard !text.isEmpty else {
                failures[reference] = "This reference wasn't found in the ESV."
                return
            }
            texts[reference] = text
            failures[reference] = nil
            UserDefaults.standard.set(texts, forKey: Self.cacheKey)
        } catch {
            failures[reference] = "Couldn't load the verse. Check your connection."
        }
    }

    // MARK: - Daily readings

    /// Reading text with verse numbers and headings. Kept in memory only: Crossway limits how much
    /// ESV text an app may store, and the readings add up to most of the New Testament.
    @Published private(set) var readings: [String: String] = [:]

    func reading(for reference: String) -> String? { readings[reference] }

    func loadReading(_ reference: String) async {
        guard readings[reference] == nil, !loading.contains(reference), let apiKey else { return }
        loading.insert(reference)
        defer { loading.remove(reference) }

        var components = URLComponents(string: "https://api.esv.org/v3/passage/text/")!
        components.queryItems = [
            URLQueryItem(name: "q", value: reference.replacingOccurrences(of: "–", with: "-")),
            URLQueryItem(name: "include-passage-references", value: "false"),
            URLQueryItem(name: "include-verse-numbers", value: "true"),
            URLQueryItem(name: "include-first-verse-numbers", value: "true"),
            URLQueryItem(name: "include-footnotes", value: "false"),
            URLQueryItem(name: "include-footnote-body", value: "false"),
            URLQueryItem(name: "include-headings", value: "true"),
            URLQueryItem(name: "include-short-copyright", value: "false"),
            URLQueryItem(name: "include-selahs", value: "true"),
            URLQueryItem(name: "indent-paragraphs", value: "0"),
            URLQueryItem(name: "indent-poetry", value: "true"),
            URLQueryItem(name: "indent-poetry-lines", value: "2"),
            URLQueryItem(name: "indent-declares", value: "0"),
            URLQueryItem(name: "indent-psalm-doxology", value: "0"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("Token \(apiKey)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                failures[reference] = "The ESV service didn't return this passage."
                return
            }
            let decoded = try JSONDecoder().decode(PassageResponse.self, from: data)
            let text = decoded.passages.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                failures[reference] = "This passage wasn't found in the ESV."
                return
            }
            readings[reference] = text
            failures[reference] = nil
        } catch {
            failures[reference] = "Couldn't load the passage. Check your connection."
        }
    }

    private struct PassageResponse: Decodable {
        let passages: [String]
    }
}
