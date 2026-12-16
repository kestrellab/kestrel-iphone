import Foundation
import ImageIO
import UIKit

/// The shapes of artwork Texel keeps for a game. Which one is shown depends on where it appears.
enum ArtKind: String, CaseIterable, Identifiable {
    /// Landscape art for wide library tiles and the featured quick-play game.
    case wide
    /// Tall art for the quick-play shelf and portrait library tiles.
    case portrait
    /// The console's own box scan, for when one system is selected.
    case box
    /// Panoramic art, also available as a fallback for a missing wide cover.
    case hero

    var id: String { rawValue }

    func aspectRatio(for system: GameSystem? = nil) -> CGFloat {
        switch self {
        case .wide: 920.0 / 430.0
        case .portrait: 600.0 / 900.0
        case .hero: 1920.0 / 620.0
        case .box: system?.boxAspect ?? 1
        }
    }

    var label: String {
        switch self {
        case .wide: "Wide"
        case .portrait: "Portrait"
        case .box: "Box"
        case .hero: "Banner"
        }
    }

    /// What to show when this kind is missing, best substitute first.
    var fallbacks: [ArtKind] {
        switch self {
        case .wide: [.box, .portrait, .hero]
        case .portrait: [.box, .wide, .hero]
        case .box: [.portrait, .wide, .hero]
        case .hero: [.wide, .box, .portrait]
        }
    }
}

