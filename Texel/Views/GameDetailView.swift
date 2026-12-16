import PhotosUI
import SwiftUI
import TipKit

struct GameDetailView: View {
    let gameID: Game.ID
    @Environment(LibraryStore.self) private var library
    @Environment(CloudSync.self) private var cloudSync
    @Environment(ControllerManager.self) private var pad
    @Environment(MappingStore.self) private var mappings
    @Environment(MenuAudio.self) private var menuAudio
    @Environment(\.dismiss) private var dismiss
    @State private var showCoreNotice = false
    @State private var showShortcutHelp = false
    @State private var confirmDelete = false
    @State private var playing: Game?
    @State private var playbackToken = UUID()
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var coverNote: String?
    @State private var showCoverPicker = false
    @State private var showPreferences = false
    @State private var showNetplay = false
    @State private var showSaveFiles = false
    /// The Saves screen (`GameSavesView`), and the save picked there to start from once it has closed.
    @State private var showSaves = false
    @State private var saveToStart: SaveSlot?
    /// The Updates and DLC sheet (`GameAddOnsView`).
    @State private var showAddOns = false
    /// What the Updates and DLC button says under its title, read off the main thread (it opens the game's file).
    @State private var addOnsSummary: String?
    @State private var showVitaSystemFiles = false
    @State private var showVitaOptions = false
    /// A protected Vita game being decrypted on the phone before it starts (see `play`).
    @State private var decryption: VitaDecryptionJob?
    @State private var playAfterDecryption = false
    @State private var pickingPS2BIOS = false
    @State private var pickingSystemCard = false
    /// Set when a PC Engine CD game is started without a System Card, or adding one failed.
    @State private var systemCardMessage: String?
    @State private var biosMessage: String?
    @State private var pickingNeoGeoBIOS = false
    /// Set when a Neo Geo game is started without its BIOS zip, or adding one failed.
    @State private var neoGeoBIOSMessage: String?
    @State private var pickingConsoleBIOS = false
    /// Set when an Intellivision, ColecoVision or PC-FX game is started without its BIOS, or adding it failed.
    @State private var consoleBIOSMessage: String?
    @State private var encrypted3DS = false
    /// Arcade disc images (ArcadeDisks): the file picker, a copy in progress, and why the last one wasn't added.
    @State private var pickingArcadeDisk = false
    @State private var copyingArcadeDisk = false
    @State private var arcadeDiskMessage: String?
    @State private var pickingArcadeBIOS = false
    @State private var arcadeBIOSMessage: String?
    @State private var vitaFormatAlert = false
    /// An encrypted 3DS game being decrypted on the phone before it starts (see `play`).
    @State private var n3dsDecryption: N3DSDecryptionJob?
    /// Bumped when a BIOS is added, so the screen notices the file the core choice depends on.
    @State private var biosRevision = 0
    /// A Genesis .bin without the Mega Drive header whose checksum is in another console's list (an older build filed
    /// headerless Atari 7800 and 2600 dumps under the Genesis by size).
    @State private var misfiled: (id: UUID, system: GameSystem, name: String)?
    @State private var editingFacts = false
    @State private var naming: CollectionNameRequest?
    @State private var renaming: Game?
    /// The system picker is open (the console pill above the title).
    @State private var changingSystem = false
    /// A menu (Controls, Artwork, Collections, Delete) opened with a controller, as focusable rows (PadFocus).
    @State private var padMenu: PadMenu?
    /// The Cheats screen, opened from the hint shown after the game froze with cheats on (`offerCheatFreezeHint`).
    @State private var showCheatsFromHint = false

    private var game: Game? { library.games.first { $0.id == gameID } }

    /// Which artwork leads the game screen: Automatic, the wide art, the console's box scan, or tall (portrait) art.
    /// A choice made before Automatic existed is kept.
    @AppStorage("detail.coverStyle") private var coverStyle = GameDetailView.automaticCover
    static let automaticCover = "auto"
    private var coverKind: ArtKind {
        if coverStyle == Self.automaticCover {
            // The wide art when the game has a real landscape picture; its box art when it doesn't (as on the PC).
            guard let game else { return .wide }
            if let wide = CoverFiles.image(for: game, exactly: .wide), wide.size.height > 0,
               wide.size.width / wide.size.height >= 1.5 { return .wide }
            return .box
        }
        let kind = ArtKind(rawValue: coverStyle) ?? .wide
        return [.wide, .box, .portrait].contains(kind) ? kind : .wide
    }

    @State private var saveCount = 0
    @State private var latestSave: Date?

