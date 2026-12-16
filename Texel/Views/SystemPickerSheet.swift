import SwiftUI

// MARK: - What the picker knows about each system

/// The maker, first release year and other names of a system, for the system picker's grey line and its search
/// ("genesis" finds the Mega Drive, "famicom" the NES, "sega" every Sega system). Only the picker uses these.
struct SystemPickerFacts {
    let maker: String?
    let year: Int?
    let aliases: [String]

    init(_ maker: String?, _ year: Int?, _ aliases: [String] = []) {
        self.maker = maker
        self.year = year
        self.aliases = aliases
    }
}

extension GameSystem {
    var pickerFacts: SystemPickerFacts {
        switch self {
        case .atari2600: return SystemPickerFacts("Atari", 1977, ["vcs", "atari vcs", "2600"])
        case .nes: return SystemPickerFacts("Nintendo", 1983, ["famicom", "fc", "nintendo entertainment system", "famicom disk system", "fds"])
        case .sg1000: return SystemPickerFacts("Sega", 1983, ["sg1000", "sc-3000", "sc3000"])
        case .masterSystem: return SystemPickerFacts("Sega", 1985, ["sms", "mark iii", "sega mark iii", "sega master system"])
        case .snes: return SystemPickerFacts("Nintendo", 1990, ["super famicom", "sfc", "super nintendo", "satellaview"])
        case .pcEngine: return SystemPickerFacts("NEC", 1987, ["turbografx", "turbografx-16", "tg16", "tg-16", "pce", "pc engine cd", "turbografx-cd", "cd-rom2"])
        case .genesis: return SystemPickerFacts("Sega", 1988, ["mega drive", "megadrive", "md", "sega genesis"])
        case .segaCD: return SystemPickerFacts("Sega", 1991, ["mega cd", "mega-cd", "megacd", "scd"])
        case .sega32x: return SystemPickerFacts("Sega", 1994, ["32x", "sega 32x", "mega drive 32x", "genesis 32x", "super 32x", "mars"])
        case .gb: return SystemPickerFacts("Nintendo", 1989, ["gameboy", "dmg", "super game boy", "sgb"])
        case .lynx: return SystemPickerFacts("Atari", 1989, ["atari lynx"])
        case .jaguar: return SystemPickerFacts("Atari", 1993, ["atari jaguar", "jag"])
        case .gameGear: return SystemPickerFacts("Sega", 1990, ["gg", "sega game gear"])
        case .virtualBoy: return SystemPickerFacts("Nintendo", 1995, ["vb", "vboy"])
        case .gbc: return SystemPickerFacts("Nintendo", 1998, ["gameboy color", "game boy colour", "cgb"])
        case .ngp: return SystemPickerFacts("SNK", 1998, ["ngpc", "neo geo pocket color", "neogeo pocket"])
        case .wonderSwan: return SystemPickerFacts("Bandai", 1999, ["ws", "wsc", "wonderswan color", "swancrystal"])
        case .n64: return SystemPickerFacts("Nintendo", 1996, ["n64", "ultra 64"])
        case .saturn: return SystemPickerFacts("Sega", 1994, ["saturn", "ss"])
        case .ps1: return SystemPickerFacts("Sony", 1994, ["ps1", "psx", "psone", "playstation 1"])
        case .gba: return SystemPickerFacts("Nintendo", 2001, ["gameboy advance", "advance"])
        case .ps2: return SystemPickerFacts("Sony", 2000, ["ps2", "playstation2"])
        case .gamecube: return SystemPickerFacts("Nintendo", 2001, ["gc", "gcn", "ngc", "game cube"])
        case .nds: return SystemPickerFacts("Nintendo", 2004, ["ds", "nds", "dsi"])
        case .psp: return SystemPickerFacts("Sony", 2004, ["playstation portable"])
        case .wii: return SystemPickerFacts("Nintendo", 2006)
        case .n3ds: return SystemPickerFacts("Nintendo", 2011, ["3ds", "2ds", "new 3ds"])
        case .vita: return SystemPickerFacts("Sony", 2011, ["vita", "ps vita", "psvita", "psv"])
        case .wiiu: return SystemPickerFacts("Nintendo", 2012, ["wiiu"])
        case .dreamcast: return SystemPickerFacts("Sega", 1998, ["dc"])
        case .nintendoSwitch: return SystemPickerFacts("Nintendo", 2017, ["switch", "nx", "ns"])
        case .arcade: return SystemPickerFacts(nil, nil, ["mame", "coin-op", "cps", "cps1", "cps2", "cps3"])
        case .neoGeo: return SystemPickerFacts("SNK", 1990, ["neogeo", "aes", "mvs"])
        case .neoGeoCD: return SystemPickerFacts("SNK", 1994, ["neogeo cd", "ngcd", "cdz"])
        case .intellivision: return SystemPickerFacts("Mattel", 1979, ["intv"])
        case .colecoVision: return SystemPickerFacts("Coleco", 1982, ["coleco", "adam"])
        case .atari5200: return SystemPickerFacts("Atari", 1982, ["5200"])
        case .atari7800: return SystemPickerFacts("Atari", 1986, ["7800"])
        case .pcfx: return SystemPickerFacts("NEC", 1994, ["pcfx"])
        case .pokemonMini: return SystemPickerFacts("Nintendo", 2001, ["pokemini", "pokemon"])
        case .msx: return SystemPickerFacts("ASCII", 1983, ["msx2", "msx2+", "microsoft"])
        case .c64: return SystemPickerFacts("Commodore", 1982, ["c64", "c=64", "cbm"])
        case .amiga: return SystemPickerFacts("Commodore", 1985, ["amiga 500", "a500", "a1200"])
        case .dos: return SystemPickerFacts("Microsoft", 1981, ["ms-dos", "msdos", "pc", "ibm pc", "dosbox"])
        case .pet: return SystemPickerFacts("Commodore", 1977, ["pet", "cbm"])
        case .appleII: return SystemPickerFacts("Apple", 1977, ["apple 2", "apple ][", "apple iie"])
        case .atari8bit: return SystemPickerFacts("Atari", 1979, ["atari 800", "atari 400", "800xl", "130xe", "xl", "xe"])
        case .vic20: return SystemPickerFacts("Commodore", 1980, ["vic 20", "vc-20", "vic"])
        case .zx81: return SystemPickerFacts("Sinclair", 1981, ["timex sinclair 1000"])
        case .zxSpectrum: return SystemPickerFacts("Sinclair", 1982, ["spectrum", "speccy"])
        case .x1: return SystemPickerFacts("Sharp", 1982, ["x1"])
        case .pc98: return SystemPickerFacts("NEC", 1982, ["pc-9801", "pc9801", "pc98"])
        case .amstradCPC: return SystemPickerFacts("Amstrad", 1984, ["cpc", "cpc464", "schneider"])
        case .plus4: return SystemPickerFacts("Commodore", 1984, ["plus 4", "c16", "commodore 16"])
        case .mac: return SystemPickerFacts("Apple", 1984, ["mac", "classic mac", "mini vmac"])
        case .c128: return SystemPickerFacts("Commodore", 1985, ["c128"])
        case .atariST: return SystemPickerFacts("Atari", 1985, ["st", "ste"])
        case .channelF: return SystemPickerFacts("Fairchild", 1976, ["fairchild channel f"])
        case .odyssey2: return SystemPickerFacts("Magnavox", 1978, ["videopac", "philips videopac", "philips", "odyssey 2", "o2"])
        case .gameAndWatch: return SystemPickerFacts("Nintendo", 1980, ["game and watch", "g&w", "lcd"])
        case .vectrex: return SystemPickerFacts("GCE", 1982, ["milton bradley"])
        case .superCassetteVision: return SystemPickerFacts("Epoch", 1984, ["scv"])
        case .superGrafx: return SystemPickerFacts("NEC", 1989, ["sgx", "super grafx", "pc engine supergrafx"])
        case .supervision: return SystemPickerFacts("Watara", 1992, ["quickshot"])
        case .megaDuck: return SystemPickerFacts("Welback", 1993, ["cougar boy", "duck"])
        case .cd32: return SystemPickerFacts("Commodore", 1993, ["cd32"])
        case .naomi: return SystemPickerFacts("Sega", 1998)
        case .atomiswave: return SystemPickerFacts("Sammy", 2003, ["aw"])
        case .pico8: return SystemPickerFacts("Lexaloffle", 2015, ["pico", "pico 8", "p8"])
        case .tic80: return SystemPickerFacts("Nesbox", 2017, ["tic"])
        case .wasm4: return SystemPickerFacts(nil, 2021, ["wasm"])
        case .lowResNX: return SystemPickerFacts(nil, 2017, ["lowres"])
        case .arduboy: return SystemPickerFacts(nil, 2015)
        case .uzebox: return SystemPickerFacts(nil, 2008)
        case .vircon32: return SystemPickerFacts(nil, nil)
        case .lutro: return SystemPickerFacts(nil, nil, ["love", "löve"])
        case .chip8: return SystemPickerFacts(nil, 1977, ["chip 8", "schip", "super-chip", "xo-chip"])
        case .cdi: return SystemPickerFacts("Philips", 1991, ["cd i", "cdi"])
        case .creatiVision: return SystemPickerFacts("VTech", 1981, ["dick smith wizard"])
        case .myVision: return SystemPickerFacts("Nichibutsu", 1983)
        case .vmu: return SystemPickerFacts("Sega", 1998, ["visual memory", "vms", "dreamcast vmu"])
        case .hyperScan: return SystemPickerFacts("Mattel", 2006)
        case .playdia: return SystemPickerFacts("Bandai", 1994)
        case .microW8: return SystemPickerFacts(nil, nil, ["micro w8"])
        case .gameTank: return SystemPickerFacts(nil, nil)
        case .uxn: return SystemPickerFacts(nil, nil, ["varvara"])
        case .scummvm: return SystemPickerFacts(nil, nil, ["scumm", "lucasarts", "point and click", "adventure"])
        case .doom: return SystemPickerFacts("id Software", 1993, ["prboom", "doom 2", "doom ii", "wad"])
        case .quake: return SystemPickerFacts("id Software", 1996, ["tyrquake"])
        case .wolf3d: return SystemPickerFacts("id Software", 1992, ["wolfenstein", "ecwolf"])
        case .caveStory: return SystemPickerFacts("Studio Pixel", 2004, ["doukutsu", "nxengine"])
        case .rpgMaker: return SystemPickerFacts("ASCII", 2000, ["rpg maker 2000", "rpg maker 2003", "easyrpg"])
        case .fmTowns: return SystemPickerFacts("Fujitsu", 1989, ["towns", "marty"])
        case .bbcMicro: return SystemPickerFacts("Acorn", 1981, ["bbc", "beeb"])
        case .commanderX16: return SystemPickerFacts(nil, nil, ["x16"])
        case .pcXT: return SystemPickerFacts("IBM", 1983, ["xt", "ibm pc"])
        case .p2000t: return SystemPickerFacts("Philips", 1980, ["p2000"])
        case .bk: return SystemPickerFacts("Elektronika", 1985, ["bk-0010", "bk0010", "bk-0011"])
        case .enterprise: return SystemPickerFacts("Enterprise Computers", 1985, ["ep128", "enterprise 128"])
        case .cassetteVision: return SystemPickerFacts("Epoch", 1981)
        case .ti83: return SystemPickerFacts("Texas Instruments", 1996, ["ti83", "ti-83 plus", "calculator"])
        case .dice: return SystemPickerFacts(nil, nil, ["discrete", "ttl", "pong"])
        case .doom3: return SystemPickerFacts("id Software", 2004)
        case .quake2: return SystemPickerFacts("id Software", 1997, ["quake 2"])
        case .freeGames: return SystemPickerFacts(nil, nil, ["mr boom", "2048", "craft", "jump n bump"])
        case .gameMusic: return SystemPickerFacts(nil, nil, ["music", "chiptune", "vgm", "nsf", "spc"])
        case .iphoneOS: return SystemPickerFacts("Apple", 2008, ["iphone", "ipod touch", "ipa", "ios"])
        }
    }

