// The few parts of the app the sync code touches, as small as they can be. Everything in Texel/Sync is the real thing.
import SwiftUI

extension String { var localized: String { self } }

enum GameSystem: String, Codable, CaseIterable {
    case snes, ps1, pcEngine, dreamcast, neoGeo, neoGeoCD, naomi, atomiswave, msx, amiga, cdi, ti83, pcfx, arcade, ps2, n3ds, vita, nintendoSwitch
    var name: String { rawValue }
}

struct Game: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var system: GameSystem
    var folder: String
    var fileName: String
    var sizeBytes: Int64
    var syncCopyID: UUID?
    var isDemo = false
    var lastPlayedAt: Date?
    var playSeconds: Double?
    var otherDevicesPlaySeconds: Double?
    var displayTitle: String { title }
}

@Observable final class LibraryStore {
    var games: [Game] = []
    let gamesDirectory = URL.applicationSupportDirectory.appendingPathComponent("Games", isDirectory: true)

    @MainActor func installSyncedGame(_ entry: SyncedGame, from staging: URL, reusing previousID: UUID?) throws -> Game {
        var game = Game(title: entry.title, system: GameSystem(rawValue: entry.system)!, folder: UUID().uuidString, fileName: entry.launch,
                        sizeBytes: entry.files.values.reduce(0) { $0 + $1.size })
        if let previousID { game.id = previousID }
        try FileManager.default.createDirectory(at: gamesDirectory, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: staging, to: gamesDirectory.appendingPathComponent(game.folder))
        games.append(game)
        return game
    }
    @MainActor func markSyncCopy(_ copyID: UUID, for id: UUID) throws {}
    @MainActor func applySyncedPlay(_ updates: [Game.ID: SyncPlayUpdate]) throws {
        for (id, update) in updates {
            guard let index = games.firstIndex(where: { $0.id == id }) else { continue }
            games[index].otherDevicesPlaySeconds = update.otherSeconds
        }
    }
}

struct SaveSlot {
    let gameID: UUID
    let id: String
    let date: Date
}
enum SaveStateStore { static func finishWritesForSync() throws {} }
enum WiiUSession { static func finishWritesForSync() {} }
enum SwitchCore { static let dataDirectory = URL.applicationSupportDirectory.appendingPathComponent("Switch") }
enum SystemFile: CaseIterable {
    case none
    var installed: [String] { [] }
    static let system = URL.applicationSupportDirectory.appendingPathComponent("System")
}
enum TexturePacks { static let filesFolder = URL.documentsDirectory.appendingPathComponent("Texture Packs") }
enum ManualFolder { static let url = URL.documentsDirectory.appendingPathComponent("Manuals") }
enum BIOSDrop { static func system(named: String) -> GameSystem? { nil } }
enum Theme {
    static let v = Color.purple
    static let brand = LinearGradient(colors: [.purple, .teal], startPoint: .leading, endPoint: .trailing)
}
struct TealIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) { configuration.icon.foregroundStyle(.teal); configuration.title }
    }
}
extension LabelStyle where Self == TealIcon { static var tealIcon: TealIcon { TealIcon() } }
extension Theme { static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) } }
struct PressableStyle: ButtonStyle { func makeBody(configuration: Configuration) -> some View { configuration.label } }
extension View { func glassCard(cornerRadius: CGFloat = 24) -> some View { background(.thinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius)) } }