    var body: some View {
        ZStack {
            AuroraBackground(intensity: 0.7)
            if let game {
                GameBackdrop(game: game)
            }
            if let game {
                GeometryReader { geo in
                    // Landscape gets a side-by-side layout that fits on one screen; portrait keeps the single column.
                    if geo.size.width > geo.size.height && geo.size.width > 600 {
                        landscape(game, size: geo.size)
                    } else {
                        portrait(game)
                    }
                }
            }
        }
        .presentationDragIndicator(.visible)
        .gameRenamePrompt($renaming)
        .sheet(isPresented: $changingSystem) { Group {
            if let game {
                SystemPickerSheet(current: game.system, suggested: SystemPickerSheet.suggestions(for: game)) { system in
                    library.setSystem(system, for: game)
                }
            }
        }.texelEnvironment() }
        // A box scan or tall art the game doesn't have yet is fetched when the player picks that style.
        .task(id: coverStyle) {
            if let game, coverKind != .wide, !game.isDemo { await library.fetchMissingArt(for: game, kinds: [coverKind]) }
        }
        .fullScreenCover(item: $playing, onDismiss: {
            cloudSync.endPlaying(playbackToken)
            CrashReporter.shared.gameEnded()
            // The game froze with cheats on: say so once it has closed, after the cover has gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { offerCheatFreezeHint() }
            // After a few good sessions, a rating; never during a game.
            if PlaySessions.shared.end(reportCount: CrashReporter.shared.reports.count) == .rating {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { PlaySessions.requestRating() }
            }
        }) { game in GamePlayerScreen(game: game).texelEnvironment() }
        .sheet(isPresented: $editingFacts) { Group {
            if let game { GameFactsEditor(game: game) }
        }.texelEnvironment() }
        .collectionNamePrompt($naming)
        .alert("This Vita game is encrypted", isPresented: $vitaFormatAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Kestrel Lab plays PS Vita games that are decrypted: a .vpk, or a game folder (with eboot.bin and sce_sys) that has no sce_pfs folder. This copy is encrypted: a PlayStation Store package (.pkg) or a protected dump (a folder with sce_pfs). Decrypt it on your Vita or in Vita3K on a computer and import the decrypted copy. The Vita options below show what this game has.")
        }
        .alert("This 3DS game is encrypted", isPresented: $encrypted3DS) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Add aes_keys.txt in Settings › System files › Nintendo 3DS (the keys dumped from your own 3DS). Kestrel Lab then decrypts this game on your iPhone, once, and starts it.")
        }
        .sheet(isPresented: $showSaveFiles) { Group {
            if let game { GameSaveFilesView(game: game) }
        }.texelEnvironment() }
        .sheet(isPresented: $showSaves, onDismiss: startChosenSave) { Group {
            if let game {
                GameSavesView(game: game) { slot in
                    saveToStart = slot
                    showSaves = false
                }
            }
        }.texelEnvironment() }
        .sheet(isPresented: $showAddOns) { Group {
            if let game { GameAddOnsView(game: game) }
        }.texelEnvironment() }
        .sheet(isPresented: $showPreferences) { Group {
            if let game { GamePreferencesView(game: game) }
        }.texelEnvironment() }
        .sheet(isPresented: $showNetplay) { Group {
            if let game { NetplaySheet(game: game, file: GameCubeDiscSet.launch(for: game, in: library).file) }
        }.padFocusScope("netplay", back: { showNetplay = false }).texelEnvironment() }
        .onChange(of: NetplayLobby.shared.gameToOpen, initial: true) { _, id in
            // Both players agreed on this game: it starts here (a game already open restarts itself, PlayerView).
            guard let id, id == gameID, playing == nil else { return }
            NetplayLobby.shared.gameToOpen = nil
            showNetplay = false
            // After the online sheet has gone, so the game can cover the page.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if playing == nil { play() } }
        }
        .onChange(of: PCNetplay.shared.gameToOpen, initial: true) { _, id in
            // A room with a PC is ready for this game: it starts here (a game already open restarts itself, PlayerView).
            guard let id, id == gameID, playing == nil else { return }
            PCNetplay.shared.gameToOpen = nil
            showNetplay = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { if playing == nil { play() } }
        }
        .sheet(isPresented: $showVitaSystemFiles) { Group {
            NavigationStack {
                VitaSystemSettings()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showVitaSystemFiles = false }
                        }
                    }
            }
        }.padFocusScope("vita-settings", back: { showVitaSystemFiles = false }).texelEnvironment() }
        .sheet(item: $decryption, onDismiss: {
            // The folder no longer has sce_pfs, so Play now starts the game normally.
            if playAfterDecryption { playAfterDecryption = false; play() }
        }) { job in Group {
            VitaDecryptionView(job: job) { decrypted in
                playAfterDecryption = decrypted
                decryption = nil
                if !decrypted { withAnimation { showVitaOptions = true; showCoreNotice = true } }
            }
        }.texelEnvironment() }
        .sheet(item: $n3dsDecryption, onDismiss: {
            // The file is decrypted now (or a .cia became its .cxi), so Play starts the game normally.
            if playAfterDecryption { playAfterDecryption = false; play() }
        }) { job in Group {
            N3DSDecryptionView(job: job) { decrypted in
                if decrypted, let game, let file = job.replacementFile {
                    library.replaceLaunchFile(of: game, with: file.lastPathComponent)
                }
                playAfterDecryption = decrypted
                n3dsDecryption = nil
            }
        }.texelEnvironment() }
        .sheet(isPresented: $showCoverPicker) { Group {
            if let game { CoverPickerSheet(game: game) }
        }.texelEnvironment() }
        .photosPicker(isPresented: $showPhotoPicker, selection: $pickedPhoto, matching: .images)
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let cover = CoverFiles.normalized(data) {
                    library.setArt(cover, kind: .box, for: gameID)
                    coverNote = nil
                }
                pickedPhoto = nil
            }
        }
        .confirmationDialog("Delete this game and its files?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let game { library.delete(game) }
                dismiss()
            }
        }
        .sheet(isPresented: $showShortcutHelp) { Group {
            if let game { ShortcutHelpSheet(game: game) }
        }.texelEnvironment() }
        .sheet(isPresented: $showCheatsFromHint) { Group {
            if let game { GameCheatsView(game: game, rom: library.fileURL(for: game), session: nil) }
        }.texelEnvironment() }
        .padMenu($padMenu)
        // Every control on the page is reachable with a controller: Play first, B closes, Y favorites.
        .padFocusScope("detail", initial: "play", suspended: padBusy, back: { dismiss() }, extra: { command in
            guard command == .favorite, let game else { return false }
            library.toggleFavorite(game)
            return true
        })
        #if DEBUG
        .task {
            // Test hook: `-autoPlay` starts the game as soon as its detail screen opens.
            if ProcessInfo.processInfo.arguments.contains("-autoPlay") { play() }
            // Test hook: `-openGameSettings` opens the game's settings (Enhancements, texture packs).
            if ProcessInfo.processInfo.arguments.contains("-openGameSettings") { showPreferences = true }
        }
        #endif
        // The controller grid's Hold A › Game settings opens the page with its settings showing.
        .task { if GameSettingsRequest.take(gameID) { showPreferences = true } }
        .task { if PlayRequest.take(gameID) { play() } }
        // The game froze last time while cheats were on: once the page has settled, the hint (once per incident).
        .task {
            try? await Task.sleep(for: .milliseconds(600))
            offerCheatFreezeHint()
        }
    }

    // MARK: - Layouts

    /// Portrait: the cover on top of the blurred artwork, then the console and title, the details as pills, Play, the
    /// game's settings as a two-by-two grid and the quick actions, so most of it fits on one screen.
    private func portrait(_ game: Game) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GameArtwork(game: game, showsTitle: false, art: coverKind, showsSystemTag: false,
                            matchesSpace: coverStyle == Self.automaticCover)
                    .aspectRatio(coverKind.aspectRatio(for: game.system), contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: coverKind == .wide ? 24 : 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: coverKind == .wide ? 24 : 14, style: .continuous)
                            .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.5), radius: 22, y: 10)
                    // A tall cover keeps a sensible height and sits in the middle.
                    .frame(maxHeight: coverKind == .wide ? nil : 340)
                    .frame(maxWidth: .infinity)
                    // Clear of the sheet's drag handle.
                    .padding(.top, 26)

                titleBlock(game, size: 28)
                detailChips(game)
                playButton
                netplayButton(game)
                watchButton(game)
                notices(game)
                // Not lazy, so a controller can reach cells below the screen (they report where they are only once built).
                EqualColumns(columns: 2, spacing: 10, rowSpacing: 10) {
                    if game.system.supportsMapping { controlsMenu(game, height: 56, compact: true) }
                    artworkMenu(game, height: 56, compact: true)
                    GameManualCell(game: game, height: 56)
                    if offersSaves(game) { savesButton(height: 56) } else if hasSaveFiles(game) { saveFilesButton(height: 56) }
                    if RetroAchievements.consoleID(for: game.system) != nil { GameAchievementsButton(game: game, height: 56) }
                    if GameAddOns.supports(game.system) { addOnsButton(game, height: 56) }
                    settingsButton(height: 56)
                }
                CompatibilityCard(game: game)
                gameTip(game)
                secondaryRow(game)
            }
            .padScrollTop()
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The console as a pill above the game's title.
    private func titleBlock(_ game: Game, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // White on the brand colour: the gradient alone as text was too dark on the blurred artwork. Tapping it opens
            // the system picker (Change system).
            Button { changingSystem = true } label: {
                HStack(spacing: 4) {
                    Text(game.system.name.uppercased())
                        .font(.caption.weight(.heavy))
                        .tracking(1.2)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Theme.brand, in: Capsule())
            }
            .buttonStyle(.plain)
            .padFocusable("system", cornerRadius: 12) { changingSystem = true }
            .padScrollsToTop(["system"])
            .accessibilityLabel("System: \(game.system.name)")
            .accessibilityHint("Change system")
            .accessibilityIdentifier("detail.system")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(game.displayTitle)
                    .font(Theme.display(size))
                    .lineLimit(3)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                // Rename: the player's own name for the game.
                Button { renaming = game } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.v)
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rename game")
                .accessibilityIdentifier("detail.rename")
            }
        }
    }

    /// Landscape: the game's artwork blurred behind everything, the cover and quick actions on the left, and the title,
    /// details, Play and the game's settings on the right, all on one screen.
    private func landscape(_ game: Game, size: CGSize) -> some View {
        // An iPhone held sideways is short: smaller margins, the cover sized to the height, three buttons to a row and
        // the details starting at the top, so the page fits instead of spilling far below the screen.
        let short = size.height < 520
        let padding: CGFloat = short ? 16 : 24, gap: CGFloat = short ? 18 : 24
        let wideArt = coverKind == .wide
        // A box or tall cover is as tall as the screen allows above the quick actions; its column stays wide enough
        // for those three buttons.
        let coverAspect = coverKind.aspectRatio(for: game.system)
        let tallHeight = size.height - 32 - 76
        let wideLimit = short ? max(160, tallHeight * coverAspect) : 440
        let coverWidth = wideArt ? min((size.width - padding * 2 - gap) * (short ? 0.40 : 0.46), 440, wideLimit)
            : min(tallHeight * coverAspect, 440)
        let artWidth = wideArt ? coverWidth : max(coverWidth, short ? 240 : 280)
        let infoWidth = max(200, min(size.width - padding * 2 - gap - artWidth, 520))
        let buttonHeight: CGFloat = short ? 44 : 52
        return ZStack {
            ScrollView {
                HStack(alignment: short ? .top : .center, spacing: gap) {
                    VStack(spacing: short ? 10 : 12) {
                        GameArtwork(game: game, showsTitle: false, art: coverKind, showsSystemTag: false,
                            matchesSpace: coverStyle == Self.automaticCover)
                            .aspectRatio(coverAspect, contentMode: .fit)
                            .frame(width: coverWidth)
                            .clipShape(RoundedRectangle(cornerRadius: wideArt ? 22 : 14, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: wideArt ? 22 : 14, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1) }
                            .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                        secondaryRow(game)
                            .padScrollsToTop(["favorite", "collections", "homeScreen", "delete"])
                    }
                    .frame(width: artWidth)

                    VStack(alignment: .leading, spacing: short ? 10 : 12) {
                        titleBlock(game, size: short ? 22 : 26)
                        detailChips(game)
                        playButton
                        netplayButton(game)
                        watchButton(game)
                        notices(game)
                        EqualColumns(columns: short ? 3 : 2, spacing: short ? 8 : 10, rowSpacing: short ? 8 : 10) {
                            if game.system.supportsMapping { controlsMenu(game, height: buttonHeight, compact: true) }
                            artworkMenu(game, height: buttonHeight, compact: true)
                            GameManualCell(game: game, height: buttonHeight)
                            if offersSaves(game) { savesButton(height: buttonHeight) } else if hasSaveFiles(game) { saveFilesButton(height: buttonHeight) }
                            if RetroAchievements.consoleID(for: game.system) != nil { GameAchievementsButton(game: game, height: buttonHeight) }
                            if GameAddOns.supports(game.system) { addOnsButton(game, height: buttonHeight) }
                            settingsButton(height: buttonHeight)
                        }
                        CompatibilityCard(game: game)
                        if !short { gameTip(game) }
                    }
                    .frame(width: infoWidth, alignment: .leading)
                }
                .padding(.horizontal, padding)
                .padding(.top, short ? 44 : 16)
                .padScrollTop()
                .padding(.bottom, 16)
                .frame(width: size.width)
                .frame(minHeight: size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        // A landscape sheet fills the screen and its swipe-down is easy to miss, so it gets a close button.
        .overlay(alignment: .topLeading) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padFocusable("close", cornerRadius: 19) { dismiss() }
            .padding(.leading, 4)
            .padding(.top, 6)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("detail.close")
        }
    }

    /// Last played, saves, size and date added, as small pills.
    private func detailChips(_ game: Game) -> some View {
        ChipFlow(spacing: 6) {
            chip("clock", game.lastPlayedAt.map { String(format: "Played %@".localized, $0.formatted(.relative(presentation: .named))) } ?? "Not played yet")
            if game.system.supportsSaveStates {
                chip("square.and.arrow.down", saveCount == 0 ? "No saves" : saveCount == 1 ? "1 save" : String(format: "%lld saves".localized, saveCount))
            }
            if game.totalPlaySeconds > 0 {
                chip("hourglass", String(format: "%@ played".localized, Game.playtimeText(game.totalPlaySeconds)))
            }
            chip("internaldrive", game.sizeText)
            chip("calendar", String(format: "Added %@".localized, game.addedAt.formatted(.dateTime.month(.abbreviated).day().year())))
            // Year, genre and players: tap any of them (or "Add details") to change them.
            Button { editingFacts = true } label: {
                HStack(spacing: 6) {
                    if let year = game.releaseYear { factChip("calendar.badge.clock", String(year)) }
                    if let genre = game.genre { factChip("theatermasks", genre) }
                    if let players = game.players {
                        factChip(players == 1 ? "person" : "person.2", players == 1 ? "1 player".localized : String(format: "%lld players".localized, players))
                    }
                    if game.releaseYear == nil && game.genre == nil && game.players == nil {
                        factChip("square.and.pencil", "Add details".localized)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edits the release year, genre and number of players")
        }
        .lineLimit(1)
        .task(id: game.id) { library.fillMissingFacts() }
        // Read again when the Saves screen closes (a save imported there).
        .task(id: "\(game.id.uuidString)-\(showSaves)") {
            let slots = SaveStateStore.slots(for: game.id)
            saveCount = slots.count
            latestSave = slots.first?.date
        }
    }

    private func factChip(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.white.opacity(0.1), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
            .fixedSize()
    }

    private func chip(_ symbol: String, _ text: String) -> some View {
        Label(text.localized, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.white.opacity(0.1), in: Capsule())
            .fixedSize()
    }

    // MARK: - Pieces shared by both layouts

    private var playButton: some View {
        Button(action: play) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "play.fill").font(.system(size: 16, weight: .black)).offset(x: 1)
                Text("Play").font(Theme.display(18))
            }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Theme.brand, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.35), lineWidth: 0.8) }
                .shadow(color: Theme.u.opacity(0.55), radius: 16, y: 6)
        }
        .buttonStyle(PressableStyle())
        .padFocusable("play", cornerRadius: 18, action: play)
        .accessibilityIdentifier("detail.play")
    }

    /// Sends a Game Boy, Color or Advance game to the Apple Watch app (WatchTransfer).
    @ViewBuilder
    private func watchButton(_ game: Game) -> some View {
        let transfer = WatchTransfer.shared
        if !game.isDemo, WatchTransfer.supports(game.system), transfer.watchAppInstalled {
            let state = transfer.states[game.id] ?? .idle
            let send = {
                let file = library.fileURL(for: game)
                transfer.send(file, game: game.id, name: game.displayTitle.replacingOccurrences(of: "/", with: "-") + "." + file.pathExtension.lowercased())
            }
            VStack(spacing: 4) {
                Button(action: send) {
                    Label(state == .sending ? "Sending to Apple Watch…" : (state == .sent ? "On your Apple Watch" : "Send to Apple Watch"),
                          systemImage: state == .sent ? "checkmark.circle.fill" : "applewatch")
                        .font(.callout.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .glassCard(cornerRadius: 14)
                }
                .buttonStyle(PressableStyle())
                .disabled(state == .sending)
                .padFocusable("watch", cornerRadius: 14, action: send)
                .accessibilityIdentifier("detail.watch")
                if case .failed(let message) = state {
                    Text(message).font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }

    /// Online play with a friend (Netplay), for games whose console can play it.
    @ViewBuilder
    private func netplayButton(_ game: Game) -> some View {
        if !game.isDemo, Netplay.mode(for: game.system, kind: LibretroCore.Kind.forGame(game, file: nil)) != nil
            || PCNetplay.supports(game, file: nil) {
            Button { showNetplay = true } label: {
                Label("Play online with a friend", systemImage: "person.2.fill")
                    .font(.callout.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .glassCard(cornerRadius: 14)
            }
            .buttonStyle(PressableStyle())
            .padFocusable("netplay", cornerRadius: 14) { showNetplay = true }
            .accessibilityIdentifier("detail.netplay")
        }
    }

    private func notices(_ game: Game) -> some View {
        VStack(spacing: 12) {
            if let misfiled, misfiled.id == game.id, game.system == .genesis {
                VStack(alignment: .leading, spacing: 10) {
                    Label(String(format: "This looks like a %@ game: %@.".localized, misfiled.system.name, misfiled.name), systemImage: "arrow.left.arrow.right")
                        .font(.callout.weight(.semibold))
                    Text("It has no Genesis header, and its checksum is in that console's game list.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        library.setSystem(misfiled.system, for: game)
                        self.misfiled = nil
                    } label: { Label(String(format: "Move to %@".localized, misfiled.system.name), systemImage: "arrow.right") }
                        .buttonStyle(.bordered)
                        .padFocusable("misfiled", cornerRadius: 8) {
                            library.setSystem(misfiled.system, for: game)
                            self.misfiled = nil
                        }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(cornerRadius: 18)
            }
            setupNotices(game)
        }
        .task(id: game.id) {
            guard game.system == .genesis, !game.isDemo else { return }
            let file = library.fileURL(for: game)
            guard file.pathExtension.lowercased() == "bin", game.sizeBytes <= 16 << 20, !RomIdentifier.isMegaDriveCartridge(file) else { return }
            let others = RomIdentifier.systems(opening: "bin").filter { $0 != .genesis }
            if let match = await GameIdentifier.shared.consoles(matching: file, among: others).first {
                misfiled = (game.id, match.system, match.name)
            }
        }
    }

    @ViewBuilder
    private func setupNotices(_ game: Game) -> some View {
        let _ = biosRevision
        if ScreenshotMode.isOn {
            // Invented games need no system files, so their page shows no setup notice.
            EmptyView()
        } else if game.system == .vita, !game.isDemo {
            DisclosureGroup("Vita options", isExpanded: $showVitaOptions) {
                VitaLicenseView(file: library.fileURL(for: game), showLaunchMessage: showCoreNotice)
                Button {
                    showVitaSystemFiles = true
                } label: {
                    Label("Vita settings", systemImage: "slider.horizontal.3")
                }
                .padFocusable("vitaSettings", cornerRadius: 8) { showVitaSystemFiles = true }
            }
            .padFocusable("vitaOptions", cornerRadius: 10) { withAnimation { showVitaOptions.toggle() } }
        } else if game.system == .arcade, !game.isDemo, let gap = ArcadeSets.missingROMs(in: library.fileURL(for: game)) {
            // A set taken by its name whose ROMs don't all match MAME 0.289's: say so rather than refusing it.
            Label(String(format: "%lld of the %lld ROMs this set needs for MAME %@ aren't in its file (or in its parent or BIOS set). It may not start; a set made for MAME %@ fixes it.".localized,
                         gap.missing, gap.total, ArcadeSets.mameVersion, ArcadeSets.mameVersion),
                  systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(cornerRadius: 18)
        } else if game.system == .ps2, LibretroCore.Kind.playStation2 == .play {
            // Version 1.0 plays PS2 games on the BIOS-based core only: without a BIOS the other core is too slow to
            // enjoy (about 10–16 fps in Shadow of the Colossus). Ask for the player's own BIOS right here.
            VStack(alignment: .leading, spacing: 10) {
                Label("PlayStation 2 games need a BIOS from your own console.", systemImage: "cpu")
                    .font(.callout.weight(.semibold))
                Text((biosMessage ?? "Dump it from your PS2 (it's a 4 MB .bin file), then add it here or in Settings → System files.").localized)
                    .font(.footnote).foregroundStyle(.secondary)
                Button { pickingPS2BIOS = true } label: { Label("Add PS2 BIOS…", systemImage: "plus") }
                    .buttonStyle(.bordered)
                    .padFocusable("addPS2BIOS", cornerRadius: 8) { pickingPS2BIOS = true }
                    .accessibilityIdentifier("detail.addPS2BIOS")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 18)
            .fileImporter(isPresented: $pickingPS2BIOS, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result, !urls.isEmpty else { return }
                do {
                    try SystemFile.ps2BIOS.install(urls)
                    biosMessage = nil
                    biosRevision += 1
                } catch {
                    biosMessage = error.localizedDescription
                }
            }
        } else if needsSystemCard(game) {
            // PC Engine CD games boot from the console's System Card; without one the core can't open them.
            VStack(alignment: .leading, spacing: 10) {
                Label("PC Engine CD games need a System Card from your own console.", systemImage: "cpu")
                    .font(.callout.weight(.semibold))
                Text((systemCardMessage ?? "Dump it from your own System Card (version 3, syscard3.pce, runs nearly every CD game), then add it here or in Settings → System files. HuCard games don't need it.").localized)
                    .font(.footnote).foregroundStyle(.secondary)
                Button { pickingSystemCard = true } label: { Label("Add System Card…", systemImage: "plus") }
                    .buttonStyle(.bordered)
                    .padFocusable("addSystemCard", cornerRadius: 8) { pickingSystemCard = true }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 18)
            .fileImporter(isPresented: $pickingSystemCard, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                guard case .success(let urls) = result, !urls.isEmpty else { return }
                do {
                    _ = try SystemFile.pceSystemCard.install(urls)
                    systemCardMessage = nil
                    biosRevision += 1
                } catch {
                    systemCardMessage = error.localizedDescription
                }
            }
        } else if needsNeoGeoBIOS(game) {
            // Geolith boots every game through the console's own BIOS, which the player adds (NeoGeo).
            let cd = game.system == .neoGeoCD
            VStack(alignment: .leading, spacing: 10) {
                Label(cd ? "Neo Geo CD games need the BIOS from your own console." : "Neo Geo games need a BIOS from your own system.",
                      systemImage: "cpu")
                    .font(.callout.weight(.semibold))
                Text((neoGeoBIOSMessage ?? (cd
                    ? "Add neocdz.zip (MAME's Neo Geo CDZ BIOS set, from your own console) here or in Settings → System files."
                    : "Add aes.zip (home console) or neogeo.zip (arcade), MAME's BIOS sets from your own system, here or in Settings → System files.")).localized)
                    .font(.footnote).foregroundStyle(.secondary)
                Button { pickingNeoGeoBIOS = true } label: { Label("Add BIOS…", systemImage: "plus") }
                    .buttonStyle(.bordered)
                    .padFocusable("addNeoGeoBIOS", cornerRadius: 8) { pickingNeoGeoBIOS = true }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 18)
            .fileImporter(isPresented: $pickingNeoGeoBIOS, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result, !urls.isEmpty else { return }
                do {
                    _ = try (cd ? SystemFile.neoGeoCDBIOS : SystemFile.neoGeoBIOS).install(urls)
                    neoGeoBIOSMessage = nil
                    biosRevision += 1
                } catch {
                    neoGeoBIOSMessage = error.localizedDescription
                }
            }
        } else if let bios = missingConsoleBIOS(game) {
            // The Intellivision, ColecoVision and PC-FX cores start every game through the console's own BIOS, and the
            // C64 through the player's own ROMs.
            VStack(alignment: .leading, spacing: 10) {
                Label(biosHeadline(bios, for: game.system),
                      systemImage: "cpu")
                    .font(.callout.weight(.semibold))
                Text(consoleBIOSMessage ?? bios.detail.localized + " " + "Add it here or in Settings → System files.".localized)
                    .font(.footnote).foregroundStyle(.secondary)
                Button { pickingConsoleBIOS = true } label: { Label(bios == .c64ROMs ? "Add C64 ROMs…" : bios.computerSystem != nil ? "Add ROMs…" : "Add BIOS…", systemImage: "plus") }
                    .buttonStyle(.bordered)
                    .padFocusable("addConsoleBIOS", cornerRadius: 8) { pickingConsoleBIOS = true }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 18)
            .fileImporter(isPresented: $pickingConsoleBIOS, allowedContentTypes: [.item], allowsMultipleSelection: bios.allowsMultiple) { result in
                guard case .success(let urls) = result, !urls.isEmpty else { return }
                do {
                    _ = try bios.install(urls)
                    consoleBIOSMessage = nil
                    biosRevision += 1
                } catch {
                    consoleBIOSMessage = error.localizedDescription
                }
            }
        } else if let arcade = arcadeNotice(game) {
            // Arcade games that need a disc image (CPS3 CDs, laserdiscs) or are played with a light gun.
            VStack(alignment: .leading, spacing: 10) {
                if !arcade.support.isEmpty {
                    Label(String(format: "Needs %@".localized, arcade.support.map { $0 + ".zip" }.joined(separator: ", ")), systemImage: "cpu")
                        .font(.callout.weight(.semibold))
                    Text(arcadeBIOSMessage ?? String(format: "MAME %@ BIOS or device sets from your own system. Add them here, in Settings › System files, or with your games.".localized,
                                                     ArcadeSets.mameVersion))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button { pickingArcadeBIOS = true } label: { Label("Add BIOS…", systemImage: "plus") }
                        .buttonStyle(.bordered)
                        .padFocusable("addArcadeBIOS", cornerRadius: 8) { pickingArcadeBIOS = true }
                        .accessibilityIdentifier("detail.addArcadeBIOS")
                        // On the button: two file pickers on one view don't both work.
                        .fileImporter(isPresented: $pickingArcadeBIOS, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                            guard case .success(let urls) = result, !urls.isEmpty else { return }
                            do {
                                _ = try SystemFile.arcadeBIOS.install(urls)
                                arcadeBIOSMessage = nil
                                biosRevision += 1
                            } catch {
                                arcadeBIOSMessage = error.localizedDescription
                            }
                        }
                }
                if !arcade.disks.isEmpty, arcade.disks.allSatisfy({ arcade.undumped.contains($0) }) {
                    // Every American Laser Games laserdisc: MAME lists it as never dumped, so there is no file to look for.
                    Label("MAME has no good dump of this game's laserdisc yet, so it can't run.", systemImage: "opticaldisc")
                        .font(.callout.weight(.semibold))
                    Text(arcadeDiskMessage ?? String(format: "A disc image you made from your own laserdisc, named %@.chd, can still be tried: MAME opens it unchecked.".localized,
                                                      arcade.disks[0]))
                        .font(.footnote).foregroundStyle(.secondary)
                } else if !arcade.disks.isEmpty {
                    Label(String(format: "Needs %@".localized, arcade.disks.map { $0 + ".chd" }.joined(separator: ", ")), systemImage: "opticaldisc")
                        .font(.callout.weight(.semibold))
                    Text(arcadeDiskMessage ?? String(format: "This game plays from its disc. Add your own disc image, a CHD file named %@.chd, here or with your games.".localized,
                                                      arcade.disks[0]))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if !arcade.disks.isEmpty {
                    Button { pickingArcadeDisk = true } label: {
                        Label(copyingArcadeDisk ? "Adding CHD…" : "Add CHD…", systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                    .disabled(copyingArcadeDisk)
                    .padFocusable("addArcadeCHD", cornerRadius: 8) { if !copyingArcadeDisk { pickingArcadeDisk = true } }
                    .accessibilityIdentifier("detail.addArcadeCHD")
                }
                if arcade.lightgun {
                    Label("Light gun: tap the picture to shoot there. Tap with two fingers to reload.", systemImage: "scope")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if arcade.imperfect {
                    Text("MAME's copy of the laserdisc is marked imperfect.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if arcade.preliminary {
                    Text("MAME lists this game as not fully working yet.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(cornerRadius: 18)
            .fileImporter(isPresented: $pickingArcadeDisk, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                guard case .success(let urls) = result, let url = urls.first else { return }
                let set = arcade.set
                copyingArcadeDisk = true
                Task {
                    // Disc images are large (a laserdisc is several GB): copy off the main thread.
                    let failure: String? = await Task.detached {
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        do { try ArcadeSets.installDisk(url, forSet: set); return nil } catch { return error.localizedDescription }
                    }.value
                    copyingArcadeDisk = false
                    arcadeDiskMessage = failure
                    BIOSFolder.changed()
                    biosRevision += 1
                }
            }
        } else if showCoreNotice {
            Text(game.system == .dreamcast
                 ? "Dreamcast support is coming in a Kestrel Lab update. \(game.displayTitle) stays in your library and will play once it arrives."
                 : "The \(game.system.name) core isn't in this build yet. \(game.displayTitle) is in your library and will run once it is added.")
                .font(.callout)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(cornerRadius: 18)
        }
    }

    /// Games whose save states the Saves screen lists and can start from (they open in `PlayerView`). Its last row
    /// leads to the same Save files screen the other consoles get directly.
    private func offersSaves(_ game: Game) -> Bool {
        game.system.supportsSaveStates && !game.usesWebPS2Core && !game.isDemo
    }

    private func savesButton(height: CGFloat) -> some View {
        Button { showSaves = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Saves").lineLimit(1).minimumScaleFactor(0.8)
                    Text(verbatim: saveCount == 0 ? "No saves".localized
                         : saveCount == 1 ? "1 save".localized : String(format: "%lld saves".localized, saveCount))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            .padding(.horizontal, 16)
            .glassCard(cornerRadius: 18)
        }
        .accessibilityIdentifier("game.saves")
        .padFocusable("saves") { showSaves = true }
    }

    /// The Saves screen has closed after a save was picked: the game starts from it, after the same checks as Play.
    private func startChosenSave() {
        guard let slot = saveToStart else { return }
        saveToStart = nil
        GameSaveStart.pending = slot
        play()
        // Play stopped short (a BIOS to add, a game to decrypt first): the save isn't kept for a later start.
        if playing == nil { GameSaveStart.pending = nil }
    }

    private func hasSaveFiles(_ game: Game) -> Bool {
        // Switch and Wii U saves move with Kestrel Labs' save export and import.
        (game.system != .wiiu && game.system != .nintendoSwitch || KestrelLabs.saveTransfer) && !game.usesWebPS2Core
    }

    private func artworkMenu(_ game: Game, height: CGFloat, compact: Bool = false) -> some View {
        Menu {
            Button { findCover(game) } label: { Label("Find artwork automatically", systemImage: "wand.and.stars") }
            Button { showCoverPicker = true } label: { Label("Choose artwork", systemImage: "square.grid.2x2") }
            Picker(selection: $coverStyle) {
                Label("Automatic", systemImage: "wand.and.stars").tag(Self.automaticCover)
                Label("Wide art", systemImage: "rectangle").tag(ArtKind.wide.rawValue)
                Label("Box art", systemImage: "shippingbox").tag(ArtKind.box.rawValue)
                Label("Tall art", systemImage: "rectangle.portrait").tag(ArtKind.portrait.rawValue)
            } label: {
                Label("Cover style", systemImage: "rectangle.portrait.on.rectangle.portrait")
            }
            .pickerStyle(.menu)
            if game.coverUpdatedAt != nil {
                Button { resetCover(game) } label: { Label("Reset to automatic artwork", systemImage: "arrow.uturn.backward") }
                Button(role: .destructive) { library.removeArt(for: game) } label: { Label("Remove artwork", systemImage: "trash") }
            }
        } label: {
            if compact {
                compactCell("Artwork", "photo.on.rectangle", value: coverNote ?? (game.coverUpdatedAt == nil ? "None" : "Set"), height: height)
            } else {
            HStack {
                Label("Artwork", systemImage: "photo.on.rectangle")
                Spacer()
                Text((coverNote ?? (game.coverUpdatedAt == nil ? "None" : "Set")).localized).foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: height)
            .glassCard(cornerRadius: 18)
            }
        }
        .padFocusable("artwork", cornerRadius: compact ? 16 : 18) { padMenu = artworkPadMenu(game) }
    }

    /// The Artwork menu's choices, for a controller (`PadMenu`).
    private func artworkPadMenu(_ game: Game) -> PadMenu {
        var items = [
            PadMenuItem(title: "Find artwork automatically".localized, systemImage: "wand.and.stars") { findCover(game) },
            PadMenuItem(title: "Choose artwork".localized, systemImage: "square.grid.2x2") { showCoverPicker = true },
        ]
        let styles: [(String, String, String)] = [(Self.automaticCover, "Automatic", "wand.and.stars"),
                                                  (ArtKind.wide.rawValue, "Wide art", "rectangle"),
                                                  (ArtKind.box.rawValue, "Box art", "shippingbox"),
                                                  (ArtKind.portrait.rawValue, "Tall art", "rectangle.portrait")]
        for (value, title, symbol) in styles {
            items.append(PadMenuItem(title: title.localized, systemImage: symbol, checked: coverStyle == value) {
                coverStyle = value
            })
        }
        if game.coverUpdatedAt != nil {
            items.append(PadMenuItem(title: "Reset to automatic artwork".localized, systemImage: "arrow.uturn.backward") { resetCover(game) })
            items.append(PadMenuItem(title: "Remove artwork".localized, systemImage: "trash", destructive: true) { library.removeArt(for: game) })
        }
        return PadMenu(title: "Artwork".localized, items: items)
    }

    /// A two-line menu cell for the landscape grid: icon, title, and the current choice underneath.
    private func compactCell(_ title: String, _ symbol: String, value: String, height: CGFloat) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title.localized).font(.subheadline.weight(.semibold))
                Text(value.localized).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(height: height)
        .glassCard(cornerRadius: 16)
    }

    private func controlsMenu(_ game: Game, height: CGFloat, compact: Bool = false) -> some View {
        Menu {
            Button("Use the \(game.system.name) profile") { mappings.setChoice(nil, for: game) }
            ForEach(mappings.profiles(for: game.system)) { profile in
                Button(profile.name) { mappings.setChoice(profile, for: game) }
            }
        } label: {
            if compact {
                compactCell("Controls", "gamecontroller", value: mappings.active(for: game)?.name ?? "Standard", height: height)
            } else {
            HStack {
                Label("Controls", systemImage: "gamecontroller")
                Spacer()
                Text(mappings.active(for: game)?.name ?? "Standard").foregroundStyle(.secondary)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: height)
            .glassCard(cornerRadius: 18)
            }
        }
        .padFocusable("controls", cornerRadius: compact ? 16 : 18) { padMenu = controlsPadMenu(game) }
    }

    /// The Controls menu's choices, for a controller (`PadMenu`).
    private func controlsPadMenu(_ game: Game) -> PadMenu {
        let chosen = mappings.choice(for: game)
        var items = [PadMenuItem(title: String(format: "Use the %@ profile".localized, game.system.name), checked: chosen == nil) {
            mappings.setChoice(nil, for: game)
        }]
        for profile in mappings.profiles(for: game.system) {
            items.append(PadMenuItem(title: profile.name, checked: chosen?.id == profile.id) { mappings.setChoice(profile, for: game) })
        }
        return PadMenu(title: "Controls".localized, items: items)
    }

    private func saveFilesButton(height: CGFloat) -> some View {
        Button { showSaveFiles = true } label: {
            Label("Save files", systemImage: "externaldrive")
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .padding(.horizontal, 16)
                .glassCard(cornerRadius: 18)
        }
        .padFocusable("saveFiles") { showSaveFiles = true }
    }

    /// One tip at a time on a game's page (TexelTips): first where save files are (for consoles that have them), then
    /// Hold sideways for the DS on the iPhone Duo, otherwise playing on a TV.
    @ViewBuilder
    private func gameTip(_ game: Game) -> some View {
        if hasSaveFiles(game), SaveFilesTip().shouldDisplay {
            TipView(SaveFilesTip()).tipBackground(.white.opacity(0.08))
        } else if game.system == .nds && FoldingPhone.isCurrent {
            TipView(SidewaysTip()).tipBackground(.white.opacity(0.08))
        } else {
            TipView(TVTip()).tipBackground(.white.opacity(0.08))
        }
    }

    /// A game's update and DLC (Switch, Wii U, 3DS): what is installed, and the sheet to add or remove them.
    private func addOnsButton(_ game: Game, height: CGFloat) -> some View {
        Button { showAddOns = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Updates and DLC").lineLimit(1).minimumScaleFactor(0.8)
                    Text(verbatim: addOnsSummary ?? " ")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            .padding(.horizontal, 16)
            .glassCard(cornerRadius: 18)
        }
        .accessibilityIdentifier("game.addOns")
        .padFocusable("addOns") { showAddOns = true }
        // Read again after the sheet closes.
        .task(id: showAddOns) {
            guard !showAddOns else { return }
            let file = library.fileURL(for: game)
            addOnsSummary = await Task.detached(priority: .utility) { GameAddOns.read(game, file: file).summary }.value
        }
    }

    private func settingsButton(height: CGFloat) -> some View {
        Button { showPreferences = true } label: {
            Label("Game settings", systemImage: "slider.horizontal.3")
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .padding(.horizontal, 16)
                .glassCard(cornerRadius: 18)
        }
        .padFocusable("settings") { showPreferences = true }
    }

    private func secondaryRow(_ game: Game) -> some View {
        HStack(spacing: 12) {
            secondary(game.isFavorite ? "Favorited" : "Favorite", game.isFavorite ? "star.fill" : "star") {
                library.toggleFavorite(game)
            }
            .padFocusable("favorite") { library.toggleFavorite(game) }
            CollectionMenu(game: game) { naming = .create(adding: game.id) }
                .labelStyle(SecondaryTileLabel())
                .buttonStyle(.plain)
                .padFocusable("collections") { padMenu = collectionsPadMenu(game) }
            secondary("Home Screen", "plus.app") { showShortcutHelp = true }
                .padFocusable("homeScreen") { showShortcutHelp = true }
            secondary("Delete", "trash") { confirmDelete = true }
                .padFocusable("delete") { padMenu = deletePadMenu(game) }
        }
    }

    /// The Collections menu's choices, for a controller (`PadMenu`).
    private func collectionsPadMenu(_ game: Game) -> PadMenu {
        var items = library.collections.map { collection in
            PadMenuItem(title: collection.name, checked: collection.gameIDs.contains(game.id)) {
                library.toggle(game.id, in: collection.id)
            }
        }
        items.append(PadMenuItem(title: "New collection…".localized, systemImage: "plus") { naming = .create(adding: game.id) })
        return PadMenu(title: "Collections".localized, items: items)
    }

    /// The delete confirmation, for a controller (a confirmation dialog can't be answered with one).
    private func deletePadMenu(_ game: Game) -> PadMenu {
        PadMenu(title: "Delete this game and its files?".localized, items: [
            PadMenuItem(title: "Delete".localized, systemImage: "trash", destructive: true) {
                library.delete(game)
                dismiss()
            },
            PadMenuItem(title: "Cancel".localized) {},
        ])
    }

    /// True while something the page shows can't be driven with a controller (an alert, a file picker) or has its own
    /// controller handling (a sheet): the page's own handler stays quiet so B doesn't close it underneath.
    private var padBusy: Bool {
        playing != nil || padMenu != nil || changingSystem || editingFacts || renaming != nil || naming != nil
            || confirmDelete || vitaFormatAlert || encrypted3DS || showSaveFiles || showPreferences
            || showSaves || showAddOns
            || showNetplay || showVitaSystemFiles || decryption != nil || n3dsDecryption != nil || showCoverPicker
            || showPhotoPicker || showShortcutHelp || pickingPS2BIOS || pickingSystemCard || pickingNeoGeoBIOS
            || pickingConsoleBIOS || pickingArcadeDisk || pickingArcadeBIOS || showCheatsFromHint
    }

    /// Kestrel Lab: the game stopped responding (or didn't close normally) last time while cheats were on
    /// (`CheatFreezeWatch`). Shown once per incident, as focusable choices so a controller can answer it too.
    private func offerCheatFreezeHint() {
        guard let game, playing == nil, padMenu == nil, !padBusy else { return }
        guard let incident = CheatFreezeWatch.pending(for: game.id) else { return }
        CheatFreezeWatch.shown(for: game.id)
        let id = game.id
        let title = CheatFreezeWatch.title(incident)
        let message = CheatFreezeWatch.message(incident)
        let items: [PadMenuItem] = [
            PadMenuItem(title: "Turn them off".localized, systemImage: "nosign") { CheatFreezeWatch.turnOff(incident, for: id) },
            PadMenuItem(title: "Open Cheats".localized, systemImage: "list.bullet") { showCheatsFromHint = true },
            PadMenuItem(title: "Keep them".localized, systemImage: "checkmark") {},
        ]
        padMenu = PadMenu(title: title, message: message, items: items)
    }

    private func resetCover(_ game: Game) {
        coverNote = "Searching"
        Task {
            switch await library.resetArt(for: game) {
            case .found: coverNote = nil
            case .noneFound: coverNote = "No match"
            case .unreachable: coverNote = "Offline"
            }
        }
    }

    private func findCover(_ game: Game) {
        coverNote = "Searching"
        Task {
            let found = await library.fetchArt(for: game)
            coverNote = found > 0 ? nil : "No match"
        }
    }

    /// A Neo Geo game whose BIOS zip isn't in System files (aes.zip or neogeo.zip; neocdz.zip for a CD).
    private func needsNeoGeoBIOS(_ game: Game) -> Bool {
        _ = biosRevision
        return GameLaunch.needsNeoGeoBIOS(game)
    }

    /// The BIOS an Intellivision, ColecoVision or PC-FX game still needs, or nil. The Intellivision needs both its files.
    /// The line over the BIOS card: the C64's ROMs, another computer's ROMs, or a console's BIOS.
    private func biosHeadline(_ bios: SystemFile, for system: GameSystem) -> String {
        if bios == .c64ROMs { return "Commodore 64 games need the ROMs from your own C64.".localized }
        if bios.computerSystem != nil { return String(format: "%@ games need the ROMs from your own computer.".localized, system.name) }
        return String(format: "%@ games need the BIOS from your own console.".localized, system.name)
    }

    private func missingConsoleBIOS(_ game: Game) -> SystemFile? {
        _ = biosRevision
        return GameLaunch.missingConsoleBIOS(game, file: library.fileURL(for: game))
    }

    private func needsSystemCard(_ game: Game) -> Bool { GameLaunch.needsSystemCard(game, file: library.fileURL(for: game)) }
    /// A PC Engine CD-ROM² game (a disc image, not a HuCard) with no System Card installed.
    /// For an arcade game: the disc images it still needs and whether it is a light-gun game. Nil when neither.
    private func arcadeNotice(_ game: Game) -> (set: String, support: [String], disks: [String], undumped: [String], imperfect: Bool, lightgun: Bool, preliminary: Bool)? {
        _ = biosRevision
        guard game.system == .arcade else { return nil }
        let file = library.fileURL(for: game)
        let name = file.deletingPathExtension().lastPathComponent.lowercased()
        guard let set = ArcadeSets.set(named: name) else { return nil }
        let disks = ArcadeSets.missingDisks(for: name, gameFolder: file.deletingLastPathComponent())
        let support = ArcadeSets.missingSupportSets(for: name, gameFolder: file.deletingLastPathComponent())
        let imperfect = !set.imperfectDisks.isEmpty
        return disks.isEmpty && support.isEmpty && !set.usesLightgun && !imperfect ? nil
            : (name, support, disks, set.undumpedDisks, imperfect, set.usesLightgun, set.s == "p")
    }


    private func play() {
        guard let game else { return }
        if ScreenshotMode.isOn {
            // Prepared pictures play for any console: no core, BIOS or system files needed.
            playing = game
            return
        }
        let hasCore = GameLaunch.hasCore(game)
        // PS2 needs the player's BIOS in this version (see `notices`): the button doesn't start the slow core.
        #if DEBUG
        let allowsSlowPS2 = ProcessInfo.processInfo.arguments.contains("-allowPS2WithoutBIOS")
        #else
        let allowsSlowPS2 = false
        #endif
        if game.system == .ps2, LibretroCore.Kind.playStation2 == .play, !allowsSlowPS2 {
            biosMessage = "Add your PS2 BIOS to play this game. It's a 4 MB .bin file dumped from your own PS2."
            return
        }
        if needsSystemCard(game) {
            systemCardMessage = "Add your System Card to play this CD game. It's a .pce file dumped from your own System Card (version 3 is best)."
            return
        }
        if needsNeoGeoBIOS(game) {
            neoGeoBIOSMessage = game.system == .neoGeoCD
                ? "Add your Neo Geo CD BIOS to play this game: neocdz.zip, MAME's BIOS set, from your own console."
                : "Add your Neo Geo BIOS to play this game: aes.zip or neogeo.zip, MAME's BIOS sets, from your own system."
            return
        }
        if let bios = missingConsoleBIOS(game) {
            if bios.computerSystem != nil {
                // The second set of computers: which of the machine's ROMs are still missing for this game.
                let missing: [String] = Computers.missingROMs(for: game.system, file: library.fileURL(for: game),
                                                              model: GamePreferences.read(game.id).computerModel).map(\.title)
                let intro: String = String(format: "Add your %@ ROMs to play this game. ".localized, game.system.name)
                let still: String = String(format: "Still missing: %@.".localized, missing.joined(separator: ", "))
                consoleBIOSMessage = intro + bios.detail.localized + " " + still
                return
            }
            consoleBIOSMessage = bios == .c64ROMs
                ? "Add your C64 ROMs to play this game. ".localized + bios.detail.localized
                    + " " + String(format: "Still missing: %@.".localized, Computers.missingC64ROMs(for: library.fileURL(for: game)).map { file in Computers.c64ROMs.first { $0.file == file }?.title ?? file }.joined(separator: ", "))
                : String(format: "Add your %@ BIOS to play this game. ".localized, game.system.name) + bios.detail.localized
            return
        }
        // Texel's 3DS engine can't open encrypted games: with the player's keys Texel decrypts the game here, once, then
        // starts it; without them it explains how to add them.
        // A .cia whose .cxi was finished just before Texel closed: point the library at the .cxi.
        if game.system == .n3ds, let program = N3DSDecryption.finishedProgram(for: library.fileURL(for: game)) {
            library.replaceLaunchFile(of: game, with: program.lastPathComponent)
        }
        if game.system == .n3ds, N3DSDecryption.needsDecryption(library.fileURL(for: game)) {
            if let job = N3DSDecryptionJob.prepare(launchFile: library.fileURL(for: game), title: game.title) {
                job.start()
                n3dsDecryption = job
            } else {
                encrypted3DS = true
            }
            return
        }
        if game.system == .vita, VitaContent.needsInstaller(library.fileURL(for: game)) {
            // A protected folder with its license and the player's keys is decrypted here, then starts. Anything
            // else (a .pkg, no license, no keys) opens the Vita options, which say what's missing.
            if let job = VitaDecryptionJob.prepare(launchFile: library.fileURL(for: game), title: game.title) {
                job.start()
                decryption = job
            } else {
                vitaFormatAlert = true
                withAnimation { showVitaOptions = true; showCoreNotice = true }
            }
            return
        }
        // Only a game that actually starts counts as played (not a Dreamcast game waiting for its core, or a demo).
        if game.system != .vita, hasCore, !game.isDemo { library.markPlayed(game) }
        if hasCore, !game.isDemo {
            cloudSync.beginPlaying(playbackToken)
            playing = game
            return
        }
        withAnimation { showCoreNotice = true }
    }

    private func secondary(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                Text(title.localized).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 64)
            .glassCard(cornerRadius: 18)
        }
        .buttonStyle(.plain)
    }
}

/// A Menu drawn like the secondary buttons beside it (icon over a caption, glass card).
private struct SecondaryTileLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 6) {
            configuration.icon.font(.system(size: 18, weight: .semibold))
            configuration.title.font(.caption).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 64)
        .glassCard(cornerRadius: 18)
    }
}

/// Explains how to put one game on the Home Screen with its own picture, using the Shortcuts app.
private struct ShortcutHelpSheet: View {
    let game: Game
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var link: String { "texel://game/\(game.id.uuidString)" }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("Open Shortcuts and create a new shortcut.", systemImage: "1.circle.fill")
                    Label("Add the Kestrel Lab action Open Game and choose \(game.displayTitle).", systemImage: "2.circle.fill")
                    Label("Tap Share, then Add to Home Screen. Pick a name and your own image there.", systemImage: "3.circle.fill")
                } footer: {
                    Text("The icon opens \(game.displayTitle) directly.")
                }
                Section("Direct link") {
                    Text(link).font(Theme.mono(12)).textSelection(.enabled)
                    Button("Copy link") { UIPasteboard.general.string = link }
                        .padRow("copy") { UIPasteboard.general.string = link }
                }
                Section {
                    Button("Open Shortcuts") { openShortcuts() }
                        .padRow("shortcuts") { openShortcuts() }
                }
            }
            .labelStyle(.tealIcon)
            .navigationTitle("Add to Home Screen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .padFocusScope("home-screen-help", initial: "copy", back: { dismiss() })
        }
        .presentationDetents([.medium, .large])
    }

    private func openShortcuts() {
        if let url = URL(string: "shortcuts://create-shortcut") { openURL(url) }
    }
}

/// Equal-width columns filled row by row, like a LazyVGrid of flexible columns but with every cell built at once, so a
/// controller can reach cells below the screen (PadFocus finds controls by where they are).
private struct EqualColumns: Layout {
    var columns: Int
    var spacing: CGFloat
    var rowSpacing: CGFloat

    private func cellWidth(_ width: CGFloat) -> CGFloat {
        let count = CGFloat(max(columns, 1))
        return max(0, (width - spacing * (count - 1)) / count)
    }

    private func rowHeights(cell: CGFloat, subviews: Subviews) -> [CGFloat] {
        let count = max(columns, 1)
        return stride(from: 0, to: subviews.count, by: count).map { start in
            (start..<min(start + count, subviews.count))
                .map { subviews[$0].sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }
                .max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat
        if let proposed = proposal.width {
            width = proposed
        } else {
            var widest: CGFloat = 0
            for subview in subviews { widest = max(widest, subview.sizeThatFits(.unspecified).width) }
            let count = CGFloat(max(columns, 1))
            let gaps: CGFloat = spacing * CGFloat(max(columns - 1, 0))
            width = widest * count + gaps
        }
        let heights = rowHeights(cell: cellWidth(width), subviews: subviews)
        let total: CGFloat = heights.reduce(0, +)
        let gaps: CGFloat = rowSpacing * CGFloat(max(heights.count - 1, 0))
        return CGSize(width: width, height: total + gaps)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let count = max(columns, 1)
        let cell = cellWidth(bounds.width)
        let heights = rowHeights(cell: cell, subviews: subviews)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for column in 0..<count {
                let index = row * count + column
                guard index < subviews.count else { break }
                let x = bounds.minX + CGFloat(column) * (cell + spacing)
                subviews[index].place(at: CGPoint(x: x + cell / 2, y: y + height / 2), anchor: .center,
                                      proposal: ProposedViewSize(width: cell, height: nil))
            }
            y += height + rowSpacing
        }
    }
}

/// The game's artwork, blurred, behind the whole page, edge to edge.
private struct GameBackdrop: View {
    let game: Game

    var body: some View {
        GeometryReader { geo in
            // Oversized so the blur's soft edges fall off screen whatever the artwork's own shape.
            GameArtwork(game: game, showsTitle: false, art: .wide)
                .frame(width: geo.size.width * 1.6, height: geo.size.height * 1.6)
                .blur(radius: 44)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .opacity(0.55)
        .overlay(LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
        .clipped()
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Lays chips out left to right and wraps to a new line when the row is full.
private struct ChipFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].items.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}


/// What the game page checks before playing, shared with the home screen's Play button, which starts a game straight
/// away when none of it applies and opens the page (to explain) when something does.
enum GameLaunch {
    @MainActor static func hasCore(_ game: Game) -> Bool {
        LibretroCore.Kind.forSystem(game.system) != nil || (game.system == .wiiu && CemuCore.isInstalled)
            || (game.system == .nintendoSwitch && SwitchCore.isInstalled)
            // Old iPhone games run on touchHLE, built into the app (TouchHLE.swift).
            || game.system == .iphoneOS
    }

    /// True when Play can start the game with no page in between: it has a core, needs no BIOS, card or decryption.
    @MainActor static func startsDirectly(_ game: Game, file: URL) -> Bool {
        if ScreenshotMode.isOn { return true }
        guard hasCore(game), !game.isDemo else { return false }
        if game.system == .ps2, LibretroCore.Kind.playStation2 == .play { return false }
        if game.system == .vita || game.system == .n3ds { return false }
        return !needsSystemCard(game, file: file) && !needsNeoGeoBIOS(game) && missingConsoleBIOS(game, file: file) == nil
    }

    static func needsNeoGeoBIOS(_ game: Game) -> Bool {
        guard game.system == .neoGeo || game.system == .neoGeoCD else { return false }
        return NeoGeo.missingBIOS(cd: game.system == .neoGeoCD) != nil
    }

    static func needsSystemCard(_ game: Game, file: URL) -> Bool {
        guard game.system == .pcEngine,
              ["cue", "chd", "ccd", "img", "iso", "m3u"].contains(file.pathExtension.lowercased()) else { return false }
        return SystemFile.pceSystemCard.installed.isEmpty
    }

    static func missingConsoleBIOS(_ game: Game, file: URL) -> SystemFile? {
        switch game.system {
        case .intellivision: return SystemFile.intellivisionBIOS.installed.count < 2 ? .intellivisionBIOS : nil
        case .colecoVision: return SystemFile.colecoBIOS.installed.isEmpty ? .colecoBIOS : nil
        case .pcfx: return SystemFile.pcfxBIOS.installed.isEmpty ? .pcfxBIOS : nil
        // VICE is built without Commodore's ROMs: every game needs the player's KERNAL, BASIC and character ROMs, disk
        // games the 1541 drive ROM too.
        case .c64: return Computers.missingC64ROMs(for: file).isEmpty ? nil : .c64ROMs
        // The second set of computers that need the player's own ROMs (VICE's other machines, the Mac, X1, Apple II).
        case let system where GameSystem.secondComputers.contains(system):
            let missing = Computers.missingROMs(for: system, file: file, model: GamePreferences.read(game.id).computerModel)
            return missing.isEmpty ? nil : SystemFile.computerROMs(for: system)
        // The third batch: O2EM, FreeChaF and EmuSCV start through the console's own BIOS, the CD32 through its own
        // Kickstart and extended ROM, and Flycast's NAOMI and Atomiswave games through the board's BIOS set.
        // Famicom Disk System games start through the Disk System's BIOS.
        case .nes: return game.fileName.lowercased().hasSuffix(".fds") && SystemFile.fdsBIOS.installed.isEmpty ? .fdsBIOS : nil
        case .odyssey2: return SystemFile.odyssey2BIOS.installed.contains("o2rom.bin") ? nil : .odyssey2BIOS
        case .channelF: return SystemFile.channelFBIOS.installed.contains("sl31254.bin")
            && !Set(SystemFile.channelFBIOS.installed).isDisjoint(with: ["sl31253.bin", "sl90025.bin"]) ? nil : .channelFBIOS
        case .superCassetteVision: return SystemFile.scvBIOS.installed.isEmpty ? .scvBIOS : nil
        case .cd32: return SystemFile.cd32ROMs.installed.count < 2 ? .cd32ROMs : nil
        case .naomi: return NaomiSets.installedBIOS.contains { $0.hasPrefix("naomi") || !$0.hasPrefix("awbios") } ? nil : .naomiBIOS
        case .atomiswave: return NaomiSets.installedBIOS.contains { $0.hasPrefix("awbios") } ? nil : .naomiBIOS
        // The fourth batch: zcdi runs the CD-i's own BIOS, JollyCV the CreatiVision's.
        case .cdi: return Set(SystemFile.cdiBIOS.installed).isDisjoint(with: ["cdi200.rom", "cdi220b.rom"]) ? .cdiBIOS : nil
        case .creatiVision: return SystemFile.creatiVisionBIOS.installed.isEmpty ? .creatiVisionBIOS : nil
        // The extras batch: Numero runs the player's own TI-83 ROM.
        case .ti83: return SystemFile.ti83ROM.installed.isEmpty ? .ti83ROM : nil
        // BlastEm runs the 32X's two SH-2s from the player's own BIOS (libblastem.c refuses to start without them).
        case .sega32x: return Set(SystemFile.sega32xBIOS.installed).isSuperset(of: ["32X_M_BIOS.bin", "32X_S_BIOS.bin"]) ? nil : .sega32xBIOS
        default: return nil
        }
    }
}

/// A running game, full screen: the right player for its console, with the bookkeeping around a session.
struct GamePlayerScreen: View {
    let game: Game
    @Environment(LibraryStore.self) private var library
    @Environment(MenuAudio.self) private var menuAudio

    var body: some View {
        Group {
            if ScreenshotMode.isOn {
                PlayerView(game: game)
            } else if game.system == .nintendoSwitch {
                SwitchPlayerView(game: game)
            } else if game.system == .wiiu {
                WiiUPlayerView(game: game)
            } else if game.system == .iphoneOS {
                TouchHLEPlayerView(game: game)
            } else if game.usesWebPS2Core {
                PS2WebPlayerView(game: game)
            } else {
                PlayerView(game: game)
            }
        }
        .gameExternalDisplay()
        // Cleared when the game closes normally; left behind, it becomes a crash report at the next launch.
        .onAppear { CrashReporter.shared.gameStarted(game, file: library.fileURL(for: game)) }
        .onAppear { PlaySessions.shared.begin(reportCount: CrashReporter.shared.reports.count) }
        .onAppear { menuAudio.setGamePlaying(true) }
        .onDisappear { menuAudio.setGamePlaying(false) }
        // No manual folder listing or automatic manual downloads while a game runs.
        .onAppear { ManualLibrary.shared.gameRunning = true }
        .onDisappear { ManualLibrary.shared.gameRunning = false }
    }
}
