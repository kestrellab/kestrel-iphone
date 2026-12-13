import SwiftUI

/// Pause menu › Controller buttons: what the controller's buttons press in the running game, changed without leaving
/// it. The player picks the profile this game uses and remaps a console button by pressing the controller button that
/// should press it. Works with the controller alone (d-pad, A, B) and by touch. The player applies the result when the
/// sheet closes.
struct ControllerButtonsSheet: View {
    let game: Game

    @Environment(MappingStore.self) private var mappings
    @Environment(ControllerManager.self) private var pad
    @Environment(\.dismiss) private var dismiss
    @State private var focus = Row.profile("")
    /// The console button waiting for a controller button press.
    @State private var capturing: RetroPad?
    @State private var captureTimeout: Task<Void, Never>?
    /// When the last press was taken: the same press can also reach this screen as Confirm, which must not start
    /// another wait straight away.
    @State private var capturedAt = Date.distantPast

    enum Row: Hashable {
        /// "" is the console's default, "new" makes a profile, anything else is a profile's id.
        case profile(String)
        case button(RetroPad)
        case reset

        var id: String {
            switch self {
            case .profile(let id): "profile.\(id)"
            case .button(let button): "button.\(button.rawValue)"
            case .reset: "reset"
            }
        }
    }

    private var system: GameSystem { game.system }
    private var active: MappingProfile? { mappings.active(for: game) }
    /// "" when the game follows its console, otherwise its own profile's id.
    private var chosenProfileID: String { mappings.choice(for: game)?.id.uuidString ?? "" }
    private var profileIDs: [String] { [""] + mappings.profiles(for: system).map(\.id.uuidString) + ["new"] }

