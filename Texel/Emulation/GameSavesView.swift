import SwiftUI

/// A save state picked on a game's page to start from. The player screen takes it when it opens and loads it once the
/// engine is running (`PlayerView`). Used once: taking it clears it.
enum GameSaveStart {
    @MainActor static var pending: SaveSlot?

    @MainActor
    static func take(for game: Game) -> SaveSlot? {
        defer { pending = nil }
        return pending?.gameID == game.id ? pending : nil
    }
}

/// One save state as the Saves screen lists it.
struct GameSaveEntry: Identifiable {
    let slot: SaveSlot
    /// The device that made it, when sync brought it here from another one.
    let device: String?
    let image: UIImage?
    var id: String { slot.id }

    /// Every save state of a game, manual and automatic, newest first. Reads the pictures, so call it off the main thread.
    static func list(for gameID: UUID, origins: SaveOrigins = .load()) -> [GameSaveEntry] {
        (SaveStateStore.slots(for: gameID, kind: .manual) + SaveStateStore.slots(for: gameID, kind: .auto))
            .sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
            .map { GameSaveEntry(slot: $0, device: origins.device(for: $0), image: $0.thumbnail) }
    }

    /// "Slot 2" for a save the player made; automatic saves are numbered internally, so they just say what they are.
    var title: String {
        slot.kind == .manual ? String(format: "Slot %lld".localized, Int64(slot.index)) : "Automatic save".localized
    }
}

/// A game's saves, from its page: every save state grouped by day with its picture and, for one that sync brought in,
/// the device that made it. Tapping one starts the game from that moment. The game's save files (export, import,
/// memory cards) are one row further down.
struct GameSavesView: View {
    let game: Game
    /// Starts the game from this save. The page closes this screen first.
    let onPlay: (SaveSlot) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saves: [GameSaveEntry] = []
    @State private var loaded = false
    @State private var filter: Filter = .all
    @State private var showFiles = false

    enum Filter: String, CaseIterable, Identifiable {
        case all, here, synced
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "All".localized
            case .here: "This device".localized
            case .synced: "Other devices".localized
            }
        }
    }

    private var syncedCount: Int { saves.filter { $0.device != nil }.count }

    private var shown: [GameSaveEntry] {
        switch filter {
        case .all: saves
        case .here: saves.filter { $0.device == nil }
        case .synced: saves.filter { $0.device != nil }
        }
    }

    /// The shown saves by calendar day, newest day first.
    private var days: [DayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: shown) { calendar.startOfDay(for: $0.slot.date) }
        return grouped.keys.sorted(by: >).map { day in DayGroup(day: day, saves: grouped[day] ?? []) }
    }

    private struct DayGroup: Identifiable {
        let day: Date
        let saves: [GameSaveEntry]
        var id: Date { day }
    }

    var body: some View {
        NavigationStack {
            List {
                if loaded && saves.isEmpty {
                    Section {
                        Label("No save states yet. Save from the pause menu while you play, and they show up here.",
                              systemImage: "tray")
                            .foregroundStyle(.secondary)
                    }
                }
                if syncedCount > 0 {
                    Section {
                        Picker("Show", selection: $filter) {
                            ForEach(Filter.allCases) { Text(verbatim: $0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .padPicker("saves-filter", selection: $filter, values: Filter.allCases)
                    } footer: {
                        Text(verbatim: summary)
                    }
                }
                ForEach(days) { group in
                    Section {
                        ForEach(group.saves) { save in
                            Button { onPlay(save.slot) } label: { row(save) }
                                .buttonStyle(.plain)
                                .padRow("save-\(save.id)") { onPlay(save.slot) }
                                .accessibilityIdentifier("gameSaves.save.\(save.id)")
                        }
                    } header: {
                        Text(verbatim: Self.dayTitle(group.day))
                    }
                }
                Section {
                    Button { showFiles = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "externaldrive").font(.title3).frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Save files").foregroundStyle(.primary)
                                Text("Export or import save states, in-game saves and memory cards.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 6)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padRow("save-files") { showFiles = true }
                    .accessibilityIdentifier("gameSaves.files")
                } footer: {
                    if !saves.isEmpty { Text("Tap a save to start the game from that moment.") }
                }
            }
            .labelStyle(.tealIcon)
            .navigationTitle("Saves")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .padFocusScope("game-saves", suspended: showFiles, back: { dismiss() })
            .task { await refresh() }
            // Importing a save state in there adds one here: the list is read again when it closes.
            .sheet(isPresented: $showFiles, onDismiss: { Task { await refresh() } }) { Group {
                GameSaveFilesView(game: game)
            }.texelEnvironment() }
        }
        .tint(Theme.v)
    }

    private var summary: String {
        let total = saves.count == 1 ? "1 save".localized : String(format: "%lld saves".localized, Int64(saves.count))
        return total + " · " + String(format: "%lld from your other devices".localized, Int64(syncedCount))
    }

    private func row(_ save: GameSaveEntry) -> some View {
        HStack(spacing: 12) {
            thumbnail(save.image)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: save.title).font(.body.weight(.semibold)).lineLimit(1)
                    Text(save.slot.kind == .manual ? "Manual" : "Auto")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background((save.slot.kind == .manual ? Theme.v : Color.secondary).opacity(0.18), in: Capsule())
                        .foregroundStyle(save.slot.kind == .manual ? Theme.v : Color.secondary)
                }
                Text(verbatim: save.slot.date.formatted(date: .omitted, time: .shortened))
                    .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                if let device = save.device {
                    HStack(spacing: 4) {
                        Image(systemName: "icloud.and.arrow.down").font(.caption2.weight(.semibold))
                        Text(verbatim: String(format: "From %@".localized, device))
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "play.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Theme.v, in: Circle())
                .accessibilityHidden(true)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Starts the game from this save")
    }

    /// The picture taken with the save, kept in its own shape (square for a Game Boy, wide for a PSP).
    private func thumbnail(_ image: UIImage?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let aspect = image.flatMap { $0.size.height > 0 ? $0.size.width / $0.size.height : nil } ?? 4 / 3
        let width: CGFloat = 84
        return ZStack {
            Color.secondary.opacity(0.15)
            if let image {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").foregroundStyle(.tertiary)
            }
        }
        .frame(width: width, height: min(max(width / aspect, 48), 84))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1))
    }

    /// "Today", "Yesterday", or the weekday and date (with the year when it isn't this year).
    static func dayTitle(_ day: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(day) { return "Today".localized }
        if calendar.isDateInYesterday(day) { return "Yesterday".localized }
        if calendar.component(.year, from: day) == calendar.component(.year, from: Date()) {
            return day.formatted(.dateTime.weekday(.wide).month(.wide).day())
        }
        return day.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
    }

    private func refresh() async {
        let id = game.id
        saves = await Task.detached(priority: .userInitiated) { GameSaveEntry.list(for: id) }.value
        loaded = true
        if syncedCount == 0 { filter = .all }
    }
}
