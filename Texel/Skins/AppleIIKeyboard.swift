import SwiftUI

/// The Apple II's keyboard skin: the game on a beige monitor above the computer's own case, with brown keys that go down
/// under a finger and clack (`KeyClack`). The keyboard button at the top of the screen swaps it with the game pad.
/// The layout is the Apple IIe's; the colours are the Apple II Plus's. The badge is Kestrel Lab's, not Apple's.
struct AppleIIPlayArea<Picture: View>: View {
    let size: CGSize
    let landscape: Bool
    let aspect: CGFloat
    let input: ComputerInput
    @ViewBuilder let picture: (CGSize) -> Picture

    private var shape: CGFloat { aspect.isFinite && aspect > 0 ? aspect : 4.0 / 3 }

    var body: some View {
        if landscape { sideways } else { upright }
    }

    private var upright: some View {
        let top: CGFloat = 54 // The buttons at the top of the screen.
        let wide = size.width - 36
        let high = min(wide / shape, size.height * 0.42)
        let monitor = high + 48
        let deck = max(200, size.height - top - monitor - 6)
        return VStack(spacing: 0) {
            Color.black.frame(height: top)
            AppleIIMonitor { picture(CGSize(width: wide, height: high)).frame(width: wide, height: high) }
                .frame(width: size.width - 8, height: monitor)
            Color.black.frame(height: 6)
            AppleIICase(width: size.width, height: deck, input: input)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(alignment: .bottom) { AppleIIColor.caseLow.frame(height: 40).ignoresSafeArea() }
        .background(Color.black)
    }

    /// Sideways the picture stays clear of the keys, since an Apple II game types at the bottom of its screen.
    private var sideways: some View {
        let deck = min(340, max(176, size.height * 0.49))
        let high = size.height - deck - 10
        let wide = min(size.width, high * shape)
        return VStack(spacing: 0) {
            picture(CGSize(width: wide, height: high))
                .frame(width: wide, height: high)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.vertical, 5)
            AppleIICase(width: size.width, height: deck, input: input, slim: true)
        }
        .frame(width: size.width, height: size.height)
        .background(alignment: .bottom) { AppleIIColor.caseLow.frame(height: 40).ignoresSafeArea() }
        .background(Color.black)
    }
}

enum AppleIIColor {
    static let caseHigh = Color(hex: 0xE9E1CB)
    static let caseMid = Color(hex: 0xDAD0B5)
    static let caseLow = Color(hex: 0xC2B696)
    static let edge = Color(hex: 0x8F8468)
    static let well = Color(hex: 0x15100C)
    static let keyTop = Color(hex: 0x66503F)
    static let keyFace = Color(hex: 0x523F31)
    static let keySide = Color(hex: 0x3B2C21)
    static let legend = Color(hex: 0xF1E8D2)
    static let lamp = Color(hex: 0x7CFF8A)
    static let stripes: [Color] = [0x61BB46, 0xFDB827, 0xF5821F, 0xE03A3E, 0x963D97, 0x009DDC].map { Color(hex: $0) }
}

/// The beige monitor around the picture: a dark tube mask, a lamp and two knobs.
struct AppleIIMonitor<Picture: View>: View {
    @ViewBuilder let picture: Picture

    var body: some View {
        let shell = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(spacing: 0) {
            picture
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(6)
                .background(Color(hex: 0x17140F), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(AppleIIColor.edge.opacity(0.8), lineWidth: 1) }
                .padding(.top, 8)
            HStack(spacing: 10) {
                Circle().fill(AppleIIColor.lamp).frame(width: 6, height: 6).shadow(color: AppleIIColor.lamp, radius: 3)
                Text(verbatim: "MONITOR ][").font(.system(size: 9, weight: .semibold, design: .rounded)).foregroundStyle(AppleIIColor.edge)
                Spacer()
                ForEach(0..<2, id: \.self) { _ in
                    Circle().fill(LinearGradient(colors: [AppleIIColor.caseHigh, AppleIIColor.edge], startPoint: .top, endPoint: .bottom))
                        .frame(width: 13, height: 13)
                        .overlay(alignment: .top) { Capsule().fill(AppleIIColor.keySide.opacity(0.7)).frame(width: 1.5, height: 5) }
                }
            }
            .padding(.horizontal, 22)
            .frame(maxHeight: .infinity)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [AppleIIColor.caseHigh, AppleIIColor.caseMid, AppleIIColor.caseLow],
                                   startPoint: .top, endPoint: .bottom), in: shell)
        .overlay { shell.strokeBorder(.white.opacity(0.35), lineWidth: 1) }
    }
}

