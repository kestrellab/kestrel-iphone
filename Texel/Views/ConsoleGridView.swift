import Observation
import SwiftUI

/// The controller layout: one full-screen grid where focus moves with the d-pad and everything is reachable from buttons.
struct ConsoleGridView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(LauncherStore.self) private var launcher
    @Environment(ControllerManager.self) private var pad
    /// False while the regular layout is in front: the grid stays built so switching back is instant, but it doesn't
    /// take controller input.
    var isActive = true
    @State private var model = GridModel()
    /// Settings › Hide game names in the grid: the bar's name and size line goes.
    @AppStorage(LibraryDisplay.hideNamesKey) private var hideNames = false
    /// The iOS game whose cover is being chosen.
    @State private var artworkApp: StoreApp?
    /// Hold A: the focused game's options, as a menu a controller can drive.
    @State private var options: PadMenu?

    enum Tab: Hashable {
        case all, recent, ios, system(GameSystem)

        var title: String {
            switch self {
            case .all: "All"
            case .recent: "Recent"
            case .ios: "iOS"
            case .system(let system): system.tag
            }
        }
    }

    enum Item: Identifiable, Hashable {
        case game(Game), app(StoreApp), add

        var id: String {
            switch self {
            case .game(let game): "game-\(game.id)"
            case .app(let app): "app-\(app.id)"
            case .add: "add"
            }
        }
    }

    @Observable
    final class GridModel {
        var focus = 0
        var tabIndex = 0
        /// The grid opens on Recent (once anything has been played); set the first time it appears.
        var startedOnHomeTab = false
        var columns = 4
        /// One sideways-scrolling row: up and down have nowhere to go.
        var shelf = false
    }

    private var tabs: [Tab] {
        // Recently played sits right after All, once anything has been played.
        [.all] + (recentGames.isEmpty ? [] : [.recent]) + library.systemsInLibrary.map(Tab.system)
    }

    /// Every game played so far, the most recent first.
    private var recentGames: [Game] {
        library.games.filter { $0.lastPlayedAt != nil }
            .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
    }

    private var tab: Tab { tabs[min(model.tabIndex, tabs.count - 1)] }

    /// Recent when there is one, otherwise All. The grid opens here and B returns here.
    private var homeTabIndex: Int { tabs.firstIndex(of: .recent) ?? 0 }

    private var items: [Item] {
        switch tab {
        case .all:
            return library.games(in: nil).map(Item.game) + [.add]
        case .recent:
            return recentGames.map(Item.game)
        case .ios:
            let pinnedIDs = Set(launcher.pinned.map(\.id))
            return launcher.pinned.map(Item.app)
                + launcher.curated.filter { !pinnedIDs.contains($0.id) }.map(Item.app) + [.add]
        case .system(let system):
            return library.games(in: system).map(Item.game) + [.add]
        }
    }

    /// A system tab shows that console's box scans in their own shape; mixed tabs show portrait art.
    private var tileArt: ArtKind {
        if case .system = tab { return .box }
        return .portrait
    }

    private var tileAspect: CGFloat {
        if case .system(let system) = tab { return tileArt.aspectRatio(for: system) }
        return tileArt.aspectRatio()
    }

    private var focused: Item? {
        items.indices.contains(model.focus) ? items[model.focus] : nil
    }

    var body: some View {
        GeometryReader { geo in
            // A short, wide screen gets the single shelf; taller screens keep the multi-row grid.
            let shelf = geo.size.height < 480 && geo.size.width > geo.size.height
            let columns = shelf ? 1 : max(2, Int((geo.size.width - 40) / 172))
            VStack(spacing: 0) {
                topBar(narrow: geo.size.width < 600)
                tabBar
                if shelf {
                    // Landscape on a phone: one row of covers that scrolls sideways, sized to the space between
                    // the tabs and the info strip, so nothing is cut off or hidden behind the strip.
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) {
                            LazyHStack(spacing: 16) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    tile(item, focused: index == model.focus)
                                        .id(item.id)
                                        .onTapGesture {
                                            if model.focus == index { activate(item) } else { model.focus = index }
                                        }
                                }
                            }
                            .padding(.horizontal, 24)
                            .padding(.top, 14)
                            .padding(.bottom, 10)
                        }
                        .scrollIndicators(.hidden)
                        // The focused cover's glow spills past the row instead of being cut into a rectangle.
                        .scrollClipDisabled()
                        .onChange(of: model.focus) { _, index in
                            guard items.indices.contains(index) else { return }
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(items[index].id, anchor: .center) }
                        }
                    }
                    // The strip drops into the space beside the home indicator, which sits in the middle and
                    // doesn't touch text at either side. That height goes to the covers instead.
                    hintBar(narrow: false, plain: true)
                        .padding(.bottom, -max(geo.safeAreaInsets.bottom - 4, 0))
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVGrid(
                                columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: columns), spacing: 16
                            ) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    tile(item, focused: index == model.focus)
                                        .id(item.id)
                                        .onTapGesture {
                                            if model.focus == index { activate(item) } else { model.focus = index }
                                        }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                        }
                        .scrollIndicators(.hidden)
                        // Tiles fade out under the tabs instead of being cut by a hard edge.
                        .mask {
                            VStack(spacing: 0) {
                                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 26)
                                Color.black
                            }
                            // Reach under the floating info strip so tiles pass beneath its glass.
                            .ignoresSafeArea(edges: .bottom)
                        }
                        // The info strip floats over the grid; the inset keeps the last row clear of it.
                        .safeAreaInset(edge: .bottom, spacing: 0) { hintBar(narrow: geo.size.width < 600) }
                        .onChange(of: model.focus) { _, index in
                            guard items.indices.contains(index) else { return }
                            withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(items[index].id, anchor: .center) }
                        }
                    }
                }
            }
            .onAppear {
                model.columns = columns
                model.shelf = shelf
                if !model.startedOnHomeTab {
                    model.startedOnHomeTab = true
                    model.tabIndex = homeTabIndex
                    model.focus = 0
                }
            }
            .onChange(of: columns) { _, value in model.columns = value }
            .onChange(of: shelf) { _, value in model.shelf = value }
        }
        .onChange(of: isActive, initial: true) { _, active in
            if active {
                pad.push("grid", handle)
                pad.setConfirmHold("grid") { openOptions() }
            } else {
                pad.pop("grid")
                pad.setConfirmHold("grid", nil)
            }
        }
        .onDisappear {
            if isActive {
                pad.pop("grid")
                pad.setConfirmHold("grid", nil)
            }
        }
        .padMenu($options)
        .sheet(item: $artworkApp) { presented in Group { AppArtworkSheet(app: presented) }.texelEnvironment() }
        // iOS games get covers like console games once the grid is in front.
        .task(id: isActive) { if isActive { await launcher.fetchMissingCovers() } }
    }

    // MARK: Bars

    private func topBar(narrow: Bool) -> some View {
        HStack(spacing: narrow ? 8 : 12) {
            TexelMark().frame(width: 30, height: 30)
            if !narrow { Text("kestrel lab").font(Theme.display(22)) }
            Spacer(minLength: 4)
            ControllerSeatsBadge(narrow: narrow)
            Button { app.showPanel = true } label: {
                StatusCluster()
                    .fixedSize()
                    .padding(.horizontal, 12).frame(height: 36)
                    .glassCard(cornerRadius: 18)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the quick menu")
            Button { app.layoutMode = .touch } label: {
                Image(systemName: "rectangle.grid.1x2")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .glassCard(cornerRadius: 18)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Switch to touch layout")
            Button { app.showSettings = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .glassCard(cornerRadius: 18)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var tabBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(tabs.enumerated()), id: \.offset) { index, item in
                        Button {
                            model.tabIndex = index
                            model.focus = 0
                        } label: {
                            Text(item.title.localized)
                                .font(Theme.mono(13, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .frame(height: 36)
                                .background {
                                    if index == model.tabIndex {
                                        Capsule().fill(Theme.brand)
                                    } else {
                                        Capsule().fill(.white.opacity(0.1))
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .fadesBeforeSideCamera()
            .padding(.top, 14)
            .onChange(of: model.tabIndex) { _, index in
                withAnimation { proxy.scrollTo(index, anchor: .center) }
            }
        }
    }

    private func hintBar(narrow: Bool, plain: Bool = false) -> some View {
        // As in Texel's controller grid: the focused game's name, big, over "System · size"; the button hints on the
        // right, each with the connected controller's own glyph.
        let title = VStack(alignment: .leading, spacing: 2) {
            Text(focusTitle).font(Theme.display(narrow ? 18 : 22)).lineLimit(1)
            Text(focusSubtitle.localized).font(Theme.mono(narrow ? 12 : 13)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
        }
        // All five hints where they fit; on a narrow screen, the ones for this screen's own buttons.
        let hints = ViewThatFits(in: .horizontal) {
            hintRow(spacing: narrow ? 10 : 16, all: true)
            hintRow(spacing: 8, all: false)
        }
        return Group {
            if hideNames && !pad.isConnected {
                EmptyView()
            } else if narrow {
                VStack(alignment: .leading, spacing: 10) {
                    if !hideNames { title }
                    if pad.isConnected { hints }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
            } else {
                HStack(spacing: 16) {
                    if !hideNames { title }
                    Spacer(minLength: 8)
                    if pad.isConnected { hints }
                }
                .frame(height: plain ? 48 : 58)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, plain ? 8 : 18)
        .background {
            // Floating over a grid it needs a glass plate to stay readable. Under the shelf nothing is behind it,
            // so it is plain text on the background.
            if !plain {
                Color.clear.glassCard(cornerRadius: 24)
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, plain ? 0 : 8)
        .padding(.bottom, 6)
    }

    private func hintRow(spacing: CGFloat, all: Bool) -> some View {
        HStack(spacing: spacing) {
            hint([pad.confirmSymbol], "Open")
            if focusedGame != nil { hint([pad.confirmSymbol], "Options", prefix: "Hold") }
            hint([pad.favoriteSymbol], "Favorite")
            if all {
                hint(shoulderGlyphs, "Tabs")
                hint([pad.menuSymbol], "Menu")
            }
        }
        .fixedSize()
    }

    private var focusedGame: Game? {
        if case .game(let game) = focused { return game }
        return nil
    }

    /// The shoulder buttons' glyphs, or plain L1 and R1 symbols when the controller doesn't name its own.
    private var shoulderGlyphs: [String] {
        guard let shoulders = pad.shoulderSymbols else {
            return ["l1.button.roundedbottom.horizontal", "r1.button.roundedbottom.horizontal"]
        }
        return [shoulders.left, shoulders.right]
    }

    /// A button hint: the controller's glyphs (and "Hold" before them for a long press) in a chip, then what it does.
    private func hint(_ symbols: [String], _ label: String, prefix: String? = nil) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) {
                if let prefix {
                    Text(prefix.localized).font(Theme.mono(11, weight: .bold))
                }
                ForEach(symbols, id: \.self) { symbol in
                    Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                }
            }
            .padding(.horizontal, prefix == nil && symbols.count == 1 ? 4 : 8)
            .frame(minWidth: 28, minHeight: 28)
            .background(.white.opacity(0.16), in: Capsule())
            Text(label.localized).font(.subheadline.weight(.semibold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: (prefix.map { $0.localized + " " } ?? "") + label.localized))
    }

    private var focusTitle: String {
        switch focused {
        case .game(let game): game.displayTitle
        case .app(let app): app.name
        case .add, nil: (tab == .ios ? "Add an iOS game" : "Add games, BIOS & manuals").localized
        }
    }

    private var focusSubtitle: String {
        switch focused {
        case .game(let game): "\(game.system.name) · \(game.sizeText)"
        case .app(let app): "\(app.genre) · \(app.developer)"
        case .add, nil: tab == .ios ? "Search the App Store" : "Games, archives, BIOS files and PDF manuals"
        }
    }

    // MARK: Tiles

    @ViewBuilder
    private func tile(_ item: Item, focused: Bool) -> some View {
        // A gentle corner: a tighter curve was slicing into the artwork at the edges of a cover.
        let radius: CGFloat = 12
        Group {
            switch item {
            case .game(let game):
                GameArtwork(game: game, art: tileArt, isMixedGrid: tab == .all || tab == .recent)
                    .task(id: tileArt) {
                        if tab == .all || tab == .recent { library.prepareGridArt(for: game, preferring: tileArt) }
                        else { library.prepareBoxTileArt(for: game, aspect: tileAspect) }
                    }
            case .app(let app):
                if let cover = launcher.cover(for: app) {
                    AppCoverTile(app: app, cover: cover, revision: launcher.coverRevisions[app.id] ?? 0)
                } else {
                    appIconTile(app)
                }
            case .add:
                ZStack {
                    Color.white.opacity(0.07)
                    VStack(spacing: 10) {
                        Image(systemName: "plus").font(.system(size: 34, weight: .semibold))
                        Text(tab == .ios ? "Add game" : "Add games").font(Theme.display(15, weight: .semibold))
                        if tab != .ios {
                            Text("BIOS · manuals").font(Theme.mono(11)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .aspectRatio(tileAspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .focusRing(focused, cornerRadius: radius)
        .zIndex(focused ? 1 : 0)
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            switch item {
            case .game(let game): ChangeArtworkButton(game: game, slot: tileArt)
            case .app(let storeApp):
                Button("Change artwork", systemImage: "photo.on.rectangle") { artworkApp = storeApp }
                if launcher.coverRevisions[storeApp.id] != nil {
                    Button("Use App Store icon", systemImage: "arrow.uturn.backward") { launcher.removeCover(for: storeApp) }
                }
            case .add: EmptyView()
            }
        }
    }

    /// An iOS game without a chosen cover: its App Store icon and name.
    private func appIconTile(_ app: StoreApp) -> some View {
        ZStack {
            LinearGradient(
                colors: [.white.opacity(0.16), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 10) {
                AppIconView(app: app, size: 84)
                Text(app.name)
                    .font(Theme.display(14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2).multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
            }
        }
    }

    // MARK: Input

    private func activate(_ item: Item) {
        switch item {
        case .game(let game): app.selectedGame = game
        case .app(let storeApp): StoreOpener.open(storeApp)
        case .add:
            if tab == .ios { app.showAddApp = true } else { app.showAddGames = true }
        }
    }

    private func handle(_ command: PadCommand) {
        let last = max(items.count - 1, 0)
        switch command {
        case .left: model.focus = max(model.focus - 1, 0)
        case .right: model.focus = min(model.focus + 1, last)
        case .up: if !model.shelf, model.focus - model.columns >= 0 { model.focus -= model.columns }
        case .down: if !model.shelf { model.focus = min(model.focus + model.columns, last) }
        case .confirm: if let focused { activate(focused) }
        case .favorite: if case .game(let game) = focused { library.toggleFavorite(game) }
        case .previousTab: switchTab(by: -1)
        case .nextTab: switchTab(by: 1)
        case .back: if model.tabIndex != homeTabIndex { model.tabIndex = homeTabIndex; model.focus = 0 }
        case .menu, .secondary: break
        }
    }

    /// Hold A: options for the focused game; on anything else, the same as pressing A.
    private func openOptions() {
        guard let item = focused else { return }
        guard case .game(let game) = item else {
            activate(item)
            return
        }
        options = GridGameOptions.menu(for: game, library: library, open: { app.selectedGame = game }, show: { options = $0 })
    }

    private func switchTab(by step: Int) {
        let count = tabs.count
        model.tabIndex = (model.tabIndex + step + count) % count
        model.focus = 0
    }
}

/// An iOS game's chosen cover, drawn the way a console game's cover is in the mixed grid:
/// the whole picture, with its own colors filling any margin.
private struct AppCoverTile: View {
    let app: StoreApp
    let cover: UIImage
    let revision: Int

    var body: some View {
        GeometryReader { geo in
            let aspect = geo.size.width / max(1, geo.size.height)
            ZStack {
                Theme.substrate
                if CoverFiles.coverage(of: cover, in: aspect) < 0.98 {
                    Image(uiImage: AppArtFiles.colorField(for: cover, appID: app.id, revision: revision))
                        .resizable().interpolation(.high)
                        .overlay(.black.opacity(0.24))
                }
                Image(uiImage: cover).resizable().interpolation(.high).scaledToFit()
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(app.name), iOS"))
    }
}
