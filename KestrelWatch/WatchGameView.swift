import SwiftUI
import WatchKit

/// The control settings, kept on the watch.
enum WatchControlSettings {
    /// What turning the Digital Crown presses: "a", "b" or "off". The watch screen takes one finger at a time, so the
    /// crown, turned with the thumb, is how a jump goes with a direction held.
    static let crown = "controls.crown"
    static let haptics = "controls.haptics"
    /// The d-pad on the right and the buttons on the left (for the watch on the right wrist, or by taste).
    static let swapSides = "controls.swapSides"
    /// The controls fade while they aren't touched, so the picture shows through.
    static let fade = "controls.fade"
}

/// A game on the watch, laid out for one finger. The screen below the top row is two touch areas: the left half is
/// the d-pad wherever the finger lands in it (its direction measured from the drawn pad's centre), the right half the
/// face buttons (the nearer one, both when the finger is between them, and sliding from one to the other works).
/// START, SELECT and L/R sit along the top; the crown presses A or B; the ⏸ button opens the pause menu.
struct WatchGameView: View {
    let game: WatchLibrary.Game
    let theme: WatchTheme
    @State private var core: WatchCore
    @State private var showMenu = false
    @State private var crown = 0.0
    @State private var crownHeld = false
    @State private var crownRelease: Task<Void, Never>?
    @State private var held: Set<WatchButton> = []
    /// Which area the touch began in (true for the d-pad).
    @State private var touchOnPad: Bool?
    @State private var dimmed = false
    @State private var dimTask: Task<Void, Never>?
    @AppStorage(WatchControlSettings.crown) private var crownButton = "a"
    @AppStorage(WatchControlSettings.haptics) private var haptics = true
    @AppStorage(WatchControlSettings.swapSides) private var swapSides = false
    @AppStorage(WatchControlSettings.fade) private var fade = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    init(game: WatchLibrary.Game, theme: WatchTheme) {
        self.game = game
        self.theme = theme
        _core = State(initialValue: WatchCore(game: game.file, system: game.system))
    }

