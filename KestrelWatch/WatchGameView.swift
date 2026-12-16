import SwiftUI

/// A game on the watch: the picture as large as the screen allows, the console's own buttons over its lower part, in
/// the phone's theme. Left is the d-pad (the direction from its centre to the finger, diagonals too); right are the two
/// face buttons, as the console labels them; START (or the console's own) and SELECT sit along the top beside the close
/// button, with L and R for the Advance.
struct WatchGameView: View {
    let game: WatchLibrary.Game
    let theme: WatchTheme
    @State private var core: WatchCore
    @State private var confirmQuit = false
    @Environment(\.dismiss) private var dismiss

    init(game: WatchLibrary.Game, theme: WatchTheme) {
        self.game = game
        self.theme = theme
        _core = State(initialValue: WatchCore(game: game.file, system: game.system))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let picture = core.picture {
                    Image(decorative: picture, scale: 1)
                        .interpolation(.none)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else if let problem = core.problem {
                    VStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(theme.brand)
                        Text(problem).font(.footnote).multilineTextAlignment(.center)
                    }
                    .padding()
                } else {
                    ProgressView().tint(theme.accent)
                }
                controls(in: geo.size)
            }
        }
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { core.start() }
        .onDisappear { core.stop() }
        .confirmationDialog("Quit \(game.title)?", isPresented: $confirmQuit) {
            Button("Quit", role: .destructive) { dismiss() }
            Button("Keep playing", role: .cancel) {}
        } message: {
            Text("The game's own save is kept.")
        }
    }

    @ViewBuilder
    private func controls(in size: CGSize) -> some View {
        let pad = min(size.width * 0.46, size.height * 0.5)
        let system = game.system
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                Button { confirmQuit = true } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .heavy)).frame(width: 28, height: 28)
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
            .padding(.horizontal, 8).padding(.top, 6)
            Spacer()
            HStack(alignment: .bottom) {
                DPad(core: core, theme: theme).frame(width: pad, height: pad)
                Spacer()
                ZStack {
                    face(system.faceLabels.0, .a).offset(x: pad * 0.2, y: -pad * 0.18)
                    face(system.faceLabels.1, .b).offset(x: -pad * 0.2, y: pad * 0.18)
                }
                .frame(width: pad, height: pad)
            }
            .padding(.horizontal, 4).padding(.bottom, 4)
        }
    }

    private func face(_ label: String, _ button: WatchButton) -> some View {
        HoldButton(core: core, buttons: [button]) { pressed in
            Text(label).font(WatchTheme.display(15, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background {
                    Circle().fill(theme.brand).opacity(pressed ? 0.95 : 0.55)
                }
                .overlay { Circle().strokeBorder(.white.opacity(pressed ? 0.6 : 0.3), lineWidth: 0.8) }
                .shadow(color: theme.accent.opacity(pressed ? 0.7 : 0), radius: 6)
                .scaleEffect(pressed ? 0.92 : 1)
        }
    }

    private func pill(_ label: String, _ button: WatchButton) -> some View {
        HoldButton(core: core, buttons: [button]) { pressed in
            Text(label).font(.system(size: 9, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 7).frame(height: 22)
                .background {
                    Capsule().fill(pressed ? AnyShapeStyle(theme.brand) : AnyShapeStyle(Color.black.opacity(0.5)))
                }
                .overlay { Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.6) }
        }
    }
}

/// Holds its buttons down for as long as a finger is on it.
private struct HoldButton<Label: View>: View {
    let core: WatchCore
    let buttons: [WatchButton]
    @ViewBuilder let label: (Bool) -> Label
    @State private var pressed = false

    var body: some View {
        label(pressed)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressed else { return }
                    pressed = true
                    buttons.forEach { core.setButton($0, down: true) }
                }
                .onEnded { _ in
                    pressed = false
                    buttons.forEach { core.setButton($0, down: false) }
                })
    }
}

/// A d-pad: the finger's direction from the centre picks up, down, left, right or a diagonal. The pressed arms light up
/// in the theme's colours.
private struct DPad: View {
    let core: WatchCore
    let theme: WatchTheme
    @State private var held: Set<WatchButton> = []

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
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.28)).frame(width: arm, height: arm)
            }
            .frame(width: side, height: side)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let dx = value.location.x - side / 2, dy = value.location.y - side / 2
                    var next: Set<WatchButton> = []
                    // A dead zone in the middle; past it, a direction counts when it is at least 40% of the larger one.
                    let big = max(abs(dx), abs(dy))
                    if big > side * 0.12 {
                        if abs(dx) >= big * 0.4 { next.insert(dx < 0 ? .left : .right) }
                        if abs(dy) >= big * 0.4 { next.insert(dy < 0 ? .up : .down) }
                    }
                    set(next)
                }
                .onEnded { _ in set([]) })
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

    private func set(_ next: Set<WatchButton>) {
        guard next != held else { return }
        for button in held.subtracting(next) { core.setButton(button, down: false) }
        for button in next.subtracting(held) { core.setButton(button, down: true) }
        held = next
    }
}
