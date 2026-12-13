import SwiftUI

// Settings' screen effect defaults (with a live preview) and Settings › Emulator cores.

/// Settings' default screen effect for one group of consoles, with the preview at the top. A controller's focus
/// previews an effect; A chooses it.
struct ScreenEffectDefaultList: View {
    let title: String
    /// The console the preview's shader settings and sample picture are for.
    let sample: GameSystem
    @AppStorage private var effect: ScreenEffect
    @Environment(ControllerManager.self) private var pad
    @Environment(\.dismiss) private var dismiss
    @State private var focus: ScreenEffect
    @State private var showsGamePicture = false

    init(title: String, key: String, sample: GameSystem) {
        self.title = title
        self.sample = sample
        _effect = AppStorage(wrappedValue: ScreenEffect.none, key)
        let stored = UserDefaults.standard.string(forKey: key).flatMap { ScreenEffect(rawValue: $0) } ?? ScreenEffect.none
        _focus = State(initialValue: stored)
    }

    /// The effects that suit this group of consoles (the sample stands for the group).
    private var options: [ScreenEffect] {
        ScreenEffect.choices(forGroup: ScreenEffect.handhelds.contains(sample) ? ScreenEffect.handhelds : ScreenEffect.tvConsoles)
    }

    /// The effect a controller is on, else the chosen one.
    private var shown: ScreenEffect { pad.isConnected ? focus : effect }

    var body: some View {
        ScrollViewReader { scroll in
            List {
                Section {
                    ScreenEffectPreview(effect: shown, system: sample, gamePicture: nil, showsGamePicture: $showsGamePicture)
                }
                Section {
                    ForEach(options) { option in
                        row(option)
                    }
                } footer: {
                    Text("Each game can choose its own in its settings, where the preview shows the game's own picture. Pocket Green is for the Game Boy family, Soft Panel for handhelds and Arcade Tube for TV consoles.")
                }
            }
            .onChange(of: focus) { _, value in
                if pad.isConnected { withAnimation { scroll.scrollTo(value, anchor: .center) } }
            }
        }
        .navigationTitle(title.localized)
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.v)
        .onAppear { pad.push("screen-effect-default", handle) }
        .onDisappear { pad.pop("screen-effect-default") }
    }

    private func row(_ option: ScreenEffect) -> some View {
        let chosen = option == effect
        let focused = pad.isConnected && option == focus
        return Button {
            effect = option
            focus = option
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title.localized)
                    Text(option.summary.localized).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                if chosen { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(option)
        .listRowBackground(focused ? Theme.brand.opacity(0.16) : nil)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("settings.screenEffect." + option.rawValue)
    }

    private func handle(_ command: PadCommand) {
        let all = options
        let index = all.firstIndex(of: focus) ?? 0
        switch command {
        case .up, .left: focus = all[max(0, index - 1)]
        case .down, .right: focus = all[min(index + 1, all.count - 1)]
        case .confirm:
            effect = focus
            dismiss()
        case .back: dismiss()
        default: break
        }
    }
}

/// One console's row in Settings › Emulator cores: its default core, opening the list.
struct CoreDefaultRow: View {
    let system: GameSystem
    @AppStorage private var stored: String

    init(system: GameSystem) {
        self.system = system
        _stored = AppStorage(wrappedValue: "", CoreChoice.defaultKey(for: system))
    }

    private var current: String {
        if let kind = LibretroCore.Kind(rawValue: stored), CoreChoice.options(for: system).contains(where: { $0.kind == kind }) {
            return CoreChoice.name(of: kind, for: system)
        }
        if CoreChoice.automaticSummary(for: system) != nil { return "Automatic".localized }
        return CoreChoice.options(for: system).first?.name ?? ""
    }

    var body: some View {
        NavigationLink {
            CoreDefaultList(system: system)
        } label: {
            LabeledContent {
                Text(verbatim: current)
            } label: {
                Text(verbatim: system.name)
            }
        }
        .accessibilityIdentifier("settings.cores." + system.rawValue)
    }
}

/// The cores of one console, each with a line on what it does best. Games without a core of their own follow the
/// choice. A controller moves with up and down and chooses with A.
struct CoreDefaultList: View {
    let system: GameSystem
    @AppStorage private var stored: String
    @Environment(ControllerManager.self) private var pad
    @Environment(\.dismiss) private var dismiss
    @State private var focus = ""

    private struct Entry: Identifiable {
        let id: String
        let title: String
        let detail: String
    }

    init(system: GameSystem) {
        self.system = system
        _stored = AppStorage(wrappedValue: "", CoreChoice.defaultKey(for: system))
    }

    private var entries: [Entry] {
        var list: [Entry] = []
        if let automatic = CoreChoice.automaticSummary(for: system) {
            list.append(Entry(id: "", title: "Automatic".localized, detail: automatic.localized))
        }
        for option in CoreChoice.options(for: system) {
            list.append(Entry(id: option.id, title: option.name, detail: option.summary.localized))
        }
        return list
    }

    /// The chosen entry: the stored core, else Automatic, else the first core.
    private var selected: String {
        let ids = entries.map(\.id)
        if ids.contains(stored) { return stored }
        return ids.first ?? ""
    }

    var body: some View {
        List {
            Section {
                ForEach(entries) { entry in
                    row(entry)
                }
            } footer: {
                Text(verbatim: CoreChoice.switchNote(for: system).localized + " " +
                     "Games use this core unless they choose their own in Game settings › Core.".localized)
            }
        }
        .navigationTitle(system.name)
        .navigationBarTitleDisplayMode(.inline)
        .tint(Theme.v)
        .onAppear {
            focus = selected
            pad.push("core-default", handle)
        }
        .onDisappear { pad.pop("core-default") }
    }

    private func row(_ entry: Entry) -> some View {
        let chosen = entry.id == selected
        let focused = pad.isConnected && entry.id == focus
        return Button {
            stored = entry.id
            focus = entry.id
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: entry.title)
                    Text(verbatim: entry.detail).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                if chosen { Image(systemName: "checkmark").accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(focused ? Theme.brand.opacity(0.16) : nil)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func handle(_ command: PadCommand) {
        let ids = entries.map(\.id)
        guard !ids.isEmpty else { return }
        let index = ids.firstIndex(of: focus) ?? 0
        switch command {
        case .up, .left: focus = ids[max(0, index - 1)]
        case .down, .right: focus = ids[min(index + 1, ids.count - 1)]
        case .confirm:
            stored = focus
            dismiss()
        case .back: dismiss()
        default: break
        }
    }
}