/// The computer's case: a lid with vents and a badge, and the keyboard in its well.
struct AppleIICase: View {
    let width: CGFloat
    let height: CGFloat
    let input: ComputerInput
    /// Sideways and over a game: a narrow lid, so the keys get the room.
    var slim = false

    var body: some View {
        let lid: CGFloat = slim ? 28 : min(110, max(40, height * 0.22))
        let front: CGFloat = slim ? 6 : 14
        let deck = min(width - 12, 980)
        let keyHeight = min(58, max(24, (height - lid - front - 16 - AppleIIKeyboard.gap * 4) / 5))
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 12) {
                badge
                vents
                AppleIIResetKey(input: input).frame(width: slim ? 52 : 46, height: slim ? 20 : 26)
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 5)
            .frame(width: deck, height: lid, alignment: .bottom)
            AppleIIKeyboard(input: input, width: deck - 14, keyHeight: keyHeight)
                .padding(.horizontal, 7).padding(.vertical, 8)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AppleIIColor.well.shadow(.inner(color: .black.opacity(0.8), radius: 5, y: 3)))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.28), lineWidth: 0.8).offset(y: 1)
                        }
                }
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height, alignment: .top)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16, style: .continuous)
                .fill(LinearGradient(stops: [.init(color: AppleIIColor.caseHigh, location: 0), .init(color: AppleIIColor.caseMid, location: 0.25),
                                             .init(color: AppleIIColor.caseLow, location: 1)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) { Capsule().fill(.white.opacity(0.5)).frame(height: 1).padding(.horizontal, 14) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("computer.keyboard")
    }

    private var badge: some View {
        HStack(spacing: 6) {
            VStack(spacing: 0) { ForEach(AppleIIColor.stripes.indices, id: \.self) { AppleIIColor.stripes[$0] } }
                .frame(width: slim ? 12 : 15, height: slim ? 12 : 15)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            Text(verbatim: "kestrel ][").font(.system(size: slim ? 11 : 13, weight: .bold, design: .rounded)).foregroundStyle(AppleIIColor.legend)
                .lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 8).frame(height: slim ? 18 : 22)
        .background(Color(hex: 0x4A4339), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .accessibilityHidden(true)
    }

    private var vents: some View {
        HStack(spacing: 5) {
            ForEach(0..<14, id: \.self) { _ in
                Capsule().fill(AppleIIColor.edge.opacity(0.55)).frame(maxWidth: 3).frame(maxWidth: .infinity)
            }
        }
        .frame(height: slim ? 10 : 18)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 2)
        .accessibilityHidden(true)
    }
}

/// The keys. CONTROL and SHIFT stay down after a tap until the next key, so one finger can type a combination, or can be
/// held with another finger. CAPS LOCK locks down, as on the machine, and starts down: early games read capitals only.
/// The two Apple keys are the paddles' buttons too, so they are down only while a finger is on them.
struct AppleIIKeyboard: View {
    static let gap: CGFloat = 2.5

    enum Role { case plain, modifier, lock }

    struct Key: Identifiable {
        let legend: String
        var shifted: String? = nil
        let code: UInt32
        var width: CGFloat = 1
        var role = Role.plain
        var name: String? = nil
        var id: UInt32 { code }
    }

    private struct Finger {
        let since = Date()
        let wasLatched: Bool
        /// Another key was typed while this one was held.
        var used = false
    }

    let input: ComputerInput
    let width: CGFloat
    let keyHeight: CGFloat
    /// Modifiers a tap left down.
    @State private var latched: Set<UInt32> = []
    /// Modifiers under a finger.
    @State private var fingers: [UInt32: Finger] = [:]
    @State private var capsLock = true

    private static func letters(_ text: String) -> [Key] {
        text.map { Key(legend: String($0).uppercased(), code: UInt32($0.asciiValue ?? 0)) }
    }

    private static let digits: [Key] = zip("1234567890-=", "!@#$%^&*()_+").map { pair in
        Key(legend: String(pair.0), shifted: String(pair.1), code: UInt32(pair.0.asciiValue ?? 0))
    }

    static let rows: [[Key]] = [
        [Key(legend: "ESC", code: RetroKey.escape)] + digits + [Key(legend: "DELETE", code: RetroKey.delete, width: 1.5)],
        [Key(legend: "TAB", code: RetroKey.tab, width: 1.5)] + letters("qwertyuiop")
            + [Key(legend: "[", shifted: "{", code: 91), Key(legend: "]", shifted: "}", code: 93), Key(legend: "\\", shifted: "|", code: 92)],
        [Key(legend: "CONTROL", code: RetroKey.leftControl, width: 1.75, role: .modifier)] + letters("asdfghjkl")
            + [Key(legend: ";", shifted: ":", code: 59), Key(legend: "'", shifted: "\"", code: 39),
               Key(legend: "RETURN", code: RetroKey.returnKey, width: 1.75)],
        [Key(legend: "SHIFT", code: RetroKey.leftShift, width: 2.25, role: .modifier)] + letters("zxcvbnm")
            + [Key(legend: ",", shifted: "<", code: 44), Key(legend: ".", shifted: ">", code: 46), Key(legend: "/", shifted: "?", code: 47),
               Key(legend: "SHIFT", code: RetroKey.rightShift, width: 2.25, role: .modifier)],
        [Key(legend: "CAPS\nLOCK", code: RetroKey.capsLock, role: .lock, name: "Caps Lock"), Key(legend: "`", shifted: "~", code: 96),
         Key(legend: "OPEN\nAPPLE", code: RetroKey.leftAlt, width: 1.25, name: "Open Apple"),
         Key(legend: "", code: RetroKey.space, width: 6, name: "Space"),
         Key(legend: "SOLID\nAPPLE", code: RetroKey.rightAlt, width: 1.25, name: "Solid Apple"),
         Key(legend: "←", code: RetroKey.left, name: "Left"), Key(legend: "→", code: RetroKey.right, name: "Right"),
         Key(legend: "↓", code: RetroKey.down, name: "Down"), Key(legend: "↑", code: RetroKey.up, name: "Up")],
    ]

    var body: some View {
        // Every row is 14.5 keys wide; each key's frame holds its share of the gaps, so the rows end level.
        let unit = width / 14.5
        VStack(spacing: Self.gap) {
            ForEach(Self.rows.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(Self.rows[row]) { key in
                        AppleIIKeycap(legend: key.legend, shifted: key.shifted, name: key.name ?? key.legend,
                                      locked: key.role == .lock ? capsLock : latched.contains(key.code)) { down in
                            press(key, down: down)
                        }
                        .frame(width: unit * key.width, height: keyHeight)
                    }
                }
            }
        }
        .frame(width: width)
        .onAppear {
            capsLock = input.capsLock
            KeyClack.shared.start()
        }
        .onDisappear {
            for code in latched.union(fingers.keys) { input.setKey(code, down: false) }
            latched.removeAll()
            fingers.removeAll()
            KeyClack.shared.stop()
        }
    }

    private func press(_ key: Key, down: Bool) {
        KeyClack.shared.play(down: down, key: key.code, wide: key.width >= 1.5)
        if down { PadHaptics.press() } else { PadHaptics.release() }
        switch key.role {
        case .lock:
            input.setKey(key.code, down: down)
            if down { capsLock = input.capsLock }
        case .modifier:
            if down {
                fingers[key.code] = Finger(wasLatched: latched.contains(key.code))
                input.setKey(key.code, down: true)
            } else {
                // A short tap leaves it down for the next key; a second tap, or holding it while typing, lets go.
                let finger = fingers.removeValue(forKey: key.code)
                let tap = finger.map { !$0.used && !$0.wasLatched && Date().timeIntervalSince($0.since) < 0.4 } ?? false
                if tap {
                    latched.insert(key.code)
                } else {
                    latched.remove(key.code)
                    input.setKey(key.code, down: false)
                }
            }
        case .plain:
            // Opening the game menu lets every key go: a modifier still shown down is held again for this key.
            if down { latched.forEach { input.setKey($0, down: true) } }
            input.setKey(key.code, down: down)
            if down {
                for code in Array(fingers.keys) { fingers[code]?.used = true }
            } else if !latched.isEmpty {
                // The modifiers were for this key: let them go just after it, so the core sees them held with it.
                let done = latched.subtracting(fingers.keys)
                latched.removeAll()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    for code in done where !latched.contains(code) && fingers[code] == nil { input.setKey(code, down: false) }
                }
            }
        }
    }
}

