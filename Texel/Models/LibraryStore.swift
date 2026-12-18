import Foundation
import Observation

/// The game library: a JSON index in Application Support plus one folder per game in Documents/.Library (hidden in
/// Files; Documents/Games shows the same files by console, see `GamesFolder`).
@Observable
final class LibraryStore {
    private(set) var games: [Game] = []
    /// The player's own lists of games, shown as chips above the library grid.
    private(set) var collections: [GameCollection] = []

    @ObservationIgnored private let fm = FileManager.default
    @ObservationIgnored private let documents: URL
    @ObservationIgnored private let support: URL
    @ObservationIgnored private var requestedGridArt: Set<Game.ID> = []
    @ObservationIgnored private var pendingGridArt: [Game.ID] = []
    @ObservationIgnored private var factsTask: Task<Void, Never>?
    /// Each Switch game's own title and icon (`SwitchGameInfo`), read by the engine once and kept on disk.
    @ObservationIgnored let switchInfo: SwitchGameInfoLoader
    @ObservationIgnored private var requestedSwitchArt: Set<Game.ID> = []
    @ObservationIgnored private var pendingSwitchArt: [Game.ID] = []

    var gamesDirectory: URL {
        let url = documents.appendingPathComponent(".Library", isDirectory: true)
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private var indexURL: URL {
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("library.json")
    }

    private var collectionsURL: URL {
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("collections.json")
    }

    init(documents: URL = LibraryStore.defaultDocuments, support: URL = LibraryStore.defaultSupport,
         switchInfoReader: SwitchGameInfoReading = SwitchEngineGameInfo()) {
        self.documents = documents
        self.support = support
        switchInfo = SwitchGameInfoLoader(directory: support.appendingPathComponent("SwitchGameInfo", isDirectory: true),
                                          reader: switchInfoReader)
        // Libraries from before the Games folder kept one folder per game in Documents/Games, which Files showed as
        // a list of codes. They move (a rename, no copying) to the hidden .Library; Games is then rebuilt by console.
        let old = documents.appendingPathComponent("Games", isDirectory: true)
        let new = documents.appendingPathComponent(".Library", isDirectory: true)
        if !fm.fileExists(atPath: new.path), fm.fileExists(atPath: old.path) { try? fm.moveItem(at: old, to: new) }
        load()
        #if DEBUG
        if ScreenshotMode.isOn { ScreenshotMode.seed(self) }
        #endif
        if ProcessInfo.processInfo.arguments.contains("-seedDemoLibrary"), games.isEmpty {
            seedDemo()
        }
    }

    /// The player's library, or in screenshot mode (debug builds) a separate one that leaves theirs alone.
    static var defaultDocuments: URL {
        #if DEBUG
        if ScreenshotMode.isOn { return ScreenshotMode.documents }
        #endif
        return .documentsDirectory
    }

    static var defaultSupport: URL {
        #if DEBUG
        if ScreenshotMode.isOn { return ScreenshotMode.support }
        #endif
        return .applicationSupportDirectory
    }

    // MARK: Queries

    var systemsInLibrary: [GameSystem] {
        let present = Set(games.map(\.system))
        return GameSystem.tabOrder.filter(present.contains)
    }

    /// Play history leads the shelf. Unplayed favorites and recent imports fill any open places.
    func quickPlayGames(in system: GameSystem? = nil, limit: Int = 6) -> [Game] {
        let ranked = games.filter { system == nil || $0.system == system }.sorted { left, right in
            if left.lastPlayedAt != right.lastPlayedAt {
                return (left.lastPlayedAt ?? .distantPast) > (right.lastPlayedAt ?? .distantPast)
            }
            if left.lastPlayedAt == nil, left.isFavorite != right.isFavorite { return left.isFavorite }
            if left.addedAt != right.addedAt { return left.addedAt > right.addedAt }
            return left.displayTitle.localizedStandardCompare(right.displayTitle) == .orderedAscending
        }
        return Array(ranked.prefix(limit))
    }

    func games(in system: GameSystem?, matching query: String = "", sort: LibrarySort = .title,
               filter: LibraryFilter = LibraryFilter()) -> [Game] {
        let members = filter.collection.flatMap { id in collections.first { $0.id == id } }.map { Set($0.gameIDs) }
        return games
            .filter { system == nil || $0.system == system }
            // The player's own name and the game's name both find it.
            .filter { query.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(query) || $0.title.localizedCaseInsensitiveContains(query) }
            .filter { members?.contains($0.id) ?? true }
            .filter { filter.matches($0) }
            .sorted { sort.orders($0, before: $1) }
    }

    /// Genres of the games in the library, for the genre filter.
    var genresInLibrary: [String] {
        Array(Set(games.compactMap(\.genre))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Decades of the games in the library (1980, 1990...), for the year filter.
    var decadesInLibrary: [Int] {
        Array(Set(games.compactMap(\.releaseYear).map { $0 / 10 * 10 })).sorted()
    }

    func fileURL(for game: Game) -> URL {
        // The Mii Channel isn't a library game: the Dolphin core boots it from its title.tmd in the Wii NAND.
        if game.id == WiiNAND.miiChannelGameID { return WiiNAND.miiChannelTMD }
        return gamesDirectory.appendingPathComponent(game.folder, isDirectory: true).appendingPathComponent(game.fileName)
    }

    // MARK: Mutations

    func add(_ new: [Game]) {
        games.append(contentsOf: new)
        save()
        NotificationCenter.default.post(name: .texelLibraryContentsChanged, object: self)
        // Off by default; does nothing until ScreenScraper is set up in Settings › Manuals.
        ManualLibrary.shared.gamesAdded(new, library: self)
    }

    /// Stores the manual a game uses: a file name inside the Manuals folder, or nil to go back to matching by name.
    func setManual(_ fileName: String?, for id: Game.ID) {
        guard let index = games.firstIndex(where: { $0.id == id }) else { return }
        games[index].manualFile = fileName
        save()
    }

    /// Publish the library entry only after the complete ROM folder has arrived.
    @MainActor
    func installSyncedGame(_ entry: SyncedGame, from staging: URL, reusing previousID: UUID?) throws -> Game {
        guard let system = GameSystem(rawValue: entry.system) else { throw SyncProblem("Update Kestrel Lab to open this console's games.") }
        let primary = staging.appendingPathComponent(entry.launch)
        if DiscFiles.isDescriptor(primary) { _ = try DiscFiles.companions(of: primary) }
        let size = entry.files.values.reduce(Int64(0)) { $0 + $1.size }
        var game = Game(title: entry.title, system: system, folder: UUID().uuidString, fileName: entry.launch, sizeBytes: size)
        game.syncCopyID = entry.copyID
        if let previousID, !games.contains(where: { $0.id == previousID }) { game.id = previousID }
        let destination = gamesDirectory.appendingPathComponent(game.folder, isDirectory: true)
        try fm.moveItem(at: staging, to: destination)
        do {
            try writeIndex(games + [game])
            games.append(game)
        } catch {
            try? fm.removeItem(at: destination)
            throw error
        }
        return game
    }

    @MainActor
    func markSyncCopy(_ copyID: UUID, for id: UUID) throws {
        guard let index = games.firstIndex(where: { $0.id == id }) else { throw CancellationError() }
        var updated = games
        updated[index].syncCopyID = copyID
        try writeIndex(updated)
        games = updated
    }

    func delete(_ game: Game) {
        CoverFiles.removeAll(for: game.id)
        switchInfo.remove(for: game.id)
        if !game.isDemo {
            try? fm.removeItem(at: gamesDirectory.appendingPathComponent(game.folder, isDirectory: true))
        }
        games.removeAll { $0.id == game.id }
        save()
        if collections.contains(where: { $0.gameIDs.contains(game.id) }) {
            for index in collections.indices { collections[index].gameIDs.removeAll { $0 == game.id } }
            saveCollections()
        }
        NotificationCenter.default.post(name: .texelLibraryContentsChanged, object: self)
    }

    /// Games that earlier builds filed under a console by guesswork although their file is one ROM chip of an arcade
    /// board (an arcade ZIP that was unpacked file by file): no console header, and a chip-style name or the checksum of
    /// a known arcade ROM. Reads at most 4 MB per suspect file. Call off the main thread.
    static func suspectedArcadeChips(in games: [Game], fileURL: (Game) -> URL) -> [Game] {
        games.filter { game in
            guard !game.isDemo, game.system != .arcade, !game.system.isComputer, !game.system.isEngine else { return false }
            let file = fileURL(game)
            guard ["bin", "rom", ""].contains(file.pathExtension.lowercased()) || RomIdentifier.looksLikeROMChip(file),
                  RomIdentifier.identify(file)?.isGuess != false else { return false }
            if RomIdentifier.looksLikeROMChip(file) { return true }
            guard game.sizeBytes <= 4 << 20, let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
            return ArcadeSets.isArcadeROM(data.withUnsafeBytes { CRC32.checksum($0) })
        }
    }

    func toggleFavorite(_ game: Game) {
        update(game) { $0.isFavorite.toggle() }
    }

    /// Gives a game the player's own name; an empty name (or the game's own) goes back to the name from the file.
    func rename(_ game: Game, to name: String) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        update(game) { $0.customTitle = trimmed.isEmpty || trimmed == $0.title ? nil : trimmed }
    }

    /// Points a game at another file in its folder, e.g. the decrypted .cxi a .cia became (`N3DSDecryption`).
    func replaceLaunchFile(of game: Game, with fileName: String) {
        update(game) { entry in
            entry.fileName = fileName
            let url = gamesDirectory.appendingPathComponent(entry.folder, isDirectory: true).appendingPathComponent(fileName)
            if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize { entry.sizeBytes = Int64(size) }
        }
        NotificationCenter.default.post(name: .texelLibraryContentsChanged, object: self)
    }

    /// More disks of a game arrived (FloppyDiskSet.join): it now opens through the playlist of all of them.
    func setDisks(of id: Game.ID, fileName: String, sizeBytes: Int64) {
        guard let game = games.first(where: { $0.id == id }) else { return }
        update(game) { entry in
            entry.fileName = fileName
            entry.sizeBytes = sizeBytes
            let title = FloppyDiskSet.untagged(entry.title)
            if !title.isEmpty { entry.title = title }
        }
        NotificationCenter.default.post(name: .texelLibraryContentsChanged, object: self)
    }

    func markPlayed(_ game: Game) {
        update(game) { $0.lastPlayedAt = Date() }
    }

    // MARK: Play time

    /// Adds time the game ran in front and unpaused on this device (PlaytimeRecorder).
    func addPlaytime(_ seconds: Double, to id: Game.ID) {
        guard seconds.isFinite, seconds > 0, let index = games.firstIndex(where: { $0.id == id }), !games[index].isDemo else { return }
        games[index].playSeconds = (games[index].playSeconds ?? 0) + min(seconds, 3600)
        save()
    }

    /// Play history from Cloud Sync. This device's own time only ever grows (it can come back from the cloud after the
    /// game was removed and synced again); other devices' time is replaced; the last-played date is the latest of all.
    @MainActor
    func applySyncedPlay(_ updates: [Game.ID: SyncPlayUpdate]) throws {
        var updated = games
        var changed = false
        for (id, update) in updates {
            guard let index = updated.firstIndex(where: { $0.id == id }) else { continue }
            if update.ownSeconds > (updated[index].playSeconds ?? 0) {
                updated[index].playSeconds = update.ownSeconds
                changed = true
            }
            let others = update.otherSeconds > 0 ? update.otherSeconds : nil
            if updated[index].otherDevicesPlaySeconds != others {
                updated[index].otherDevicesPlaySeconds = others
                changed = true
            }
            if let last = update.lastPlayed, last > (updated[index].lastPlayedAt ?? .distantPast), last <= Date().addingTimeInterval(300) {
                updated[index].lastPlayedAt = last
                changed = true
            }
        }
        guard changed else { return }
        try writeIndex(updated)
        games = updated
    }

    // MARK: Year, genre and players

    /// The player's own values from the game page. Nil clears a field.
    func setFacts(year: Int?, genre: String?, players: Int?, for game: Game) {
        update(game) {
            $0.releaseYear = year
            let trimmed = genre?.trimmingCharacters(in: .whitespacesAndNewlines)
            $0.genre = trimmed?.isEmpty == false ? trimmed : nil
            $0.players = players
            $0.factsChecked = true
        }
    }

    /// Looks up year, genre and players for every game that hasn't been looked up yet, one game at a time. Fills only
    /// empty fields. Stops early when the database can't be reached; the next call tries again.
    @MainActor
    func fillMissingFacts() {
        guard factsTask == nil, !ScreenshotMode.isOn else { return }
        let pending = games.filter { $0.factsChecked != true && !$0.isDemo }.map(\.id)
        guard !pending.isEmpty else { return }
        factsTask = Task { @MainActor in
            defer { factsTask = nil }
            for id in pending {
                if Task.isCancelled { return }
                guard let game = games.first(where: { $0.id == id }), game.factsChecked != true else { continue }
                guard GameFactsDatabase.covers(game.system) else {
                    update(game) { $0.factsChecked = true }
                    continue
                }
                let file = fileURL(for: game), system = game.system
                let extras = await Task.detached(priority: .utility) { (try? DiscFiles.companions(of: file)) ?? [] }.value
                let result = await GameFactsDatabase.shared.facts(for: file, extras: extras, system: system)
                guard let current = games.first(where: { $0.id == id }), current.system == system else { continue }
                switch result {
                case .unavailable:
                    return
                case .notFound:
                    update(current) { $0.factsChecked = true }
                case .found(let facts):
                    update(current) {
                        if $0.releaseYear == nil { $0.releaseYear = facts.year }
                        if $0.genre == nil { $0.genre = facts.genre }
                        if $0.players == nil { $0.players = facts.players }
                        $0.factsChecked = true
                    }
                }
            }
        }
    }

    // MARK: Collections

    @discardableResult
    func createCollection(named name: String, with gameID: Game.ID? = nil) -> GameCollection.ID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let collection = GameCollection(name: String(trimmed.prefix(60)), gameIDs: gameID.map { [$0] } ?? [])
        collections.append(collection)
        saveCollections()
        return collection.id
    }

    func renameCollection(_ id: GameCollection.ID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[index].name = String(trimmed.prefix(60))
        saveCollections()
    }

    /// Removes the list only; its games stay in the library.
    func deleteCollection(_ id: GameCollection.ID) {
        collections.removeAll { $0.id == id }
        saveCollections()
    }

    func toggle(_ gameID: Game.ID, in id: GameCollection.ID) {
        guard let index = collections.firstIndex(where: { $0.id == id }) else { return }
        if collections[index].gameIDs.contains(gameID) {
            collections[index].gameIDs.removeAll { $0 == gameID }
        } else {
            collections[index].gameIDs.append(gameID)
        }
        saveCollections()
    }

    /// Stores JPEG data as one kind of artwork for a game. `custom` marks it as the player's own choice.
    @discardableResult
    func setArt(_ data: Data, kind: ArtKind, for id: Game.ID, custom: Bool = false) -> Bool {
        guard let index = games.firstIndex(where: { $0.id == id }) else { return false }
        do {
            try data.write(to: CoverFiles.url(for: id, kind: kind), options: .atomic)
            games[index].coverUpdatedAt = Date()
            var chosen = games[index].customArt ?? []
            if custom { chosen.insert(kind.rawValue) } else { chosen.remove(kind.rawValue) }
            games[index].customArt = chosen.isEmpty ? nil : chosen
            save()
            return true
        } catch { return false }
    }

    func removeArt(for game: Game) {
        CoverFiles.removeAll(for: game.id)
        update(game) {
            $0.coverUpdatedAt = nil
            $0.customArt = nil
        }
    }

    /// Fetches every kind of artwork for one game. Returns how many kinds were found.
    @MainActor
    @discardableResult
    func fetchArt(for game: Game) async -> Int {
        let native = await switchGameInfo(for: game)?.title
        let art = await CoverArt.shared.fetchAll(
            originalName: game.originalName ?? game.title, title: game.title, system: game.system, nativeTitle: native)
        for (kind, data) in art { setArt(data, kind: kind, for: game.id) }
        let own = packageArt(for: game).filter { art[$0.key] == nil && !CoverFiles.has($0.key, for: game.id)
            && !iconWouldHidePortrait($0.key, game: game, fetched: art) }
        for (kind, data) in own { setArt(data, kind: kind, for: game.id) }
        return art.count + own.count
    }

    enum ResetOutcome { case found(Int), noneFound, unreachable(String) }

    /// Forgets the player's own artwork choices and replaces every kind with what the catalogs offer automatically
    /// (box scan, wide, portrait and banner). Kinds the catalogs don't have are left empty and fall back as usual.
    /// When the sources can't be reached nothing is removed.
    @MainActor
    func resetArt(for entry: Game) async -> ResetOutcome {
        guard let game = games.first(where: { $0.id == entry.id }) else { return .noneFound }
        let probe = ArtProbe()
        let native = await switchGameInfo(for: game)?.title
        let art = await CoverArt.$probe.withValue(probe) {
            await CoverArt.shared.fetchAll(originalName: game.originalName ?? game.title, title: game.title, system: game.system,
                                           nativeTitle: native)
        }
        let problems = probe.problems
        if art.isEmpty, !problems.isEmpty {
            return .unreachable(problems.map(\.rawValue).sorted().joined(separator: " and "))
        }
        guard let current = games.first(where: { $0.id == game.id }) else { return .noneFound }
        CoverFiles.removeAll(for: game.id)
        update(current) {
            $0.coverUpdatedAt = nil
            $0.customArt = nil
        }
        var found = art
        for (kind, data) in packageArt(for: game) where found[kind] == nil
            && !iconWouldHidePortrait(kind, game: game, fetched: found) { found[kind] = data }
        for (kind, data) in found { setArt(data, kind: kind, for: game.id) }
        return found.isEmpty ? .noneFound : .found(found.count)
    }

    /// Artwork inside the game's own files, used for the kinds no catalog has: a Vita game's icon and LiveArea
    /// background, and a Switch game's icon (once `switchGameInfo` has read it). Box scans for most Vita games
    /// aren't in any database, and none for the Switch are.
    func packageArt(for game: Game) -> [ArtKind: Data] {
        guard !game.isDemo, !ScreenshotMode.isOn else { return [:] }
        switch game.system {
        case .vita: return VitaContent.packageArt(for: fileURL(for: game))
        case .nintendoSwitch: return switchInfo.cached(for: game.id)?.packageArt ?? [:]
        default: return [:]
        }
    }

    /// A Switch game's square icon fills the box slot only when there is no portrait art. The console grid shows the
    /// box first, so the icon would otherwise hide SteamGridDB's tall cover behind a letterboxed square.
    func iconWouldHidePortrait(_ kind: ArtKind, game: Game, fetched: [ArtKind: Data]) -> Bool {
        game.system == .nintendoSwitch && kind == .box && (fetched[.portrait] != nil || CoverFiles.has(.portrait, for: game.id))
    }

    /// A Switch game's own title and icon, read by the engine the first time (off the main thread, one game at a
    /// time, never while a Switch game runs). Nil for other consoles, while a game runs, and quietly when there are no
    /// Switch keys or the file can't be read.
    func switchGameInfo(for game: Game) async -> SwitchGameInfo? {
        guard case .info(let info) = await switchGameInfoOutcome(for: game) else { return nil }
        return info
    }

    /// A Switch game's information if it was already read (and is still current), without asking the engine.
    func cachedSwitchGameInfo(for game: Game) -> SwitchGameInfo? {
        guard game.system == .nintendoSwitch, !game.isDemo, !ScreenshotMode.isOn else { return nil }
        return switchInfo.cached(for: game.id)
    }

    private func switchGameInfoOutcome(for game: Game) async -> SwitchGameInfoLoader.Outcome {
        guard game.system == .nintendoSwitch, !game.isDemo, !ScreenshotMode.isOn else { return .none }
        return await switchInfo.load(fileURL(for: game), id: game.id)
    }

    /// The title to look a game up by in the artwork catalogs: a Switch game's own title once known, else its name.
    func catalogTitle(for game: Game) -> String {
        guard game.system == .nintendoSwitch, let info = switchInfo.cached(for: game.id) else { return game.title }
        return info.title
    }

    /// Switch games in the library without a box picture: their icon and catalog art, fetched in the background one
    /// game at a time. Each game is tried once per session (again after a game was running at the time). With no
    /// argument, every such game in the library.
    @MainActor
    func prepareSwitchArt(for candidates: [Game]? = nil) {
        let wanted = (candidates ?? games).filter {
            $0.system == .nintendoSwitch && !$0.isDemo && !requestedSwitchArt.contains($0.id) && !CoverFiles.has(.box, for: $0.id)
        }
        guard !wanted.isEmpty, !ScreenshotMode.isOn else { return }
        requestedSwitchArt.formUnion(wanted.map(\.id))
        pendingSwitchArt.append(contentsOf: wanted.map(\.id))
        guard pendingSwitchArt.count == wanted.count else { return }
        Task {
            while let id = pendingSwitchArt.first {
                if let current = games.first(where: { $0.id == id }) {
                    if case .busy = await switchGameInfoOutcome(for: current) {
                        // A game is running: stop here, and let a later pass try these again.
                        pendingSwitchArt.forEach { requestedSwitchArt.remove($0) }
                        pendingSwitchArt.removeAll()
                        return
                    }
                    _ = await fetchMissingArt(for: current)
                }
                pendingSwitchArt.removeFirst()
            }
        }
    }

    /// For a tile of a console's own box shape: looks for art the same way round when its scan isn't (an upright scan in
    /// a landscape tile, or the other way).
    @MainActor
    func prepareBoxTileArt(for game: Game, aspect: CGFloat) {
        guard let landscape = CoverFiles.isLandscape(aspect), !game.isDemo, game.coverUpdatedAt != nil,
              CoverFiles.matchingKind(for: game, preferring: .box, in: aspect) == nil else { return }
        prepareGridArt(for: game, preferring: landscape ? .wide : .portrait)
    }

    /// Visible mixed-library tiles share one serial queue. A missing catalog match is tried once per session.
    @MainActor
    func prepareGridArt(for game: Game, preferring kind: ArtKind) {
        // A Switch game without art gets its own icon first (and then catalog art by its own title).
        if game.system == .nintendoSwitch, !CoverFiles.has(.box, for: game.id) { prepareSwitchArt(for: [game]) }
        guard kind == .wide || kind == .portrait, !game.isDemo, game.coverUpdatedAt != nil,
              !requestedGridArt.contains(game.id), !CoverFiles.has(kind, for: game.id),
              SteamGridDB.key != nil else { return }
        requestedGridArt.insert(game.id)
        pendingGridArt.append(game.id)
        guard pendingGridArt.count == 1 else { return }
        Task {
            while let id = pendingGridArt.first {
                if let current = games.first(where: { $0.id == id }), current.coverUpdatedAt != nil {
                    _ = await fetchMissingArt(for: current, kinds: [.wide, .portrait])
                }
                pendingGridArt.removeFirst()
            }
        }
    }

    @MainActor
    @discardableResult
    func fetchMissingArt(for entry: Game, kinds: Set<ArtKind> = Set(ArtKind.allCases)) async -> Int {
        guard let game = games.first(where: { $0.id == entry.id }) else { return 0 }
        let missing = kinds.filter { !CoverFiles.has($0, for: game.id) }
        guard !missing.isEmpty else { return 0 }
        let native = await switchGameInfo(for: game)?.title
        let art = await CoverArt.shared.fetchAll(originalName: game.originalName ?? game.title, title: game.title,
                                                system: game.system, nativeTitle: native, kinds: missing)
        return applyFetched(art, to: game, kinds: missing, replacing: false)
    }

    /// Saves fetched artwork for a game if it is still the same game (a picker edit, removal or reclassification can
    /// happen while requests are in flight). With `replacing`, existing automatic art is overwritten; the player's own
    /// choices never are. Returns how many kinds were added.
    @MainActor
    private func applyFetched(_ art: [ArtKind: Data], to game: Game, kinds: Set<ArtKind>, replacing: Bool) -> Int {
        guard let current = games.first(where: { $0.id == game.id }),
              current.title == game.title, current.system == game.system,
              game.coverUpdatedAt == nil || current.coverUpdatedAt != nil else { return 0 }
        let custom = current.customArt ?? []
        func open(_ kind: ArtKind) -> Bool {
            !custom.contains(kind.rawValue) && (replacing || !CoverFiles.has(kind, for: game.id))
        }
        var additions = art.filter { kinds.contains($0.key) && open($0.key) }
        for (kind, data) in packageArt(for: game) where kinds.contains(kind) && additions[kind] == nil
            && !CoverFiles.has(kind, for: game.id) && open(kind) && !iconWouldHidePortrait(kind, game: game, fetched: additions) {
            additions[kind] = data
        }
        for (kind, data) in additions { setArt(data, kind: kind, for: game.id) }
        return additions.count
    }

    // MARK: Artwork for the whole library

    enum ArtBatchMode {
        /// Games missing a box scan, wide or portrait art. Banners only come with "Fetch all", since most older
        /// games have none and would be searched again every time.
        case missing
        /// Every game, every kind the player didn't choose themselves.
        case all
    }

    struct ArtProgress: Equatable {
        var done: Int
        var total: Int
    }

    /// The running library-wide artwork search, shown in Settings with a Stop button.
    private(set) var artProgress: ArtProgress?
    /// The last search's result line, such as "Found art for 9 games; 3 not found".
    private(set) var artReport: String?
    @ObservationIgnored private var artTask: Task<Void, Never>?

    /// Each game gets this long before its lookup is abandoned and counted as not checked.
    static let artTimeLimit: Double = 15
    /// Games looked up at the same time.
    static let artConcurrency = 4

    /// Fetches artwork again for every game (the `-refreshArt` launch argument). Returns the result line.
    @MainActor
    @discardableResult
    func refreshAllArt() async -> String {
        await runArtBatch(.all)
    }

    @MainActor
    func startArtBatch(_ mode: ArtBatchMode) {
        guard artTask == nil else { return }
        artReport = nil
        artProgress = ArtProgress(done: 0, total: 0)
        artTask = Task { @MainActor in
            defer {
                artProgress = nil
                artTask = nil
            }
            artReport = await runArtBatch(mode)
        }
    }

    @MainActor
    func cancelArtBatch() {
        artTask?.cancel()
    }

    private struct ArtJob: Sendable {
        let game: Game
        let kinds: Set<ArtKind>
        /// A Switch game's own title, when it was already read (`cachedSwitchGameInfo`).
        var nativeTitle: String? = nil
    }

    private struct ArtOutcome: Sendable {
        let job: ArtJob
        let art: [ArtKind: Data]
        let timedOut: Bool
        let problems: Set<ArtProbe.Source>
    }

    /// Looks games up four at a time, each with a time limit, and returns a line describing the result.
    @MainActor
    private func runArtBatch(_ mode: ArtBatchMode) async -> String {
        let jobs: [ArtJob] = games.filter { !$0.isDemo }.compactMap { game in
            let custom = game.customArt ?? []
            switch mode {
            case .missing:
                let kinds = Set<ArtKind>([.box, .wide, .portrait]).filter { !CoverFiles.has($0, for: game.id) }
                return kinds.isEmpty ? nil : ArtJob(game: game, kinds: kinds, nativeTitle: cachedSwitchGameInfo(for: game)?.title)
            case .all:
                let kinds = Set(ArtKind.allCases).filter { !custom.contains($0.rawValue) }
                return kinds.isEmpty ? nil : ArtJob(game: game, kinds: kinds, nativeTitle: cachedSwitchGameInfo(for: game)?.title)
            }
        }
        guard !jobs.isEmpty else {
            return mode == .missing ? "Every game already has its artwork." : "No games to look up."
        }
        artProgress = ArtProgress(done: 0, total: jobs.count)

        var found = 0, notFound = 0, unchecked = 0
        var problems: Set<ArtProbe.Source> = []
        await withTaskGroup(of: ArtOutcome.self) { group in
            var next = 0
            func lookUp(_ job: ArtJob) -> @Sendable () async -> ArtOutcome {
                {
                    let probe = ArtProbe()
                    let art = await CoverArt.$probe.withValue(probe) {
                        await CoverArt.withTimeout(LibraryStore.artTimeLimit) {
                            await CoverArt.shared.fetchAll(originalName: job.game.originalName ?? job.game.title,
                                                           title: job.game.title, system: job.game.system,
                                                           nativeTitle: job.nativeTitle, kinds: job.kinds)
                        }
                    }
                    return ArtOutcome(job: job, art: art ?? [:], timedOut: art == nil, problems: probe.problems)
                }
            }
            while next < min(jobs.count, Self.artConcurrency) {
                group.addTask(operation: lookUp(jobs[next]))
                next += 1
            }
            while let outcome = await group.next() {
                // After Stop the remaining lookups end early; they aren't counted.
                if Task.isCancelled {
                    group.cancelAll()
                    continue
                }
                let added = applyFetched(outcome.art, to: outcome.job.game, kinds: outcome.job.kinds, replacing: mode == .all)
                if added > 0 {
                    found += 1
                } else if outcome.timedOut || !outcome.problems.isEmpty {
                    unchecked += 1
                } else {
                    notFound += 1
                }
                problems.formUnion(outcome.problems)
                artProgress?.done += 1
                if next < jobs.count {
                    group.addTask(operation: lookUp(jobs[next]))
                    next += 1
                }
            }
        }

        func gameCount(_ count: Int) -> String { count == 1 ? "1 game" : "\(count) games" }
        let sources = problems.map(\.rawValue).sorted().joined(separator: " and ")
        if Task.isCancelled {
            let done = found + notFound + unchecked
            return "Stopped after \(done) of \(jobs.count). Found art for \(gameCount(found))."
        }
        if found == 0, notFound == 0 {
            return sources.isEmpty
                ? "The artwork sources didn’t answer in time. Check your connection and try again."
                : "Couldn’t reach \(sources). Check your connection and try again."
        }
        var line = "Found art for \(gameCount(found)); \(notFound) not found"
        if unchecked > 0 {
            line += sources.isEmpty
                ? "; \(gameCount(unchecked)) timed out"
                : "; \(gameCount(unchecked)) not checked (\(sources) not answering)"
        }
        return line + "."
    }

    func setSystem(_ system: GameSystem, for game: Game) {
        // Another console has another database: look the game up again (empty fields only).
        update(game) {
            $0.system = system
            $0.factsChecked = nil
        }
    }

    private func update(_ game: Game, _ change: (inout Game) -> Void) {
        guard let index = games.firstIndex(where: { $0.id == game.id }) else { return }
        change(&games[index])
        save()
    }

    // MARK: Persistence

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: collectionsURL) {
            collections = (try? decoder.decode([GameCollection].self, from: data)) ?? []
        }
        guard let data = try? Data(contentsOf: indexURL) else { return }
        games = (try? decoder.decode([Game].self, from: data)) ?? []
    }

    private func saveCollections() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try? encoder.encode(collections).write(to: collectionsURL, options: .atomic)
    }

    private func save() {
        try? writeIndex(games)
    }

    private func writeIndex(_ games: [Game]) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(games).write(to: indexURL, options: .atomic)
    }

    /// Placeholder entries with invented titles, for screenshots and layout work. No game files are created.
    private func seedDemo() {
        let demo: [(String, GameSystem, Int64, Int?)] = [
            ("Skyline Drifters", .ps2, 3_420_000_000, 1),
            ("Moss and Ember", .gamecube, 1_360_000_000, 2),
            ("Orbit Courier", .wii, 4_100_000_000, 5),
            ("Paper Kingdoms", .gba, 16_000_000, 9),
            ("Glacier Run", .n64, 32_000_000, nil),
            ("Tiny Foundry", .nds, 128_000_000, nil),
            ("Lanternfall", .ps1, 610_000_000, 20),
            ("Comet Rally", .psp, 890_000_000, nil),
            ("Hollow Reef", .snes, 4_000_000, nil),
            ("Clockwork Derby", .wiiu, 9_800_000_000, nil),
            ("Signal Peak", .genesis, 2_000_000, nil),
            ("Brass Lagoon", .ps2, 2_750_000_000, nil),
            ("Pocket Cartographer", .gbc, 2_000_000, nil),
            ("Thistle Knights", .nes, 512_000, nil),
        ]
        games = demo.map { title, system, size, daysAgo in
            var game = Game(title: title, system: system, folder: "demo", fileName: "demo", sizeBytes: size)
            game.isDemo = true
            if let daysAgo {
                game.lastPlayedAt = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())
            }
            return game
        }
        games[0].isFavorite = true
        games[3].isFavorite = true
    }
}
