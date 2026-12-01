import Foundation

/// Opens passages in the Bible app (YouVersion) in the ESV. bible.com links open the app when it's
/// installed and the website otherwise.
enum BibleLink {
    /// YouVersion's id for the English Standard Version.
    static let esvVersionID = 59

    static func url(book: String, reference: String, version: MemoryVersion = .esv) -> URL? {
        guard let code = usfmCode(for: book) else { return nil }
        let location = parse(reference)
        var path = "\(code).\(location.chapter)"
        if let verse = location.verse {
            path += ".\(verse)"
            if let end = location.endVerse { path += "-\(end)" }
        }
        return URL(string: "https://www.bible.com/bible/\(version.youVersionID)/\(path).\(version.abbreviation)")
    }

    /// A full reference such as "Romans 12:1–2" or "1 Cor 10:13".
    static func url(for fullReference: String, version: MemoryVersion = .esv) -> URL? {
        guard let split = splitBook(fullReference) else { return nil }
        return url(book: split.book, reference: split.reference, version: version)
    }

    /// Splits "1 John 1:9" into ("1 John", "1:9").
    static func splitBook(_ fullReference: String) -> (book: String, reference: String)? {
        let trimmed = fullReference.trimmingCharacters(in: .whitespaces)
        guard let range = trimmed.range(of: #"\s+\d+[:\d–\-, ]*$"#, options: .regularExpression) else {
            return usfmCode(for: trimmed) == nil ? nil : (trimmed, "")
        }
        let book = String(trimmed[..<range.lowerBound])
        let reference = trimmed[range].trimmingCharacters(in: .whitespaces)
        return usfmCode(for: book) == nil ? nil : (book, reference)
    }

    struct Location: Equatable {
        var chapter: Int
        var verse: Int?
        var endVerse: Int?
    }

    /// Reads "3", "1–2", "1:1–19", "13–14:31" or "3:16" as a starting point the Bible app can open.
    static func parse(_ reference: String) -> Location {
        let normalized = reference.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: " ", with: "")
        guard !normalized.isEmpty else { return Location(chapter: 1) }
        let parts = normalized.split(separator: "-", maxSplits: 1).map(String.init)
        let start = parts[0].split(separator: ":").compactMap { Int($0) }
        let chapter = start.first ?? 1
        guard start.count > 1 else { return Location(chapter: chapter) }
        var location = Location(chapter: chapter, verse: start[1])
        // A verse range inside one chapter ("1:1-19"); ranges across chapters open at the start.
        if parts.count > 1, !parts[1].contains(":"), let end = Int(parts[1].split(separator: ",").first ?? "") {
            location.endVerse = end
        }
        return location
    }

    static func usfmCode(for book: String) -> String? {
        let key = book.lowercased().replacingOccurrences(of: ".", with: "").trimmingCharacters(in: .whitespaces)
        return codes[key]
    }

    private static let books: [(code: String, names: [String])] = [
        ("GEN", ["genesis", "gen"]), ("EXO", ["exodus", "exod", "ex"]), ("LEV", ["leviticus", "lev"]),
        ("NUM", ["numbers", "num"]), ("DEU", ["deuteronomy", "deut", "dt"]), ("JOS", ["joshua", "josh"]),
        ("JDG", ["judges", "judg"]), ("RUT", ["ruth"]), ("1SA", ["1 samuel", "1 sam"]), ("2SA", ["2 samuel", "2 sam"]),
        ("1KI", ["1 kings", "1 kgs"]), ("2KI", ["2 kings", "2 kgs"]), ("1CH", ["1 chronicles", "1 chron", "1 chr"]),
        ("2CH", ["2 chronicles", "2 chron", "2 chr"]), ("EZR", ["ezra"]), ("NEH", ["nehemiah", "neh"]),
        ("EST", ["esther", "esth"]), ("JOB", ["job"]), ("PSA", ["psalms", "psalm", "ps", "psa"]),
        ("PRO", ["proverbs", "prov", "pr"]), ("ECC", ["ecclesiastes", "eccl", "eccles"]),
        ("SNG", ["song of solomon", "song of songs", "song"]), ("ISA", ["isaiah", "isa"]), ("JER", ["jeremiah", "jer"]),
        ("LAM", ["lamentations", "lam"]), ("EZK", ["ezekiel", "ezek"]), ("DAN", ["daniel", "dan"]),
        ("HOS", ["hosea", "hos"]), ("JOL", ["joel"]), ("AMO", ["amos"]), ("OBA", ["obadiah", "obad"]),
        ("JON", ["jonah", "jon"]), ("MIC", ["micah", "mic"]), ("NAM", ["nahum", "nah"]), ("HAB", ["habakkuk", "hab"]),
        ("ZEP", ["zephaniah", "zeph"]), ("HAG", ["haggai", "hag"]), ("ZEC", ["zechariah", "zech"]), ("MAL", ["malachi", "mal"]),
        ("MAT", ["matthew", "matt", "mt"]), ("MRK", ["mark", "mk"]), ("LUK", ["luke", "lk"]), ("JHN", ["john", "jn"]),
        ("ACT", ["acts"]), ("ROM", ["romans", "rom"]), ("1CO", ["1 corinthians", "1 cor"]), ("2CO", ["2 corinthians", "2 cor"]),
        ("GAL", ["galatians", "gal"]), ("EPH", ["ephesians", "eph"]), ("PHP", ["philippians", "phil"]),
        ("COL", ["colossians", "col"]), ("1TH", ["1 thessalonians", "1 thess"]), ("2TH", ["2 thessalonians", "2 thess"]),
        ("1TI", ["1 timothy", "1 tim"]), ("2TI", ["2 timothy", "2 tim"]), ("TIT", ["titus"]), ("PHM", ["philemon", "philem"]),
        ("HEB", ["hebrews", "heb"]), ("JAS", ["james", "jas"]), ("1PE", ["1 peter", "1 pet"]), ("2PE", ["2 peter", "2 pet"]),
        ("1JN", ["1 john", "1 jn"]), ("2JN", ["2 john", "2 jn"]), ("3JN", ["3 john", "3 jn"]), ("JUD", ["jude"]),
        ("REV", ["revelation", "rev"]),
    ]

    private static let codes: [String: String] = {
        var map: [String: String] = [:]
        for book in books {
            for name in book.names { map[name] = book.code }
        }
        return map
    }()
}