/// RESET, apart from the other keys. As on the Apple IIe it only works with CONTROL: the engine restarts the machine.
struct AppleIIResetKey: View {
    let input: ComputerInput

    var body: some View {
        AppleIIKeycap(legend: "RESET", shifted: nil, name: "Reset", locked: false) { down in
            KeyClack.shared.play(down: down, key: RetroKey.end, wide: false)
            if down { PadHaptics.press() } else { PadHaptics.release() }
            if !down || input.isHeld(RetroKey.leftControl) { input.setKey(RetroKey.end, down: down) }
        }
        .accessibilityHint("Press Control first to restart the computer")
    }
}

/// One key under the finger.
struct AppleIIKeycap: View {
    let legend: String
    let shifted: String?
    let name: String
    /// Held down without a finger: a latched modifier, or CAPS LOCK.
    let locked: Bool
    let send: (Bool) -> Void
    /// Resets itself when the system takes the touch away, so a key can't stay stuck.
    @GestureState private var touched = false
    @State private var down = false

    var body: some View {
        AppleIIKeyFace(legend: legend, shifted: shifted, down: down, locked: locked)
        // The touch area closes the gaps between the keys.
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($touched) { _, state, _ in state = true }
                .onChanged { _ in set(true) }
                .onEnded { _ in set(false) }
        )
        .onChange(of: touched) { _, now in if !now { set(false) } }
        .onDisappear { set(false) }
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityAddTraits(locked ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            set(true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { set(false) }
        }
    }