    var body: some View {
        GeometryReader { geo in
            let layout = ControlLayout(size: geo.size, swapped: swapSides)
            ZStack {
                Color.black
                picture(geo.size)
                touchArea(layout)
                drawnControls(layout)
                    .opacity(dimmed ? 0.3 : 1)
                    .animation(.easeOut(duration: 0.4), value: dimmed)
                    .allowsHitTesting(false)
                topRow
                    .frame(maxHeight: .infinity, alignment: .top)
                    .opacity(dimmed ? 0.45 : 1)
            }
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .focusable()
        .focusEffectDisabled()
        .digitalCrownRotation($crown, from: -1_000_000, through: 1_000_000, by: 1, sensitivity: .high,
                              isContinuous: true, isHapticFeedbackEnabled: false)
        .onChange(of: crown) { _, _ in crownTurned() }
        .onAppear {
            core.start()
            touched()
        }
        .onDisappear {
            crownRelease?.cancel()
            dimTask?.cancel()
            core.stop()
        }
        .onChange(of: scenePhase) { _, phase in core.paused = phase != .active || showMenu }
        .onChange(of: showMenu) { _, open in
            core.paused = open || scenePhase != .active
            if open { release(all: true) }
        }
        .sheet(isPresented: $showMenu) {
            PauseMenu(title: game.title, theme: theme) { dismiss() }
        }
    }

    // MARK: Picture

    @ViewBuilder
    private func picture(_ size: CGSize) -> some View {
        if let picture = core.picture {
            Image(decorative: picture, scale: 1)
                .interpolation(.none)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size.width, height: size.height)
        } else if let problem = core.problem {
            VStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(theme.brand)
                Text(problem).font(.footnote).multilineTextAlignment(.center)
            }
            .padding()
        } else {
            ProgressView().tint(theme.accent)
        }
    }

    // MARK: Layout

    /// Where the drawn d-pad and buttons sit, and the line between the two touch areas.
    struct ControlLayout {
        let size: CGSize
        let swapped: Bool
        let top: CGFloat = 34
        var pad: CGFloat { min(size.width * 0.47, size.height * 0.52) }
        var padCentre: CGPoint {
            let x = swapped ? size.width - pad / 2 - 4 : pad / 2 + 4
            return CGPoint(x: x, y: size.height - pad / 2 - 4)
        }
        var faceCentre: CGPoint {
            let x = swapped ? pad / 2 + 4 : size.width - pad / 2 - 4
            return CGPoint(x: x, y: size.height - pad / 2 - 4)
        }
        /// A (the right-hand face button) up and right of the face centre, B down and left.
        var aCentre: CGPoint { CGPoint(x: faceCentre.x + pad * 0.21, y: faceCentre.y - pad * 0.19) }
        var bCentre: CGPoint { CGPoint(x: faceCentre.x - pad * 0.21, y: faceCentre.y + pad * 0.19) }
        func onPad(_ point: CGPoint) -> Bool { swapped ? point.x >= size.width / 2 : point.x < size.width / 2 }
    }

    // MARK: Touch

    private func touchArea(_ layout: ControlLayout) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .padding(.top, layout.top)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { value in
                    touched()
                    // The area was fixed when the finger came down, so a direction held near the middle stays a direction.
                    // The padding is part of the view the gesture is on, so these are already in screen points.
                    let start = value.startLocation, point = value.location
                    if touchOnPad == nil { touchOnPad = layout.onPad(start) }
                    set(touchOnPad == true ? directions(at: point, layout) : faces(at: point, layout))
                }
                .onEnded { _ in
                    touchOnPad = nil
                    set([])
                })
    }

    private func directions(at point: CGPoint, _ layout: ControlLayout) -> Set<WatchButton> {
        let dx = point.x - layout.padCentre.x, dy = point.y - layout.padCentre.y
        let big = max(abs(dx), abs(dy))
        // A small dead zone at the centre; past it, an axis counts when it is at least 40% of the larger one (diagonals).
        guard big > layout.pad * 0.1 else { return [] }
        var result: Set<WatchButton> = []
        if abs(dx) >= big * 0.4 { result.insert(dx < 0 ? .left : .right) }
        if abs(dy) >= big * 0.4 { result.insert(dy < 0 ? .up : .down) }
        return result
    }

    private func faces(at point: CGPoint, _ layout: ControlLayout) -> Set<WatchButton> {
        let toA = hypot(point.x - layout.aCentre.x, point.y - layout.aCentre.y)
        let toB = hypot(point.x - layout.bCentre.x, point.y - layout.bCentre.y)
        // Between the two (the distances nearly equal): both, for games that want A and B together.
        if abs(toA - toB) < layout.pad * 0.12 { return [.a, .b] }
        return toA < toB ? [.a] : [.b]
    }

    /// The finger's buttons, with a tap on the wrist for each one newly pressed.
    private func set(_ next: Set<WatchButton>) {
        guard next != held else { return }
        for button in held.subtracting(next) { core.setButton(button, down: false) }
        let pressed = next.subtracting(held)
        for button in pressed { core.setButton(button, down: true) }
        held = next
        if haptics, !pressed.isEmpty { WKInterfaceDevice.current().play(.click) }
    }

    private func release(all: Bool) {
        set([])
        touchOnPad = nil
        if all, crownHeld, let button = crownTarget {
            core.setButton(button, down: false)
            crownHeld = false
        }
    }

    // MARK: Crown

    private var crownTarget: WatchButton? {
        switch crownButton {
        case "a": .a
        case "b": .b
        default: nil
        }
    }

    /// Turning the crown holds its button; it lets go a moment after the crown stops.
    private func crownTurned() {
        guard let button = crownTarget, !showMenu else { return }
        if !crownHeld {
            crownHeld = true
            core.setButton(button, down: true)
        }
        crownRelease?.cancel()
        crownRelease = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            core.setButton(button, down: false)
            crownHeld = false
        }
    }

    // MARK: Fading

    private func touched() {
        dimmed = false
        dimTask?.cancel()
        guard fade else { return }
        dimTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            dimmed = true
        }
    }

    // MARK: Drawing

    private func drawnControls(_ layout: ControlLayout) -> some View {
        let labels = game.system.faceLabels
        let crownOn = crownHeld ? crownTarget : nil
        return ZStack {
            DPadShape(held: held, theme: theme)
                .frame(width: layout.pad, height: layout.pad)
                .position(layout.padCentre)
            faceButton(labels.0, lit: held.contains(.a) || crownOn == .a)
                .position(layout.aCentre)
            faceButton(labels.1, lit: held.contains(.b) || crownOn == .b)
                .position(layout.bCentre)
        }
    }

    private func faceButton(_ label: String, lit: Bool) -> some View {
        Text(label).font(WatchTheme.display(16, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: 42, height: 42)
            .background { Circle().fill(theme.brand).opacity(lit ? 0.95 : 0.5) }
            .overlay { Circle().strokeBorder(.white.opacity(lit ? 0.65 : 0.3), lineWidth: 0.8) }
            .shadow(color: theme.accent.opacity(lit ? 0.7 : 0), radius: 6)
            .scaleEffect(lit ? 0.92 : 1)
    }

    private var topRow: some View {
        let system = game.system
        return HStack(spacing: 5) {
            Button { showMenu = true } label: {
                Image(systemName: "pause.fill").font(.system(size: 11, weight: .heavy)).frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .background(.black.opacity(0.5), in: Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.6) }
            if system.hasShoulders { pill("L", .l) }
            Spacer()
            if system.hasSelect { pill("SELECT", .select) }
            pill(system.startLabel, .start)
            if system.hasShoulders { pill("R", .r) }
        }
        .padding(.horizontal, 8).padding(.top, 5)
    }

    private func pill(_ label: String, _ button: WatchButton) -> some View {
        HoldButton(core: core, button: button, haptics: haptics, onTouch: touched) { pressed in
            Text(label).font(.system(size: 9, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 7).frame(height: 24)
                .background {
                    Capsule().fill(pressed ? AnyShapeStyle(theme.brand) : AnyShapeStyle(Color.black.opacity(0.5)))
                }
                .overlay { Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.6) }
        }
    }
}