    /// The grey line under a system's name in the picker: maker and year ("Sega · 1988"), or what kind of system it is
    /// when it has no maker.
    var pickerSubtitle: String {
        let facts = pickerFacts
        var parts: [String] = []
        if let maker = facts.maker {
            parts.append(maker)
        } else if isEngine {
            parts.append("Game engine".localized)
        } else if isFantasy {
            parts.append("Fantasy console".localized)
        } else if isComputer {
            parts.append("Home computer".localized)
        }
        if let year = facts.year { parts.append(String(year)) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Search and order

/// One letter of the A–Z list.
struct SystemPickerSection: Identifiable {
    let letter: String
    let systems: [GameSystem]
    var id: String { letter }
}

enum SystemSearch {
    /// Lower case, without accents.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }

    /// Letters and digits only, so "game boy", "gameboy" and "Game-Boy" compare equal.
    static func compact(_ text: String) -> String {
        String(fold(text).filter { $0.isLetter || $0.isNumber })
    }

    /// Every system the picker offers (the same set the old menu listed), by name.
    static let alphabetical: [GameSystem] = GameSystem.tabOrder.sorted { a, b in
        a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    /// The A–Z list by first letter; names that don't start with a letter go last under "#", as in Contacts.
    static let sections: [SystemPickerSection] = {
        var letters: [String] = []
        var groups: [String: [GameSystem]] = [:]
        for system in SystemSearch.alphabetical {
            let key = SystemSearch.letter(for: system)
            if groups[key] == nil { letters.append(key) }
            groups[key, default: []].append(system)
        }
        if let index = letters.firstIndex(of: "#") {
            letters.remove(at: index)
            letters.append("#")
        }
        return letters.map { SystemPickerSection(letter: $0, systems: groups[$0] ?? []) }
    }()

    static func letter(for system: GameSystem) -> String {
        guard let first = fold(system.name).first, first.isASCII, first.isLetter else { return "#" }
        return String(first).uppercased()
    }

    /// How well a system matches what was typed; 0 is no match. The name counts most, then the short tag and other
    /// names, then the maker.
    static func score(_ system: GameSystem, query: String) -> Int {
        let q = fold(query).trimmingCharacters(in: .whitespacesAndNewlines)
        let qc = compact(query)
        guard !qc.isEmpty else { return 0 }
        let facts = system.pickerFacts
        var best = 0
        best = max(best, match(system.name, q, qc, exact: 100, prefix: 80, word: 60, inside: 40))
        best = max(best, match(system.tag, q, qc, exact: 90, prefix: 65, word: 0, inside: 0))
        best = max(best, match(system.rawValue, q, qc, exact: 85, prefix: 60, word: 0, inside: 0))
        for alias in facts.aliases {
            best = max(best, match(alias, q, qc, exact: 85, prefix: 65, word: 55, inside: 30))
        }
        if let maker = facts.maker {
            best = max(best, match(maker, q, qc, exact: 50, prefix: 45, word: 40, inside: 0))
        }
        return best
    }

    private static func match(_ text: String, _ q: String, _ qc: String, exact: Int, prefix: Int, word: Int, inside: Int) -> Int {
        let t = fold(text)
        let tc = compact(text)
        if t == q || tc == qc { return exact }
        if t.hasPrefix(q) || tc.hasPrefix(qc) { return prefix }
        if word > 0 {
            let words = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            if words.contains(where: { $0.hasPrefix(qc) }) { return word }
        }
        if inside > 0, qc.count >= 2, tc.contains(qc) { return inside }
        return 0
    }

    /// Matching systems, best match first, then by name.
    static func results(for query: String) -> [GameSystem] {
        var scored: [(system: GameSystem, score: Int)] = []
        for system in alphabetical {
            let value = score(system, query: query)
            if value > 0 { scored.append((system, value)) }
        }
        // Equal scores keep `alphabetical`'s A–Z order.
        let sorted = scored.enumerated().sorted { a, b in
            if a.element.score != b.element.score { return a.element.score > b.element.score }
            return a.offset < b.offset
        }
        return sorted.map { $0.element.system }
    }
}

// MARK: - The sheet

/// Choosing a game's system: a search field (name, other names, maker), the suggested systems for the file, then every
/// system A–Z with an index down the side. Used wherever a system is picked: the Add games list, a game's page and the
/// library's long-press menu. Works with touch, a hardware keyboard and a game controller (d-pad moves, A picks, B closes,
/// left/right or the shoulders jump a letter).
struct SystemPickerSheet: View {
    let current: GameSystem
    let suggested: [GameSystem]
    let onPick: (GameSystem) -> Void

    @Environment(ControllerManager.self) private var pad
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    /// The row the controller is on, an index into `rows`.
    @State private var highlight = 0
    /// The controller highlight is shown once a controller button is pressed, and hidden again while typing.
    @State private var usingPad = false
    @State private var lastIndexLetter: String?

    init(current: GameSystem, suggested: [GameSystem], onPick: @escaping (GameSystem) -> Void) {
        self.current = current
        var seen = Set<GameSystem>()
        var list: [GameSystem] = []
        for system in suggested where !seen.contains(system) {
            seen.insert(system)
            list.append(system)
        }
        self.suggested = list
        self.onPick = onPick
    }

    /// The suggestions for a file: the system the importer detected, the others it considered, then every other system
    /// whose engine opens this kind of file.
    static func suggestions(detected: GameSystem, choices: [GameSystem] = [], fileExtension: String) -> [GameSystem] {
        var list: [GameSystem] = [detected]
        list.append(contentsOf: choices)
        if !fileExtension.isEmpty {
            list.append(contentsOf: RomIdentifier.systems(opening: fileExtension))
        }
        return list
    }

    /// The suggestions for a game already in the library.
    static func suggestions(for game: Game) -> [GameSystem] {
        let ext = URL(fileURLWithPath: game.fileName).pathExtension
        return suggestions(detected: game.system, fileExtension: ext)
    }

    private struct Row {
        let id: String
        let system: GameSystem
    }

    private var isSearching: Bool { !SystemSearch.compact(query).isEmpty }

    /// Every row in screen order, for the controller.
    private var rows: [Row] {
        if isSearching {
            return SystemSearch.results(for: query).map { Row(id: "r-" + $0.rawValue, system: $0) }
        }
        var list = suggested.map { Row(id: "s-" + $0.rawValue, system: $0) }
        for section in SystemSearch.sections {
            for system in section.systems {
                list.append(Row(id: "a-" + system.rawValue, system: system))
            }
        }
        return list
    }

    /// Where each part of the list starts in `rows` (the suggestions, then each letter), for left/right.
    private var sectionStarts: [Int] {
        if isSearching { return [] }
        var starts: [Int] = []
        var index = 0
        if !suggested.isEmpty {
            starts.append(0)
            index = suggested.count
        }
        for section in SystemSearch.sections {
            starts.append(index)
            index += section.systems.count
        }
        return starts
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchField
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 8)
                ScrollViewReader { proxy in
                    HStack(spacing: 0) {
                        ScrollView {
                            listContent
                                .padding(.bottom, 24)
                        }
                        .scrollDismissesKeyboard(.immediately)
                        if !isSearching {
                            indexStrip(proxy)
                        }
                    }
                    .onChange(of: highlight) { _, _ in scrollToHighlight(proxy) }
                    .onChange(of: usingPad) { _, _ in scrollToHighlight(proxy) }
                }
            }
            .navigationTitle("Choose a system")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(Theme.v)
        .onAppear {
            highlight = rows.firstIndex { $0.system == current } ?? 0
            pad.push("system-picker") { command in handle(command) }
        }
        .task {
            // Straight to typing; with a controller the d-pad drives the list instead, so the keyboard stays down.
            guard !pad.isConnected else { return }
            try? await Task.sleep(for: .milliseconds(250))
            searchFocused = true
        }
        .onDisappear {
            pad.pop("system-picker")
            pad.editingNativeInput = false
        }
        .onChange(of: searchFocused) { _, focused in
            // A hardware keyboard's space and arrows go to the field, not to the app's shortcuts, while typing.
            pad.editingNativeInput = focused
            if focused { usingPad = false }
        }
        .onChange(of: query) { _, _ in
            highlight = 0
        }
    }

    // MARK: Parts

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search systems", text: $query)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { pickFromKeyboard() }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder private var listContent: some View {
        let all = rows
        let highlightedID: String? = usingPad && all.indices.contains(highlight) ? all[highlight].id : nil
        LazyVStack(alignment: .leading, spacing: 0) {
            if isSearching {
                if all.isEmpty {
                    Text("No systems match “\(query)”")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else {
                    ForEach(all, id: \.id) { row in
                        systemRow(row.system, id: row.id, highlighted: row.id == highlightedID)
                    }
                }
            } else {
                if !suggested.isEmpty {
                    sectionHeader(Text("Suggested"), id: "sec-suggested")
                    ForEach(suggested) { system in
                        let id = "s-" + system.rawValue
                        systemRow(system, id: id, highlighted: id == highlightedID)
                    }
                }
                ForEach(SystemSearch.sections) { section in
                    sectionHeader(Text(verbatim: section.letter), id: "sec-" + section.letter)
                    ForEach(section.systems) { system in
                        let id = "a-" + system.rawValue
                        systemRow(system, id: id, highlighted: id == highlightedID)
                    }
                }
            }
        }
    }

    private func sectionHeader(_ title: Text, id: String) -> some View {
        title
            .font(.footnote.weight(.bold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .id(id)
    }

    private func systemRow(_ system: GameSystem, id: String, highlighted: Bool) -> some View {
        let subtitle = system.pickerSubtitle
        let selected = system == current
        return Button {
            pick(system)
        } label: {
            HStack(spacing: 12) {
                SystemPickerBadge(system: system)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: system.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                    if !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.v)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(highlighted ? Theme.v.opacity(0.2) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .id(id)
        .accessibilityLabel(subtitle.isEmpty ? system.name : system.name + ", " + subtitle)
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }

    /// The letters down the side, as in Contacts: tap or slide to jump.
    private func indexStrip(_ proxy: ScrollViewProxy) -> some View {
        let letters = SystemSearch.sections.map(\.letter)
        let count = CGFloat(max(letters.count, 1))
        return GeometryReader { geo in
            let step = min(16, geo.size.height / count)
            let top = (geo.size.height - step * count) / 2
            VStack(spacing: 0) {
                ForEach(letters, id: \.self) { letter in
                    Text(verbatim: letter)
                        .font(.system(size: min(11, step * 0.8), weight: .semibold))
                        .foregroundStyle(Theme.v)
                        .frame(width: 24, height: step)
                }
            }
            .frame(width: 24, height: geo.size.height)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let raw = Int(((value.location.y - top) / step).rounded(.down))
                        let index = min(max(raw, 0), letters.count - 1)
                        jump(to: letters[index], proxy)
                    }
                    .onEnded { _ in lastIndexLetter = nil }
            )
        }
        .frame(width: 24)
        .padding(.trailing, 2)
        .accessibilityHidden(true)
    }

    // MARK: Actions

    private func pick(_ system: GameSystem) {
        onPick(system)
        dismiss()
    }

    /// Return in the search field picks the controller's row, or the best match.
    private func pickFromKeyboard() {
        guard isSearching else { return }
        let all = rows
        guard !all.isEmpty else { return }
        pick(all[all.indices.contains(highlight) ? highlight : 0].system)
    }

    private func jump(to letter: String, _ proxy: ScrollViewProxy) {
        guard letter != lastIndexLetter else { return }
        lastIndexLetter = letter
        searchFocused = false
        proxy.scrollTo("sec-" + letter, anchor: .top)
        if let start = startOfSection(letter) { highlight = start }
    }

    private func startOfSection(_ letter: String) -> Int? {
        guard let position = SystemSearch.sections.firstIndex(where: { $0.letter == letter }) else { return nil }
        let starts = sectionStarts
        let offset = suggested.isEmpty ? 0 : 1
        return starts.indices.contains(position + offset) ? starts[position + offset] : nil
    }

    private func scrollToHighlight(_ proxy: ScrollViewProxy) {
        guard usingPad else { return }
        let all = rows
        guard all.indices.contains(highlight) else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            proxy.scrollTo(all[highlight].id, anchor: .center)
        }
    }

    private func handle(_ command: PadCommand) {
        let count = rows.count
        if command == .back {
            dismiss()
            return
        }
        guard count > 0 else { return }
        // The first press shows where the controller is before anything moves or is picked.
        if !usingPad {
            switch command {
            case .up, .down, .left, .right, .confirm, .previousTab, .nextTab:
                searchFocused = false
                highlight = min(max(highlight, 0), count - 1)
                usingPad = true
            default:
                break
            }
            return
        }
        switch command {
        case .up:
            highlight = max(highlight - 1, 0)
        case .down:
            highlight = min(highlight + 1, count - 1)
        case .left, .previousTab:
            highlight = previousStart()
        case .right, .nextTab:
            highlight = nextStart(count: count)
        case .confirm:
            if highlight < count { pick(rows[highlight].system) }
        default:
            break
        }
    }

    /// The start of this letter, or of the one before when already there; five rows up in search results.
    private func previousStart() -> Int {
        let starts = sectionStarts
        if starts.isEmpty { return max(highlight - 5, 0) }
        return starts.last(where: { $0 < highlight }) ?? 0
    }

    /// The start of the next letter; five rows down in search results.
    private func nextStart(count: Int) -> Int {
        let starts = sectionStarts
        if starts.isEmpty { return min(highlight + 5, count - 1) }
        return starts.first(where: { $0 > highlight }) ?? highlight
    }
}

/// The system's colours with its short tag, as on the system capsule and the library's tiles.
struct SystemPickerBadge: View {
    let system: GameSystem

    var body: some View {
        Text(verbatim: system.tag)
            .font(Theme.mono(9, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 3)
            .frame(width: 50, height: 30)
            .background(system.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}