    private func set(_ now: Bool) {
        guard down != now else { return }
        // Down at once; back up on the spring.
        if now { down = true } else { withAnimation(.spring(duration: 0.16, bounce: 0.35)) { down = false } }
        send(now)
    }
}

/// How a key looks: a dished top on a darker skirt. Pressed, the top sinks into the skirt.
struct AppleIIKeyFace: View {
    let legend: String
    let shifted: String?
    let down: Bool
    let locked: Bool

    private static let travel: CGFloat = 3.5

    var body: some View {
        GeometryReader { space in
            let sink = down ? Self.travel : (locked ? Self.travel * 0.65 : 0)
            let top = RoundedRectangle(cornerRadius: 4, style: .continuous)
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(AppleIIColor.keySide)
                    .padding(.top, sink * 0.7)
                top.fill(LinearGradient(colors: [AppleIIColor.keyFace, down ? AppleIIColor.keyFace : AppleIIColor.keyTop],
                                        startPoint: .top, endPoint: .bottom))
                    .overlay { top.strokeBorder(.white.opacity(down ? 0.05 : 0.17), lineWidth: 0.7) }
                    .overlay { label(space.size) }
                    .padding(.horizontal, 1.5).padding(.top, 1).padding(.bottom, Self.travel + 1.5)
                    .offset(y: sink)
            }
            .brightness(down ? -0.05 : 0)
            .overlay(alignment: .topTrailing) {
                if locked { Circle().fill(AppleIIColor.lamp).frame(width: 4, height: 4).padding(4).offset(y: sink) }
            }
            .padding(.horizontal, AppleIIKeyboard.gap / 2)
        }
    }

    private func label(_ size: CGSize) -> some View {
        let small = min(10, max(6, size.height * 0.2))
        let large = min(20, max(10, min(size.height * 0.36, size.width * 0.55)))
        return Group {
            if let shifted {
                VStack(spacing: -1) {
                    Text(verbatim: shifted)
                    Text(verbatim: legend)
                }
                .font(.system(size: large * 0.82, weight: .medium))
            } else if legend.count > 1 {
                Text(verbatim: legend).font(.system(size: small, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2)
            } else {
                Text(verbatim: legend).font(.system(size: large, weight: .medium))
            }
        }
        .minimumScaleFactor(0.5)
        .foregroundStyle(AppleIIColor.legend)
        .padding(.horizontal, 1)
    }
}
