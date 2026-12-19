import Foundation

/// Whether two files are the same game: for the same console, with the same name. The name is the database's when the file
/// was recognised, else the file's own (or the one the player gave it), so a renamed, zipped or second copy is found out.
///
/// Another region, language, revision or dump of a game is the same game. Anything else a name says in brackets (a hack, a
/// translation, a demo, another disc) makes it a game of its own. A file whose name says nothing ("disc.gdi", "EBOOT.PBP")
/// is only compared once it is recognised. The Android app has the same rule (SameGame.kt): change both together.
enum SameGame {
    /// What a game goes by: its names, plain, and what sets it apart from others of that name.
    struct Name: Equatable {
        var titles: [String]
        var apart: Set<String>
    }

    /// `full` is the database's name, or the file's without its extension. `disc` is a disc number known from the disc itself.
    static func name(title: String, custom: String? = nil, full: String, disc: Int? = nil) -> Name {
        var said = full
        if said.lowercased().hasSuffix(".nkit") { said = String(said.dropLast(5)) }
        said = replace(copy, in: said, with: "")
        var titles: [String] = []
        for candidate in [custom, title, base(said)] {
            if let candidate, let plain = plain(candidate), !titles.contains(plain) { titles.append(plain) }
        }
        let text = said as NSString
        var apart = Set(tag.matches(in: said, range: NSRange(location: 0, length: text.length)).compactMap {
            Self.apart(text.substring(with: $0.range(at: 1)).trimmingCharacters(in: .whitespaces), square: text.substring(with: $0.range).hasPrefix("["))
        })
        if let disc, disc > 1 { apart.insert("disc \(disc)") }
        return Name(titles: titles, apart: apart)
    }

    /// A name without its tags, and "Legend, The - Sub" as "The Legend - Sub".
    private static func base(_ name: String) -> String {
        let bare = replace(tags, in: name, with: "").replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return replace(article, in: bare, with: "$2 $1")
    }

