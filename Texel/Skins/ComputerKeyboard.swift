import SwiftUI
import UIKit

/// A full keyboard over the game for the home computers (MSX, the Commodores, Amiga, DOS, Atari, Amstrad, Mac, Apple II, the Japanese PCs; the Sinclairs get their own 40 keys), opened with the keyboard button
/// at the top of the screen. A PC layout, with a top row of the machine's own keys (the C64's RUN/STOP and RESTORE, the
/// MSX's STOP and SELECT, the Amiga's Help, function keys). Shift, Ctrl, Alt and the machine's modifier keys stay down
/// after a tap until the next key, so one finger can type a capital or a Ctrl combination; a second tap lets go.
/// Keys reach the core as libretro key codes through `ComputerInput`.
struct ComputerKeyboard: View {
    let system: GameSystem
    let input: ComputerInput
    @State private var latched: Set<UInt32> = []

    struct Key: Identifiable {
        let label: String
        let code: UInt32
        var width: CGFloat = 1
        /// Stays down after a tap until the next ordinary key.
        var sticky = false
        var id: String { label + "-" + String(code) }
    }

    private var rows: [[Key]] { Self.rows(for: system) }

    var body: some View {
        if system == .appleII {
            // The Apple II has a keyboard of its own, in its own case.
            GeometryReader { geometry in
                AppleIICase(width: geometry.size.width, height: geometry.size.height, input: input, slim: true)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .frame(height: 232)
        } else {
            keys
        }
    }

    private var keys: some View {
        GeometryReader { geometry in
            let units = rows.map { $0.reduce(0) { $0 + $1.width } }.max() ?? 15
            let spacing: CGFloat = 4
            let unit = (geometry.size.width - spacing * (units - 1)) / units
            let height = min(40, max(28, unit * 0.92))
            VStack(spacing: spacing) {
                ForEach(rows.indices, id: \.self) { index in
                    HStack(spacing: spacing) {
                        ForEach(rows[index]) { key in
                            ComputerKeyboardKey(key: key, latched: latched.contains(key.code), height: height,
                                                width: unit * key.width + spacing * (key.width - 1).rounded(.down)) { down in
                                press(key, down: down)
                            }
                        }
                    }
                }
            }
            .frame(width: geometry.size.width)
        }
        .frame(height: CGFloat(rows.count) * 44)
        .padding(8)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onDisappear {
            for code in latched { input.setKey(code, down: false) }
            latched.removeAll()
        }
        .accessibilityIdentifier("computer.keyboard")
    }

    private func press(_ key: Key, down: Bool) {
        if key.sticky {
            // A tap latches the modifier; a tap on a latched one lets it go.
            guard down else { return }
            if latched.contains(key.code) {
                latched.remove(key.code)
                input.setKey(key.code, down: false)
            } else {
                latched.insert(key.code)
                input.setKey(key.code, down: true)
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            return
        }
        input.setKey(key.code, down: down)
        if down {
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
        } else if !latched.isEmpty {
            // The modifiers were for this key: let them go just after it, so the core sees them held with it.
            let held = latched
            latched.removeAll()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                for code in held { input.setKey(code, down: false) }
            }
        }
    }

    // MARK: Layouts

    private static func letters(_ text: String) -> [Key] {
        text.map { Key(label: String($0).uppercased(), code: UInt32($0.asciiValue ?? 0)) }
    }

    private static func function(_ numbers: [Int]) -> [Key] {
        numbers.map { Key(label: "F\($0)", code: RetroKey.f($0)) }
    }

    /// The Sinclair machines' own 40-key layout: four rows of ten, as printed on the Spectrum and ZX81.
    private static func sinclairRows(for system: GameSystem) -> [[Key]] {
        let shift = Key(label: system == .zx81 ? "SHIFT" : "CAPS", code: RetroKey.leftShift, width: 1.3, sticky: true)
        let top: [Key] = system == .zx81
            // 81: RUBOUT is Backspace (SHIFT 0).
            ? [Key(label: "RUBOUT", code: RetroKey.backspace, width: 2)]
            // Fuse: EDIT is Esc (CAPS 1), DELETE Backspace (CAPS 0), the cursor keys CAPS 5 to 8.
            : [Key(label: "EDIT", code: RetroKey.escape, width: 1.4), Key(label: "DELETE", code: RetroKey.backspace, width: 1.6),
               Key(label: "←", code: RetroKey.left), Key(label: "↓", code: RetroKey.down), Key(label: "↑", code: RetroKey.up),
               Key(label: "→", code: RetroKey.right)]
        let lower: [Key] = [shift] + letters("zxcvbnm")
            + (system == .zx81 ? [Key(label: ".", code: 46), Key(label: ",", code: 44)]
                               : [Key(label: "SYM", code: RetroKey.leftControl, width: 1.2, sticky: true)])
            + [Key(label: "SPACE", code: RetroKey.space, width: 1.6)]
        return [top, letters("1234567890"), letters("qwertyuiop"),
                letters("asdfghjkl") + [Key(label: system == .zx81 ? "NEW LINE" : "ENTER", code: RetroKey.returnKey, width: 1.8)],
                lower]
    }

    static func rows(for system: GameSystem) -> [[Key]] {
        if system == .zxSpectrum || system == .zx81 { return sinclairRows(for: system) }
        let esc = Key(label: "Esc", code: RetroKey.escape)
        let top: [Key]
        switch system {
        case .msx:
            // blueMSX: STOP is End, SELECT Page Up, HOME Home, GRAPH Left Alt.
            top = [esc] + function([1, 2, 3, 4, 5]) + [
                Key(label: "STOP", code: RetroKey.end, width: 1.3), Key(label: "SEL", code: RetroKey.pageUp),
                Key(label: "HOME", code: RetroKey.home, width: 1.3), Key(label: "INS", code: RetroKey.insert),
                Key(label: "DEL", code: RetroKey.delete), Key(label: "GRAPH", code: RetroKey.leftAlt, width: 1.4, sticky: true),
            ]
        case .c64:
            // VICE, symbolic keymap: RUN/STOP is Esc, RESTORE Page Up, CLR/HOME Home, £ backslash, ← the backquote.
            top = [Key(label: "RUN/STOP", code: RetroKey.escape, width: 1.8), Key(label: "RESTORE", code: RetroKey.pageUp, width: 1.7),
                   Key(label: "CLR/HOME", code: RetroKey.home, width: 1.8), Key(label: "£", code: 92), Key(label: "←", code: 96)]
                + function([1, 3, 5, 7])
        case .amiga:
            // PUAE: Help is Insert.
            top = [esc] + function(Array(1...10)) + [Key(label: "Del", code: RetroKey.delete), Key(label: "Help", code: RetroKey.insert, width: 1.2)]
        case .vic20, .c128, .plus4, .pet:
            // VICE, symbolic keymap, as the C64.
            top = [Key(label: "RUN/STOP", code: RetroKey.escape, width: 1.8), Key(label: "RESTORE", code: RetroKey.pageUp, width: 1.7),
                   Key(label: "CLR/HOME", code: RetroKey.home, width: 1.8), Key(label: "£", code: 92), Key(label: "←", code: 96)]
                + function(system == .pet ? [] : [1, 3, 5, 7])
        case .amstradCPC:
            // Caprice32: CLR is Delete, COPY Alt; the function keys are the number pad's f0 to f9.
            top = [esc] + function(Array(1...9)) + [Key(label: "CLR", code: RetroKey.delete), Key(label: "COPY", code: RetroKey.leftAlt, width: 1.3)]
        case .atari8bit:
            // Atari800: Option, Select and Start on F2 to F4, Reset F5, Help F6, Break Pause, Clear Home.
            top = [esc, Key(label: "OPTION", code: RetroKey.f(2), width: 1.5), Key(label: "SELECT", code: RetroKey.f(3), width: 1.5),
                   Key(label: "START", code: RetroKey.f(4), width: 1.5), Key(label: "RESET", code: RetroKey.f(5), width: 1.4),
                   Key(label: "HELP", code: RetroKey.f(6), width: 1.3), Key(label: "BREAK", code: RetroKey.pause, width: 1.4),
                   Key(label: "CLEAR", code: RetroKey.home, width: 1.4), Key(label: "INS", code: RetroKey.insert),
                   Key(label: "DEL", code: RetroKey.delete)]
        case .atariST:
            // Hatari: Undo is End, Help F11.
            top = [esc] + function(Array(1...10)) + [Key(label: "Undo", code: RetroKey.end, width: 1.2), Key(label: "Help", code: RetroKey.f(11), width: 1.2),
                                                    Key(label: "Del", code: RetroKey.delete)]
        case .mac:
            // Mini vMac: Command is Alt, Control Ctrl.
            top = [esc] + function(Array(1...8)) + [Key(label: "Del", code: RetroKey.delete),
                                                   Key(label: "⌘", code: RetroKey.leftAlt, width: 1.3, sticky: true)]
        default:
            top = [esc] + function(Array(1...12))
        }
        let tabLabel = system == .c64 ? "C=" : "Tab"
        let numbers: [Key] = [Key(label: "`", code: 96)] + letters("1234567890") + [
            Key(label: "-", code: 45), Key(label: "=", code: 61), Key(label: "⌫", code: RetroKey.backspace, width: 1.6),
        ]
        let upper: [Key] = [Key(label: tabLabel, code: RetroKey.tab, width: 1.4, sticky: system == .c64)] + letters("qwertyuiop") + [
            Key(label: "[", code: 91), Key(label: "]", code: 93), Key(label: "\\", code: 92, width: 1.2),
        ]
        let home: [Key] = [Key(label: "Caps", code: RetroKey.capsLock, width: 1.6)] + letters("asdfghjkl") + [
            Key(label: ";", code: 59), Key(label: "'", code: 39), Key(label: "Return", code: RetroKey.returnKey, width: 2),
        ]
        let lower: [Key] = [Key(label: "Shift", code: RetroKey.leftShift, width: 2.1, sticky: true)] + letters("zxcvbnm") + [
            Key(label: ",", code: 44), Key(label: ".", code: 46), Key(label: "/", code: 47),
            Key(label: "Shift", code: RetroKey.rightShift, width: 1.4, sticky: true), Key(label: "↑", code: RetroKey.up),
        ]
        let arrows = [Key(label: "←", code: RetroKey.left), Key(label: "↓", code: RetroKey.down), Key(label: "→", code: RetroKey.right)]
        let ctrl = Key(label: "Ctrl", code: RetroKey.leftControl, width: 1.4, sticky: true)
        let alt = Key(label: "Alt", code: RetroKey.leftAlt, width: 1.2, sticky: true)
        let bottom: [Key]
        switch system {
        case .amiga:
            bottom = [ctrl, Key(label: "A◀︎", code: RetroKey.leftSuper, width: 1.2, sticky: true), alt,
                      Key(label: "", code: RetroKey.space, width: 5.4),
                      Key(label: "Alt", code: RetroKey.rightAlt, width: 1.2, sticky: true),
                      Key(label: "▶︎A", code: RetroKey.rightSuper, width: 1.2, sticky: true)] + arrows
        case .dos:
            bottom = [ctrl, alt, Key(label: "", code: RetroKey.space, width: 4.6),
                      Key(label: "Home", code: RetroKey.home, width: 1.1), Key(label: "End", code: RetroKey.end),
                      Key(label: "PgUp", code: RetroKey.pageUp, width: 1.1), Key(label: "PgDn", code: RetroKey.pageDown, width: 1.1)] + arrows
        case .msx:
            bottom = [ctrl, Key(label: "", code: RetroKey.space, width: 8.4)] + arrows
        default:
            bottom = [ctrl, Key(label: "", code: RetroKey.space, width: 8.6)] + arrows
        }
        return [top, numbers, upper, home, lower, bottom]
    }
}

private struct ComputerKeyboardKey: View {
    let key: ComputerKeyboard.Key
    let latched: Bool
    let height: CGFloat
    let width: CGFloat
    let send: (Bool) -> Void
    @State private var pressed = false