/// Holds its button down for as long as a finger is on it.
private struct HoldButton<Label: View>: View {
    let core: WatchCore
    let button: WatchButton
    let haptics: Bool
    let onTouch: () -> Void
    @ViewBuilder let label: (Bool) -> Label
    @State private var pressed = false

    var body: some View {
        label(pressed)
            .contentShape(Rectangle().inset(by: -4))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    onTouch()
                    guard !pressed else { return }
                    pressed = true
                    core.setButton(button, down: true)
                    if haptics { WKInterfaceDevice.current().play(.click) }
                }
                .onEnded { _ in
                    pressed = false
                    core.setButton(button, down: false)
                })
    }
}

/// The drawn d-pad: a cross whose pressed arms light up in the theme's colours.
private struct DPadShape: View {
    let held: Set<WatchButton>
    let theme: WatchTheme

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let arm = side * 0.3
            ZStack {
                Circle().fill(.black.opacity(0.35))
                Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.6)
                ForEach([WatchButton.up, .down, .left, .right], id: \.self) { direction in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(held.contains(direction) ? AnyShapeStyle(theme.brand) : AnyShapeStyle(Color.white.opacity(0.28)))
                        .frame(width: arm, height: arm)
                        .offset(offset(direction, arm))
                }
                RoundedRectangle(cornerRadius: 3).fill(Color.white.opacity(0.28)).frame(width: arm, height: arm)
            }
            .frame(width: side, height: side)
        }
    }

    private func offset(_ direction: WatchButton, _ arm: CGFloat) -> CGSize {
        switch direction {
        case .up: CGSize(width: 0, height: -arm)
        case .down: CGSize(width: 0, height: arm)
        case .left: CGSize(width: -arm, height: 0)
        default: CGSize(width: arm, height: 0)
        }
    }
}

/// The pause menu: back to the game, the control settings, or quit.
private struct PauseMenu: View {
    let title: String
    let theme: WatchTheme
    let quit: () -> Void
    @AppStorage(WatchControlSettings.crown) private var crownButton = "a"
    @AppStorage(WatchControlSettings.haptics) private var haptics = true
    @AppStorage(WatchControlSettings.swapSides) private var swapSides = false
    @AppStorage(WatchControlSettings.fade) private var fade = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack { menu }
    }

    private var menu: some View {
        List {
            Text(title)
                .font(WatchTheme.display(15, weight: .heavy))
                .foregroundStyle(theme.brand)
                .listRowBackground(Color.clear)
            Button { dismiss() } label: { Label("Resume", systemImage: "play.fill") }
            Section("Controls") {
                Picker("Digital Crown", selection: $crownButton) {
                    Text("Presses A").tag("a")
                    Text("Presses B").tag("b")
                    Text("Off").tag("off")
                }
                Toggle("Taps on wrist", isOn: $haptics)
                Toggle("D-pad on right", isOn: $swapSides)
                Toggle("Fade controls", isOn: $fade)
            }
            Section {
                Button(role: .destructive) {
                    dismiss()
                    quit()
                } label: { Label("Quit game", systemImage: "xmark") }
            } footer: {
                Text("The game's own save is kept.")
            }
        }
        .tint(theme.accent)
        .containerBackground(for: .navigation) { theme.background }
    }
}