    /// A title as letters and digits only: no case, accents, punctuation or leading article. Nil when it says nothing.
    static func plain(_ title: String) -> String? {
        var bare = String.UnicodeScalarView()
        bare.append(contentsOf: title.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !(0x300...0x36F).contains($0.value) })
        var flat = String(bare).precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "+", with: " plus ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        flat = replace(leadingArticle, in: flat, with: "")
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: flat.unicodeScalars.filter {
            switch $0.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber: true
            default: false
            }
        })
        let plain = String(kept)
        return plain.isEmpty || whole(saysNothing, plain) ? nil : plain
    }

    /// What a tag says that makes this another game, or nil when it doesn't.
    private static func apart(_ tag: String, square: Bool) -> String? {
        if tag.isEmpty || whole(baseID, tag) || square && (whole(dump, tag) || whole(discCode, tag)) { return nil }
        // A game's first disc stands for the game, as a list of its discs does.
        let text = tag as NSString
        if let match = disc.firstMatch(in: tag, range: NSRange(location: 0, length: text.length)), match.range.length == text.length,
           let number = Int(text.substring(with: match.range(at: 1))) {
            return number == 1 ? nil : "disc \(number)"
        }
        let same = tag.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.allSatisfy { part in
            places.contains(part) || whole(language, part) || sameGame.contains { whole($0, part) }
        }
        return same ? nil : tag.lowercased()
    }

    // MARK: Patterns

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static func replace(_ pattern: NSRegularExpression, in text: String, with new: String) -> String {
        pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: new)
    }

    /// The pattern matches all of the text. The patterns are written with \A and \z.
    private static func whole(_ pattern: NSRegularExpression, _ text: String) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// "Zelda - Copy", as Windows names a second copy.
    private static let copy = regex(#"\s+-\s+copy$"#, .caseInsensitive)
    private static let tag = regex(#"[(\[]([^)\]]*)[)\]]"#)
    private static let tags = regex(#"\s*[(\[][^)\]]*[)\]]"#)
    private static let article = regex(#"^(.*?), (The|A|An)(?= - |$)"#)
    private static let leadingArticle = regex(#"^(the|an|a)\s+(?=\S)"#)
    /// Names many different games' files have.
    private static let saysNothing = regex(#"\A(?:eboot|boot|main|default|game|rom|disc|disk|cd|dvd|gd|track|image|img|iso|file|download|backup|dump|unknown|untitled|index|param|content|data|base|floppy|tape|autorun)[0-9]*\z"#)
    private static let places: Set<String> = [
        "USA", "Europe", "Japan", "World", "Korea", "Brazil", "Asia", "Australia", "Canada", "China", "Taiwan", "Hong Kong", "France",
        "Germany", "Spain", "Italy", "Netherlands", "Sweden", "Denmark", "Norway", "Finland", "Russia", "UK", "Scandinavia", "Portugal",
        "Greece", "Poland", "India", "Mexico", "Argentina", "New Zealand", "Belgium", "Switzerland", "Austria", "Ireland", "Israel",
        "South Africa", "Latin America", "Unknown",
        "U", "E", "J", "W", "K", "G", "F", "S", "I", "UE", "EU", "JU", "UJ", "JE", "JUE", "UEJ", "US", "JP", "PAL", "NTSC", "NTSC-U", "NTSC-J",
    ]
    private static let language = regex(#"\A(?:[A-Z][a-z](?:-[A-Z][A-Za-z]+)?(?:\+[A-Z][a-z])*|M[0-9]{1,2}|english|french|german|spanish|italian|japanese)\z"#)
    private static let sameGame = [
        // Revisions and versions, years, and the number a browser gives a file downloaded twice.
        regex(#"\A(?:rev|version|ver|v)[\s.]*[a-z0-9][0-9.]*[a-z]?\z"#, .caseInsensitive),
        regex(#"\A(?:[0-9]{1,2}|(?:19|20)[0-9]{2}(?:-[0-9]{2}(?:-[0-9]{2})?)?)\z"#),
        // Reprints, and what the cartridge can do besides.
        regex(#"\A(?:re-?release|reprint|greatest hits|platinum(?: hits)?|player'?s choice|nintendo selects|the best|virtual console|unl|aftermarket|alt(?: [0-9]+)?|(?:sgb|gb|ndsi|cgb|gba|rumble)[ -](?:enhanced|compatible|version)|made in .*)\z"#, .caseInsensitive),
        // A disc's serial: each region has its own.
        regex(#"\A[A-Z]{4}[-_ ]?[0-9]{3}\.?[0-9]{2}\z"#),
    ]
    private static let dump = regex(#"\A(?:!|[abfo][0-9]*)\z"#)
    private static let discCode = regex(#"\A(?=.*[0-9])[A-Z][A-Z0-9]{3}[A-Z0-9]{2}\z"#)
    /// A Switch game's own number; an update's or add-on's ends otherwise.
    private static let baseID = regex(#"\A[0-9A-F]{13}000\z"#, .caseInsensitive)
    private static let disc = regex(#"\A(?:disc|disk|cd)\s*0*([0-9]{1,2})(?:\s*(?:of|/)\s*[0-9]{1,2})?\z"#, .caseInsensitive)

    /// Games to compare others with, found by console and name. `shown` is what the player knows the game as.
    struct Index {
        struct Match: Equatable {
            let shown: String
            let inLibrary: Bool
        }

        private var known: [String: [(apart: Set<String>, match: Match)]] = [:]

        mutating func add(_ name: Name, system: String, shown: String, inLibrary: Bool) {
            for title in name.titles { known[system + "/" + title, default: []].append((name.apart, Match(shown: shown, inLibrary: inLibrary))) }
        }

        /// The game here that this one is a copy of, or nil.
        func find(_ name: Name, system: String) -> Match? {
            for title in name.titles {
                if let found = known[system + "/" + title]?.first(where: { $0.apart == name.apart }) { return found.match }
            }
            return nil
        }
    }
}