    private var rows: [Row] {
        profileIDs.map { Row.profile($0) } + system.padButtons.map { Row.button($0.button) }
            + (active.map { $0.isStandard ? [] : [Row.reset] } ?? [])
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                List {
                    Section {
                        ForEach(profileIDs, id: \.self) { id in profileRow(id) }
                    } header: {
                        Text("Profile for this game")
                    } footer: {
                        Text("Profiles are shared by every game on this console. Settings › Controller mapping lists them all.")
                    }
                    Section {
                        ForEach(system.padButtons, id: \.button) { entry in buttonRow(entry.button, entry.name) }
                    } header: {
                        Text(verbatim: String(format: "%@ button · pressed by".localized, system.name))
                    } footer: {
                        Text("Choose a button, then press the controller button that should press it. The d-pad and sticks keep their jobs.")
                    }
                    if let active, !active.isStandard {
                        Section {
                            Button("Reset to the standard layout", role: .destructive) { reset(active) }
                                .listRowBackground(rowBackground(.reset))
                                .id(Row.reset.id)
                        }
                    }
                }
                .labelStyle(.tealIcon)
                .onChange(of: focus) { _, row in
                    if pad.isConnected { withAnimation { scroll.scrollTo(row.id, anchor: .center) } }
                }
            }
            .overlay { if let capturing { captureCard(capturing) } }
            .navigationTitle("Controller buttons")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .accessibilityIdentifier("controllerButtons.sheet")
        .onAppear {
            focus = .profile(chosenProfileID)
            pad.push("controller-buttons", handle)
        }
        .onDisappear {
            stopCapture()
            pad.pop("controller-buttons")
        }
    }

    // MARK: Rows

    private func rowBackground(_ row: Row) -> Color? {
        pad.isConnected && focus == row && capturing == nil ? Theme.v.opacity(0.16) : nil
    }

    private func profileTitle(_ id: String) -> String {
        switch id {
        case "":
            let console = mappings.defaultProfile(for: system)?.name ?? "Standard layout".localized
            return String(format: "Console default (%@)".localized, console)
        case "new":
            return "New profile".localized
        default:
            return mappings.profile(UUID(uuidString: id))?.name ?? ""
        }
    }

    private func profileRow(_ id: String) -> some View {
        let row = Row.profile(id)
        return Button { chooseProfile(id) } label: {
            HStack {
                if id == "new" {
                    Label("New profile", systemImage: "plus")
                } else {
                    Text(verbatim: profileTitle(id))
                }
                Spacer()
                if id != "new" && id == chosenProfileID {
                    Image(systemName: "checkmark").foregroundStyle(Theme.v).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(id != "new" && id == chosenProfileID ? .isSelected : [])
        .accessibilityIdentifier("controllerButtons.\(row.id)")
        .listRowBackground(rowBackground(row))
        .id(row.id)
    }

    private func buttonRow(_ button: RetroPad, _ name: String) -> some View {
        let sources = active.map { $0.sources(for: button) } ?? PadSource.allCases.filter { $0.standardTarget(for: system) == button }
        let presses = sources.map { $0.title.localized }
        let row = Row.button(button)
        return Button { startCapture(button) } label: {
            HStack(alignment: .firstTextBaseline) {
                Text(name.localized)
                Spacer()
                Text(verbatim: presses.isEmpty ? "—" : presses.joined(separator: ", "))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("controllerButtons.\(row.id)")
        .listRowBackground(rowBackground(row))
        .id(row.id)
    }

    // MARK: Profiles

    private func chooseProfile(_ id: String) {
        focus = .profile(id)
        if id == "new" {
            addProfile()
            focus = .profile(chosenProfileID)
            return
        }
        mappings.setChoice(mappings.profile(UUID(uuidString: id)), for: game)
    }

    /// A new profile, starting from the one in use, which this game then uses.
    @discardableResult
    private func addProfile() -> MappingProfile? {
        let count = mappings.profiles(for: system).count
        let name = count == 0 ? String(format: "My %@ layout".localized, system.name) : String(format: "Layout %lld".localized, count + 1)
        let profile = mappings.add(name: name, system: system, copying: active)
        // The console's first profile becomes its default (MappingStore.add); a later one is this game's own.
        if count > 0 { mappings.setChoice(profile, for: game) }
        return mappings.profile(profile.id)
    }

    /// The profile a remap changes: the one in use, otherwise a new one.
    private func editableProfile() -> MappingProfile? {
        active ?? addProfile()
    }

    private func reset(_ profile: MappingProfile) {
        var copy = profile
        copy.assignments = [:]
        mappings.update(copy)
        if focus == .reset { focus = .profile(chosenProfileID) }
    }

    // MARK: Press to assign

    private func startCapture(_ button: RetroPad) {
        focus = .button(button)
        capturing = button
        captureTimeout?.cancel()
        pad.onCaptureSource = { source in assign(source, to: button) }
        captureTimeout = Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { stopCapture() }
        }
    }

    private func stopCapture() {
        captureTimeout?.cancel()
        captureTimeout = nil
        pad.onCaptureSource = nil
        capturing = nil
    }

    private func assign(_ source: PadSource, to button: RetroPad) {
        stopCapture()
        capturedAt = Date()
        guard var profile = editableProfile() else { return }
        profile.capture(source, for: button)
        mappings.update(profile)
    }

    private func captureCard(_ button: RetroPad) -> some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { stopCapture() }
            VStack(spacing: 14) {
                Image(systemName: "gamecontroller.fill").font(.system(size: 30)).foregroundStyle(Theme.v)
                Text(verbatim: String(format: "Press the controller button for %@".localized, system.padButtonName(button).localized))
                    .font(Theme.display(17, weight: .semibold))
                    .multilineTextAlignment(.center)
                Text("Or choose it here:").font(.footnote).foregroundStyle(.secondary)
                // Touch fallback: the same choice without pressing.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                    ForEach(PadSource.allCases) { source in
                        Button(source.title.localized) { assign(source, to: button) }
                            .buttonStyle(.bordered)
                            .font(.footnote)
                            .accessibilityIdentifier("controllerButtons.capture.\(source.rawValue)")
                    }
                }
                Button("Cancel", role: .cancel) { stopCapture() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.u)
            }
            .padding(20)
            .frame(maxWidth: 420)
            .glassCard(cornerRadius: 22)
            .padding(20)
        }
        .accessibilityIdentifier("controllerButtons.capture")
    }

    // MARK: Controller

    private func handle(_ command: PadCommand) {
        guard capturing == nil else { return }
        let rows = rows
        guard let index = rows.firstIndex(of: focus) else { focus = rows.first ?? .profile(""); return }
        switch command {
        case .up: focus = rows[max(0, index - 1)]
        case .down: focus = rows[min(index + 1, rows.count - 1)]
        case .back: dismiss()
        case .confirm:
            guard Date().timeIntervalSince(capturedAt) > 0.4 else { return }
            switch focus {
            case .profile(let id): chooseProfile(id)
            case .button(let button): startCapture(button)
            case .reset: if let active { reset(active) }
            }
        default: break
        }
    }
}

/// Presents `ControllerButtonsSheet` over a player; `onDismiss` hands the player the profile now in use.
struct ControllerButtonsPresentation: ViewModifier {
    @Binding var isPresented: Bool
    let game: Game
    let onDismiss: () -> Void

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: onDismiss) {
            Group { ControllerButtonsSheet(game: game) }.texelEnvironment()
        }
    }
}