    var body: some View {
        Text(key.label)
            .font(.system(size: key.label.count > 3 ? 11 : 15, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(.white)
            .frame(width: max(width, 10), height: height)
            .background(Color.white.opacity(pressed || latched ? 0.4 : 0.15), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                if latched { RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Theme.v, lineWidth: 1.5) }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        send(true)
                    }
                    .onEnded { _ in
                        pressed = false
                        send(false)
                    }
            )
            .onDisappear {
                if pressed {
                    pressed = false
                    send(false)
                }
            }
            .accessibilityLabel(key.label.isEmpty ? "Space" : key.label)
            .accessibilityAddTraits(.isButton)
    }
}

/// The game picture as a touchpad for the Amiga's and DOS games' mouse: drag a finger to move it, tap to click, tap with
/// two fingers to right-click, and hold still a moment before dragging to hold the button down (to drag something).
struct ComputerMouseSurface: UIViewRepresentable {
    let input: ComputerInput
    /// Mouse units per point of finger travel: the game's pixels per point of the picture on screen.
    let unitsPerPoint: CGFloat

    func makeUIView(context: Context) -> ComputerMouseView {
        let view = ComputerMouseView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Mouse touchpad"
        return view
    }

    func updateUIView(_ view: ComputerMouseView, context: Context) {
        view.input = input
        view.unitsPerPoint = unitsPerPoint
    }
}

final class ComputerMouseView: UIView {
    var input: ComputerInput?
    var unitsPerPoint: CGFloat = 1

