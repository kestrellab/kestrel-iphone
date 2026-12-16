import SwiftUI

/// A game on the watch: the picture as large as the screen allows, the buttons laid over its lower part. Left of the
/// middle is the d-pad (the direction from its centre to the finger, diagonals too), right of it A above-right and B
/// below-left; START and SELECT sit along the top beside the close button.
struct WatchGameView: View {
    let game: WatchLibrary.Game
    @State private var core: WatchCore
    @State private var confirmQuit = false
    @Environment(\.dismiss) private var dismiss

    init(game: WatchLibrary.Game) {
        self.game = game
        _core = State(initialValue: WatchCore(game: game.url))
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
                    Text(problem).font(.footnote).multilineTextAlignment(.center).padding()
                } else {
                    ProgressView()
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
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button { confirmQuit = true } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .background(.black.opacity(0.45), in: Circle())
                Spacer()
                small("SELECT", .select)
                small("START", .start)
            }
            .padding(.horizontal, 8).padding(.top, 6)
            Spacer()
            HStack(alignment: .bottom) {
                DPad(core: core).frame(width: pad, height: pad)
                Spacer()
                ZStack {
                    round("A", .a).offset(x: pad * 0.2, y: -pad * 0.18)
                    round("B", .b).offset(x: -pad * 0.2, y: pad * 0.18)
                }
                .frame(width: pad, height: pad)
            }
            .padding(.horizontal, 4).padding(.bottom, 4)
        }
    }

    private func round(_ label: String, _ button: WatchButton) -> some View {
        HoldButton(core: core, buttons: [button]) { pressed in
            Text(label).font(.system(size: 15, weight: .heavy, design: .rounded))
                .frame(width: 40, height: 40)
                .background(Circle().fill(pressed ? .white.opacity(0.45) : .white.opacity(0.22)))
        }
    }

    private func small(_ label: String, _ button: WatchButton) -> some View {
        HoldButton(core: core, buttons: [button]) { pressed in
            Text(label).font(.system(size: 9, weight: .bold, design: .rounded))
                .padding(.horizontal, 7).frame(height: 22)
                .background(Capsule().fill(pressed ? .white.opacity(0.45) : .white.opacity(0.2)))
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

/// A d-pad: the finger's direction from the centre picks up, down, left, right or a diagonal.
private struct DPad: View {
    let core: WatchCore
    @State private var held: Set<WatchButton> = []

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(.white.opacity(0.12))
                Image(systemName: "dpad").font(.system(size: side * 0.55)).foregroundStyle(.white.opacity(held.isEmpty ? 0.55 : 0.85))
            }
            .frame(width: side, height: side)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let dx = value.location.x - side / 2, dy = value.location.y - side / 2
                    var next: Set<WatchButton> = []
                    // A dead zone in the middle; past it, a direction counts when it is at least 40% of the larger one.
                    let dead = side * 0.12
                    if max(abs(dx), abs(dy)) > dead {
                        let big = max(abs(dx), abs(dy))
                        if abs(dx) >= big * 0.4 { next.insert(dx < 0 ? .left : .right) }
                        if abs(dy) >= big * 0.4 { next.insert(dy < 0 ? .up : .down) }
                    }
                    set(next)
                }
                .onEnded { _ in set([]) })
        }
    }

    private func set(_ next: Set<WatchButton>) {
        guard next != held else { return }
        for button in held.subtracting(next) { core.setButton(button, down: false) }
        for button in next.subtracting(held) { core.setButton(button, down: true) }
        held = next
    }
}