/// Where artwork lives on disk: one JPEG per game and kind in Application Support/Covers.
enum CoverFiles {
    static var directory: URL {
        let fm = FileManager.default
        let url = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Covers", isDirectory: true)
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func url(for id: UUID, kind: ArtKind) -> URL {
        directory.appendingPathComponent("\(id.uuidString)-\(kind.rawValue).jpg")
    }

    /// Covers saved before there were several kinds were all box scans.
    private static func legacyURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".jpg")
    }

    static func removeAll(for id: UUID) {
        let fm = FileManager.default
        ArtKind.allCases.forEach { try? fm.removeItem(at: url(for: id, kind: $0)) }
        try? fm.removeItem(at: legacyURL(for: id))
    }

    static func has(_ kind: ArtKind, for id: UUID) -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: url(for: id, kind: kind).path)
            || (kind == .box && fm.fileExists(atPath: legacyURL(for: id).path))
    }

    private static let cache = NSCache<NSString, UIImage>()

    /// The image of exactly this kind, if the game has one.
    static func image(for game: Game, exactly kind: ArtKind) -> UIImage? {
        guard let stamp = game.coverUpdatedAt else { return nil }
        let key = "\(game.id.uuidString)-\(kind.rawValue)-\(stamp.timeIntervalSince1970)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        var image = UIImage(contentsOfFile: url(for: game.id, kind: kind).path)
        if image == nil, kind == .box { image = UIImage(contentsOfFile: legacyURL(for: game.id).path) }
        guard let image else { return nil }
        let ready = decoded(image)
        cache.setObject(ready, forKey: key)
        return ready
    }

    /// The picture decoded once, here, rather than each time it's first drawn (a card sliding into view, a tile
    /// scrolling in), which stalls a frame. Very large art (SteamGridDB heroes reach 3840 pixels) is kept at
    /// 2048 pixels on its long side: more than any screen draws it at, a quarter of the memory and drawing work.
    private static func decoded(_ image: UIImage) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longest = max(pixels.width, pixels.height)
        if longest > 2048 {
            let factor = 2048 / longest
            let size = CGSize(width: (pixels.width * factor).rounded(), height: (pixels.height * factor).rounded())
            if let small = image.preparingThumbnail(of: size) { return small }
        }
        return image.preparingForDisplay() ?? image
    }

    /// Width over height of each saved picture; 0 where the game has none of that kind.
    private static let shapes = NSCache<NSString, NSNumber>()

    /// The shape of the game's picture of this kind, or nil without one. Read from the file's header, so choosing
    /// between a game's pictures doesn't decode them all.
    static func shape(of kind: ArtKind, for game: Game) -> CGFloat? {
        guard let stamp = game.coverUpdatedAt else { return nil }
        let key = "\(game.id.uuidString)-\(kind.rawValue)-\(stamp.timeIntervalSince1970)" as NSString
        if let known = shapes.object(forKey: key) { return known.doubleValue > 0 ? CGFloat(known.doubleValue) : nil }
        func read(_ url: URL) -> Double? {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = (facts[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
                  let height = (facts[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
                  width > 0, height > 0 else { return nil }
            return width / height
        }
        var ratio = read(url(for: game.id, kind: kind))
        if ratio == nil, kind == .box { ratio = read(legacyURL(for: game.id)) }
        shapes.setObject(NSNumber(value: ratio ?? 0), forKey: key)
        return ratio.map { CGFloat($0) }
    }

    static func hasAny(for game: Game) -> Bool { ArtKind.allCases.contains { shape(of: $0, for: game) != nil } }

    /// Which way round a space is: true for landscape, false for upright, nil for about square.
    static func isLandscape(_ aspect: CGFloat) -> Bool? {
        aspect >= 1.15 ? true : (aspect > 0 && aspect <= 0.87 ? false : nil)
    }

    /// The kind whose picture is the same way round as the space it goes in, if the game has one. Pictures are judged
    /// by their own shape, not their slot: a box scan can be either way round, and a slot can hold the wrong one.
    /// `aspect` is the space's shape; about square (art drawn oversized and cropped) goes by the kind asked for.
    static func matchingKind(for game: Game, preferring kind: ArtKind, in aspect: CGFloat) -> ArtKind? {
        // The player's own pick for this slot stays.
        if game.customArt?.contains(kind.rawValue) == true, shape(of: kind, for: game) != nil { return kind }
        let asked: Bool? = kind == .box ? nil : kind != .portrait
        guard let landscape = isLandscape(aspect) ?? asked else { return nil }
        var order: [ArtKind] = [kind] + (landscape ? [.wide, .box] : [.portrait, .box, .wide])
        // Banners can be scenery alone, so they only stand in where landscape art was asked for.
        if landscape, kind == .wide { order.append(.hero) }
        return order.first { candidate in
            guard let ratio = shape(of: candidate, for: game) else { return false }
            return landscape ? ratio > 1.1 : ratio < 0.9
        }
    }

    /// The picture for a space of this shape: one the same way round when the game has it, else the closest.
    static func image(for game: Game, preferring kind: ArtKind, fitting aspect: CGFloat?, in space: CGFloat) -> UIImage? {
        if let match = matchingKind(for: game, preferring: kind, in: space),
           let image = image(for: game, exactly: match) { return image }
        return image(for: game, preferring: kind, fitting: aspect)
    }

    /// Honor the chosen slot, then compare the proportions of actual covers.
    /// SteamGridDB heroes are backgrounds and can contain scenery alone.
    static func image(for game: Game, preferring kind: ArtKind, fitting aspect: CGFloat? = nil) -> UIImage? {
        if let chosen = image(for: game, exactly: kind) { return chosen }
        var best: UIImage?
        var bestCoverage: CGFloat = 0
        for candidate in kind.fallbacks {
            if candidate == .hero, let best { return best }
            guard let image = image(for: game, exactly: candidate) else { continue }
            guard let aspect else { return image }
            let occupied = coverage(of: image, in: aspect)
            if occupied > bestCoverage {
                best = image
                bestCoverage = occupied
            }
        }
        return best
    }

    /// Fraction of a tile occupied when the whole image is shown at its original proportions.
    static func coverage(of image: UIImage, in aspect: CGFloat) -> CGFloat {
        guard aspect > 0, image.size.width > 0, image.size.height > 0 else { return 0 }
        let ratio = image.size.width / image.size.height
        return min(ratio / aspect, aspect / ratio)
    }

    /// A tiny color sample can fill the margins of a mismatched scan without blurring a second full-size image on scroll.
    static func colorField(for image: UIImage, game: Game, slot: ArtKind) -> UIImage {
        let key = "\(game.id)-\(slot.rawValue)-\(game.coverUpdatedAt?.timeIntervalSince1970 ?? 0)-matte" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let size = CGSize(width: 4, height: 4)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let field = UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.interpolationQuality = .high
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        cache.setObject(field, forKey: key)
        return field
    }

    /// Scales a cover down to at most 960 points on its long side and encodes it as JPEG.
    static func normalized(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 960 / max(longest, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scaled = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return scaled.jpegData(compressionQuality: 0.86)
    }
}

/// Collects which artwork sources failed to answer during one game's lookup (a timeout, no connection, a server
/// error or a rate limit). A 404 or an empty search is a normal "not found" and isn't recorded.
final class ArtProbe: @unchecked Sendable {
    enum Source: String, CaseIterable { case libretro = "the box art database (GitHub)", steamGridDB = "SteamGridDB" }
    private let lock = NSLock()
    private var failed: Set<Source> = []

    func report(_ source: Source) {
        lock.lock(); failed.insert(source); lock.unlock()
    }

    var problems: Set<Source> {
        lock.lock(); defer { lock.unlock() }
        return failed
    }
}

/// Finds box art by matching a game's name against the libretro-thumbnails database on GitHub.
/// The match is by name: the file's own name is tried first, then the closest title in that system's list.
actor CoverArt {
    static let shared = CoverArt()

    struct Match {
        /// The database's canonical name, for example "Some Game (USA)".
        let name: String
        let data: Data
    }

    /// The probe for the lookup running in the current task, if the caller wants to know about failing sources.
    @TaskLocal static var probe: ArtProbe?

    /// Artwork requests give up instead of waiting a minute on a stalled connection (URLSession's default).
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 12
        configuration.timeoutIntervalForResource = 45
        configuration.waitsForConnectivity = false
        configuration.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: configuration)
    }()

    /// One request. Returns the body and status code when the server answered; reports a source that didn't answer,
    /// answered with a server error, or refused because of a rate limit (403/429) to the current probe.
    static func load(_ request: URLRequest, source: ArtProbe.Source) async -> (data: Data, status: Int)? {
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 403 || status == 429 || status >= 500 { probe?.report(source) }
            return (data, status)
        } catch {
            if !Task.isCancelled, (error as? URLError)?.code != .cancelled { probe?.report(source) }
            return nil
        }
    }

    /// Runs `work`, giving up after `seconds`. Nil when the time ran out (the work is cancelled).
    static func withTimeout<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await work() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// A box art name and its matching key, worked out once per listing rather than once per game.
    struct Listed: Sendable {
        let name: String
        let key: String
    }

    private var listings: [GameSystem: [Listed]] = [:]
    /// One listing request per system at a time, shared by every game of that system that asks meanwhile.
    private var listingTasks: [GameSystem: Task<[Listed]?, Never>] = [:]
    /// A listing that failed isn't asked for again for a few minutes: GitHub allows 60 unsigned API calls an hour.
    private var listingFailedAt: [GameSystem: Date] = [:]

    private static func repository(for system: GameSystem) -> String {
        switch system {
        case .nes: "Nintendo_-_Nintendo_Entertainment_System"
        case .snes: "Nintendo_-_Super_Nintendo_Entertainment_System"
        case .genesis: "Sega_-_Mega_Drive_-_Genesis"
        case .sega32x: "Sega_-_32X"
        case .dreamcast: "Sega_-_Dreamcast"
        case .saturn: "Sega_-_Saturn"
        case .segaCD: "Sega_-_Mega-CD_-_Sega_CD"
        case .pcEngine: "NEC_-_PC_Engine_-_TurboGrafx_16"
        case .atari2600: "Atari_-_2600"
        case .lynx: "Atari_-_Lynx"
        case .jaguar: "Atari_-_Jaguar"
        case .virtualBoy: "Nintendo_-_Virtual_Boy"
        case .ngp: "SNK_-_Neo_Geo_Pocket_Color"
        case .wonderSwan: "Bandai_-_WonderSwan_Color"
        case .sg1000: "Sega_-_SG-1000"
        case .masterSystem: "Sega_-_Master_System_-_Mark_III"
        case .gameGear: "Sega_-_Game_Gear"
        // Named after MAME's titles ("Street Fighter II_ The World Warrior (World 910522)").
        case .arcade: "MAME"
        // Also named after MAME's titles ("Metal Slug - Super Vehicle-001").
        case .neoGeo: "SNK_-_Neo_Geo"
        case .neoGeoCD: "SNK_-_Neo_Geo_CD"
        case .intellivision: "Mattel_-_Intellivision"
        case .colecoVision: "Coleco_-_ColecoVision"
        case .atari5200: "Atari_-_5200"
        case .atari7800: "Atari_-_7800"
        case .pcfx: "NEC_-_PC-FX"
        case .pokemonMini: "Nintendo_-_Pokemon_Mini"
        case .gb: "Nintendo_-_Game_Boy"
        case .gbc: "Nintendo_-_Game_Boy_Color"
        case .n64: "Nintendo_-_Nintendo_64"
        case .ps1: "Sony_-_PlayStation"
        case .gba: "Nintendo_-_Game_Boy_Advance"
        case .ps2: "Sony_-_PlayStation_2"
        case .gamecube: "Nintendo_-_GameCube"
        case .nds: "Nintendo_-_Nintendo_DS"
        case .psp: "Sony_-_PlayStation_Portable"
        case .vita: "Sony_-_PlayStation_Vita"
        case .wii: "Nintendo_-_Wii"
        case .n3ds: "Nintendo_-_Nintendo_3DS"
        case .nintendoSwitch: "Nintendo_-_Nintendo_Switch"
        case .wiiu: "Nintendo_-_Wii_U"
        // Home computers. MSX2 games have their own folder (Microsoft_-_MSX2), which this doesn't search.
        case .msx: "Microsoft_-_MSX"
        case .c64: "Commodore_-_64"
        case .amiga: "Commodore_-_Amiga"
        case .dos: "DOS"
        // Game engines: the libretro database's own collections for each.
        case .scummvm: "ScummVM"
        case .doom: "DOOM"
        case .quake: "Quake"
        case .wolf3d: "Wolfenstein_3D"
        case .caveStory: "Cave_Story"
        case .rpgMaker: "RPG_Maker"
        case .pet: "Commodore_-_PET"
        case .appleII: "Apple_-_II"
        case .atari8bit: "Atari_-_8-bit"
        case .vic20: "Commodore_-_VIC-20"
        case .zx81: "Sinclair_-_ZX_81"
        case .zxSpectrum: "Sinclair_-_ZX_Spectrum"
        case .x1: "Sharp_-_X1"
        case .pc98: "NEC_-_PC-98"
        case .amstradCPC: "Amstrad_-_CPC"
        case .plus4: "Commodore_-_Plus-4"
        case .mac: "Apple_-_Macintosh"
        case .c128: "Commodore_-_128"
        case .atariST: "Atari_-_ST"
        // The third batch: the systems the libretro database has art for. Pinned to a name the listing won't find for the
        // rest (the Mega Duck, PICO-8 carts, Uzebox and CHIP-8 have no collection).
        case .channelF, .odyssey2, .gameAndWatch, .vectrex, .superCassetteVision, .superGrafx, .supervision, .megaDuck, .cd32, .naomi, .atomiswave, .pico8, .tic80, .wasm4, .lowResNX, .arduboy, .uzebox, .vircon32, .lutro, .chip8, .cdi, .creatiVision, .myVision, .vmu, .hyperScan, .playdia, .microW8, .gameTank, .uxn: system.thirdBatchCoverRepository ?? "None"
        // The extras batch: the collections the libretro database has (ExtrasBatch.swift).
        case .fmTowns, .bbcMicro, .commanderX16, .pcXT, .p2000t, .bk, .enterprise, .cassetteVision, .ti83, .dice, .doom3, .quake2, .freeGames, .gameMusic, .iphoneOS: system.extrasCoverRepository ?? "None"
        }
    }

    func find(originalName: String, title: String, system: GameSystem) async -> Match? {
        // The libretro database has no Switch collection (404, Nov 2026); its art comes from SteamGridDB only.
        guard system != .nintendoSwitch else { return nil }
        // Nor for the systems of the third batch it has no collection for.
        if !system.thirdBatchName.isEmpty, system.thirdBatchCoverRepository == nil { return nil }
        // The database replaces these characters in file names.
        let direct = String(originalName.map { "&*/:`<>?\\|\"".contains($0) ? "_" : $0 })
        if let data = await download(direct, system: system) {
            return Match(name: direct, data: data)
        }
        guard let name = Self.bestMatch(for: title, in: await listing(for: system)),
              let data = await download(name, system: system) else { return nil }
        return Match(name: name, data: data)
    }

    /// One image the user can pick as a cover.
    struct Option: Identifiable, Hashable {
        enum Kind: String, CaseIterable {
            case wide, portrait, square, banner, box = "Named_Boxarts", title = "Named_Titles", gameplay = "Named_Snaps"
            /// The kinds that are folders in the libretro thumbnails database.
            static let scans: [Kind] = [.box, .title, .gameplay]
            var label: String {
                switch self {
                case .wide: "Wide art"
                case .portrait: "Portrait art"
                case .square: "Square art"
                case .banner: "Banner"
                case .box: "Box"
                case .title: "Title screen"
                case .gameplay: "Gameplay"
                }
            }
        }

        let name: String
        let kind: Kind
        let url: URL
        /// A smaller image for lists, when the source offers one.
        var thumb: URL?
        var id: URL { url }

        /// The region tag from the database name, such as "USA".
        var region: String {
            guard let open = name.firstIndex(of: "("), let close = name[open...].firstIndex(of: ")") else { return "" }
            return String(name[name.index(after: open)..<close])
        }
    }

    /// The images a user can choose from for one artwork slot. Box scans, title screens and gameplay shots
    /// come from the libretro database; the other shapes come from SteamGridDB.
    func options(for kind: ArtKind, originalName: String, title: String, system: GameSystem) async -> [Option] {
        if kind != .box {
            guard let game = await SteamGridDB.game(for: title, exactOnly: false) else { return [] }
            return await SteamGridDB.images(kind, for: game, offerOtherShapes: true)
        }
        let wanted = Self.key(title)
        guard wanted.count >= 3 else { return [] }
        let listed = await listing(for: system)
        var matches = listed.filter { $0.key == wanted }.map(\.name)
        if matches.isEmpty, wanted.count >= 6 { matches = listed.filter { $0.key.hasPrefix(wanted) }.map(\.name) }
        if let exact = matches.firstIndex(of: originalName) { matches.swapAt(0, exact) }
        var options: [Option] = []
        for name in matches.prefix(6) {
            for scan in Option.Kind.scans {
                if let url = Self.imageURL(name, kind: scan, system: system) {
                    options.append(Option(name: name, kind: scan, url: url))
                }
            }
        }
        return Option.Kind.scans.flatMap { scan in options.filter { $0.kind == scan } }
    }

    /// Fetches every kind of artwork for a game: the box scan, plus wide, portrait and banner art when the
    /// service knows the game by exactly this name. `nativeTitle` is the title the game itself carries (a Switch
    /// game's own title, `SwitchGameInfo`); it is looked up first.
    func fetchAll(originalName: String, title: String, system: GameSystem, nativeTitle: String? = nil,
                  kinds: Set<ArtKind> = Set(ArtKind.allCases)) async -> [ArtKind: Data] {
        // Screenshot mode supplies its own art; a lookup could put a real game's cover on an invented title.
        if ScreenshotMode.isOn { return [:] }
        var art: [ArtKind: Data] = [:]
        if kinds.contains(.box), let box = await find(originalName: originalName, title: title, system: system) {
            art[.box] = box.data
        }
        let catalogKinds = [ArtKind.wide, .portrait, .hero].filter(kinds.contains)
        guard !catalogKinds.isEmpty, let game = await Self.catalogGame(title: title, nativeTitle: nativeTitle) else { return art }
        for kind in catalogKinds {
            if let first = await SteamGridDB.images(kind, for: game, limit: 1).first, let data = await download(first) {
                art[kind] = data
            }
        }
        return art
    }

    /// The SteamGridDB entry for a game: by its own title first when known (a Switch game's library title comes from
    /// its file name), then by its library title. Both exactly.
    private static func catalogGame(title: String, nativeTitle: String?) async -> SteamGridDB.Game? {
        if let nativeTitle, !nativeTitle.isEmpty, let game = await SteamGridDB.game(for: nativeTitle, exactOnly: true) {
            return game
        }
        guard nativeTitle.map({ key($0) != key(title) }) ?? true else { return nil }
        return await SteamGridDB.game(for: title, exactOnly: true)
    }

    func download(_ option: Option) async -> Data? {
        await Self.image(at: option.url)
    }

    /// Downloads one image. The libretro database stores some names as symbolic links to another file in the same
    /// folder (about one PSP box in eight); GitHub serves those as the target's name, so that file is fetched instead.
    static func image(at url: URL, followingLinks: Int = 2) async -> Data? {
        let source: ArtProbe.Source = url.host?.contains("steamgriddb") == true ? .steamGridDB : .libretro
        guard let (data, status) = await load(URLRequest(url: url), source: source), status == 200 else { return nil }
        if let image = CoverFiles.normalized(data) { return image }
        guard followingLinks > 0, data.count < 512, let target = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              target.hasSuffix(".png"), !target.contains("/"),
              let encoded = target.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let linked = URL(string: encoded, relativeTo: url.deletingLastPathComponent())?.absoluteURL else { return nil }
        return await image(at: linked, followingLinks: followingLinks - 1)
    }

    private static func imageURL(_ name: String, kind: Option.Kind, system: GameSystem) -> URL? {
        guard let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://raw.githubusercontent.com/libretro-thumbnails/\(repository(for: system))/master/\(kind.rawValue)/\(encoded).png")
    }

    // MARK: Matching

    /// Reduces a name to comparable words: no region tags, punctuation, articles or case.
    static func key(_ name: String) -> String {
        let untagged = name.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        return untagged.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && $0 != "the" && $0 != "and" }
            .joined()
    }

    static func bestMatch(for title: String, in names: [String]) -> String? {
        bestMatch(for: title, in: names.map { Listed(name: $0, key: key($0)) })
    }

    static func bestMatch(for title: String, in listed: [Listed]) -> String? {
        let wanted = key(title)
        guard wanted.count >= 3 else { return nil }
        var candidates = listed.filter { $0.key == wanted }.map(\.name)
        if candidates.isEmpty, wanted.count >= 6 {
            candidates = listed.filter { $0.key.hasPrefix(wanted) }.map(\.name)
        }
        func rank(_ name: String) -> Int {
            if name.contains("(USA") { return 0 }
            if name.contains("(World") { return 1 }
            if name.contains("(Europe") { return 2 }
            return 3
        }
        return candidates.min { (rank($0), $0.count) < (rank($1), $1.count) }
    }

    // MARK: Network

    private func download(_ name: String, system: GameSystem) async -> Data? {
        guard let url = Self.imageURL(name, kind: .box, system: system) else { return nil }
        return await Self.image(at: url)
    }

    /// The list of box art names for one system, cached on disk for two weeks. Empty when it can't be had.
    private func listing(for system: GameSystem) async -> [Listed] {
        if let cached = listings[system] { return cached }
        if let failed = listingFailedAt[system], Date().timeIntervalSince(failed) < 300 {
            Self.probe?.report(.libretro)
            return []
        }
        let task: Task<[Listed]?, Never>
        if let running = listingTasks[system] {
            task = running
        } else {
            task = Task { await Self.loadListing(for: system) }
            listingTasks[system] = task
        }
        let result = await task.value
        listingTasks[system] = nil
        guard let result else {
            listingFailedAt[system] = Date()
            Self.probe?.report(.libretro)
            return []
        }
        listings[system] = result
        listingFailedAt[system] = nil
        return result
    }

    /// Reads the cached listing or asks GitHub for it. Nil when GitHub couldn't be reached and nothing is cached.
    private static func loadListing(for system: GameSystem) async -> [Listed]? {
        let fm = FileManager.default
        let folder = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("CoverIndex", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(system.rawValue + ".json")
        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String].self, from: $0) }
        func keyed(_ names: [String]) -> [Listed] { names.map { Listed(name: $0, key: key($0)) } }

        if let saved, let modified = (try? fm.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
           Date().timeIntervalSince(modified) < 14 * 86_400 {
            return keyed(saved)
        }

        // Only the box art folder is listed: a recursive listing of the whole repository is too large for GitHub to
        // answer for the biggest consoles (PS2 and Wii failed with HTTP 500, Nov 2026).
        struct Tree: Decodable {
            struct Entry: Decodable { let path: String; let sha: String }
            let tree: [Entry]
        }
        /// Nil when GitHub didn't answer properly; a tree when it did.
        func tree(_ reference: String) async -> Tree? {
            guard let url = URL(string: "https://api.github.com/repos/libretro-thumbnails/\(repository(for: system))/git/trees/\(reference)") else { return nil }
            var request = URLRequest(url: url)
            request.setValue("KestrelLab", forHTTPHeaderField: "User-Agent")
            guard let (data, status) = await load(request, source: .libretro), status == 200 else { return nil }
            return try? JSONDecoder().decode(Tree.self, from: data)
        }
        guard let root = await tree("master") else {
            // An expired list is better than none while GitHub is unreachable or rate limited.
            return saved.map(keyed)
        }
        guard let boxFolder = root.tree.first(where: { $0.path == "Named_Boxarts" }) else { return [] }
        guard let boxes = await tree(boxFolder.sha) else { return saved.map(keyed) }
        let names = boxes.tree.compactMap { entry -> String? in
            entry.path.hasSuffix(".png") ? String(entry.path.dropLast(4)) : nil
        }
        if let encoded = try? JSONEncoder().encode(names) { try? encoded.write(to: file) }
        return keyed(names)
    }
}