    private var pointer: UITouch?
    private var start = CGPoint.zero
    private var startTime: TimeInterval = 0
    private var moved = false
    private var twoFingers = false
    private var dragging = false
    private var hold: DispatchWorkItem?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if pointer == nil {
                pointer = touch
                start = touch.location(in: self)
                startTime = touch.timestamp
                moved = false
                twoFingers = false
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.pointer != nil, !self.moved, !self.twoFingers else { return }
                    // Held still: the button stays down while the finger drags.
                    self.dragging = true
                    self.input?.setMouseButton(right: false, down: true)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
                hold = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
            } else {
                twoFingers = true
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let pointer, touches.contains(pointer) else { return }
        let now = pointer.location(in: self), before = pointer.previousLocation(in: self)
        if hypot(now.x - start.x, now.y - start.y) > 8 { moved = true }
        input?.moveMouse(x: Float((now.x - before.x) * unitsPerPoint), y: Float((now.y - before.y) * unitsPerPoint))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let pointer, touches.contains(pointer) else { return }
        let quick = pointer.timestamp - startTime < 0.3
        hold?.cancel()
        hold = nil
        if dragging {
            input?.setMouseButton(right: false, down: false)
        } else if !moved && quick {
            input?.click(right: twoFingers)
        }
        self.pointer = nil
        dragging = false
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let pointer, touches.contains(pointer) else { return }
        hold?.cancel()
        hold = nil
        if dragging { input?.setMouseButton(right: false, down: false) }
        self.pointer = nil
        dragging = false
    }
}
