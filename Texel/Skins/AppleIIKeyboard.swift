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
        let deck = max(200, size.height - top - monitor)
        return VStack(spacing: 0) {
            Color.black.frame(height: top)
            AppleIIMonitor { picture(CGSize(width: wide, height: high)).frame(width: wide, height: high) }
                .frame(width: size.width - 8, height: monitor)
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
    static let keyTop = Color(hex: 0x6B5646)
    static let keyFace = Color(hex: 0x4F3F33)
    static let keySide = Color(hex: 0x3B2C21)
    /// A keycap's four slopes, lit from above and the left.
    static let slopeTop = Color(hex: 0x8A7462)
    static let slopeLeft = Color(hex: 0x66523F)
    static let slopeRight = Color(hex: 0x35281F)
    static let slopeFront = Color(hex: 0x3F3026)
    static let slopeFoot = Color(hex: 0x221912)
    static let legend = Color(hex: 0xF1E8D2)
    static let lamp = Color(hex: 0x7CFF8A)
    static let stripes: [Color] = [0x61BB46, 0xFDB827, 0xF5821F, 0xE03A3E, 0x963D97, 0x009DDC].map { Color(hex: $0) }
}

/// The fine grain of moulded plastic: a small tile of light and dark specks, made once.
enum AppleIIGrain {
    static let tile: Image = {
        let side = 128
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        var seed: UInt32 = 0x2A2A2A
        for pixel in 0..<(side * side) {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let speck = Int(seed >> 24) - 128
            let alpha = UInt8(min(255, abs(speck) / 3))
            // Premultiplied: white specks carry their alpha in the colour, black ones stay 0.
            let value = speck > 0 ? alpha : 0
            bytes[pixel * 4] = value
            bytes[pixel * 4 + 1] = value
            bytes[pixel * 4 + 2] = value
            bytes[pixel * 4 + 3] = alpha
        }
        guard let data = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return Image(decorative: "") }
        return Image(decorative: image, scale: 2)
    }()

    static func paint(_ strength: Double) -> some View {
        Rectangle().fill(ImagePaint(image: tile)).opacity(strength).allowsHitTesting(false).accessibilityHidden(true)
    }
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
        .background { shell.fill(.black) }
        .overlay {
            shell.strokeBorder(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.1), .black.opacity(0.35)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
        }
    }
}

/// Where things on the computer's deck land on the screen for someone sitting at it: the far rows are smaller and closer
/// together, and whatever stands up from the deck leans away from the middle.
struct AppleIIPerspective {
    static let units: CGFloat = 14.5
    static let rows: CGFloat = 5
    let width: CGFloat
    let height: CGFloat

    /// How fast things shrink with distance. Less on a wide, low keyboard, whose ends would slant too much.
    var tilt: CGFloat { min(0.17, height / max(1, width) * 0.5) }

    /// `column` in key widths from the left, `row` in rows from the far edge, `lift` in points above the deck.
    func point(_ column: CGFloat, _ row: CGFloat, lift: CGFloat = 0) -> CGPoint {
        let depth = 1 - row / Self.rows
        let scale = 1 / (1 + tilt * depth)
        return CGPoint(x: width / 2 + (column / Self.units - 0.5) * width * scale * (1 + lift * 0.9 / width),
                       y: height - height * depth * (1 + tilt) * scale - lift * scale)
    }

    /// Size at a height on the screen, measured up from the near edge of the keys, against the size there.
    func scale(above y: CGFloat) -> CGFloat { max(0.3, 1 - y * tilt / (height * (1 + tilt))) }

    /// Corners from the far left, clockwise.
    func quad(_ left: CGFloat, _ right: CGFloat, _ far: CGFloat, _ near: CGFloat, lift: CGFloat = 0) -> [CGPoint] {
        [point(left, far, lift: lift), point(right, far, lift: lift), point(right, near, lift: lift), point(left, near, lift: lift)]
    }

    func mould(column: CGFloat, span: CGFloat, row: CGFloat) -> AppleIIMould {
        let pitch = height / Self.rows
        let lift = min(10, pitch * 0.17)
        let side = min(0.13, 5 / (width / Self.units))
        let gap = 0.9 / (width / Self.units)
        return AppleIIMould(base: quad(column + gap, column + span - gap, row + 0.02, row + 0.98),
                            top: quad(column + side, column + span - side, row + 0.1, row + 0.86, lift: lift),
                            cell: quad(column, column + span, row, row + 1, lift: lift * 0.5), travel: lift * 0.6)
    }
}

/// One key's outline on the screen: its foot, its top and the area that answers to a finger.
struct AppleIIMould {
    static let margin: CGFloat = 5
    let origin: CGPoint
    let size: CGSize
    let base: [CGPoint]
    let top: [CGPoint]
    let cell: [CGPoint]
    let travel: CGFloat

    init(base: [CGPoint], top: [CGPoint], cell: [CGPoint], travel: CGFloat) {
        let all = base + top + cell
        let left = all.map(\.x).min()! - Self.margin, right = all.map(\.x).max()! + Self.margin
        let far = all.map(\.y).min()! - Self.margin, near = all.map(\.y).max()! + Self.margin
        func local(_ points: [CGPoint]) -> [CGPoint] { points.map { CGPoint(x: $0.x - left, y: $0.y - far) } }
        origin = CGPoint(x: left, y: far)
        size = CGSize(width: right - left, height: near - far)
        self.base = local(base)
        self.top = local(top)
        self.cell = local(cell)
        self.travel = travel
    }

    /// A key on its own, in the middle of the view.
    static func single(_ size: CGSize) -> AppleIIMould {
        AppleIIPerspective(width: size.width * AppleIIPerspective.units, height: size.height * AppleIIPerspective.rows)
            .mould(column: 6.75, span: 1, row: 3)
    }

    /// The top as an upright rectangle around its middle, for the legend.
    var face: CGRect {
        let wide = min(top[1].x - top[0].x, top[2].x - top[3].x), high = top[3].y - top[0].y
        let middle = CGPoint(x: top.map(\.x).reduce(0, +) / 4, y: top.map(\.y).reduce(0, +) / 4)
        return CGRect(x: middle.x - wide / 2, y: middle.y - high / 2, width: max(1, wide), height: max(1, high))
    }

    /// How far the far edge of the top is shifted sideways, for each point of height.
    var lean: CGFloat { (top[0].x + top[1].x - top[2].x - top[3].x) / 2 / max(1, top[3].y - top[0].y) }

    static func rounded(_ corners: [CGPoint], _ radius: CGFloat) -> Path {
        Path { path in
            let first = corners[0], last = corners[corners.count - 1]
            path.move(to: CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2))
            for index in corners.indices {
                path.addArc(tangent1End: corners[index], tangent2End: corners[(index + 1) % corners.count], radius: radius)
            }
            path.closeSubpath()
        }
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
        let foot: CGFloat = slim ? 7 : 22
        let deck = min(width - 12, 980)
        let shortLid: CGFloat = slim ? 30 : min(110, max(44, height * 0.22))
        // Five rows, and about half a row for the opening's far and near edges.
        let room = (height - shortLid - foot - 14) / 5.55
        // Keys keep a real key's proportions where there is height to spare; the lid takes most of the rest.
        let keyHeight = min(60, max(24, room), max(30, (deck - 14) / 14.5 * 1.6))
        let lid = shortLid + (slim ? 0 : max(0, room - keyHeight) * 5 * 0.7)
        let view = AppleIIPerspective(width: deck - 14, height: keyHeight * 5)
        // From the lid's parts down to the far row of keys: room for the opening's far edge.
        let rise = max(12, 4 - view.point(0, Self.farEdge).y)
        let near = height - lid - rise - view.height
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 12) {
                badge.transformEffect(CGAffineTransform(a: 1, b: 0, c: slim ? -0.2 : -0.1, d: 1, tx: slim ? 3.6 : 2.2, ty: 0))
                vents
                AppleIIResetKey(input: input).frame(width: slim ? 54 : 48, height: slim ? 22 : 28)
            }
            .padding(.bottom, 4)
            .frame(width: deck * view.scale(above: view.height + rise) - 6, height: lid, alignment: .bottom)
            AppleIIKeyboard(input: input, width: view.width, keyHeight: keyHeight)
                .padding(.top, rise)
                .background { well(view).offset(y: rise) }
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height, alignment: .top)
        .background { shell(view, near: near, foot: foot) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("computer.keyboard")
    }

    private static let farEdge: CGFloat = -0.34

    /// The opening the keys stand in, with a lip: its far edge is in shade and its near edge catches the light.
    private func well(_ view: AppleIIPerspective) -> some View {
        let hole = AppleIIMould.rounded(view.quad(-0.22, AppleIIPerspective.units + 0.22, Self.farEdge, AppleIIPerspective.rows + 0.16), 8)
        return ZStack {
            hole.stroke(LinearGradient(colors: [AppleIIColor.edge, AppleIIColor.caseMid, AppleIIColor.caseHigh],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 5)
            hole.fill(AppleIIColor.well.shadow(.inner(color: .black, radius: 6, y: 5)))
        }
    }

    /// The case itself, widening towards you, with its upright front edge at the bottom.
    private func shell(_ view: AppleIIPerspective, near: CGFloat, foot: CGFloat) -> some View {
        let far = view.scale(above: height - near), close = view.scale(above: -near)
        let top = (slim ? width : width - 8) / 2, bottom = top * close / far
        let outline = AppleIIMould.rounded([CGPoint(x: width / 2 - top, y: 0), CGPoint(x: width / 2 + top, y: 0),
                                            CGPoint(x: width / 2 + bottom, y: height + 20), CGPoint(x: width / 2 - bottom, y: height + 20)], 14)
        return ZStack(alignment: .bottom) {
            LinearGradient(stops: [.init(color: AppleIIColor.caseMid, location: 0), .init(color: AppleIIColor.caseHigh, location: 0.35),
                                   .init(color: AppleIIColor.caseMid, location: 1)], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [AppleIIColor.caseLow, AppleIIColor.edge], startPoint: .top, endPoint: .bottom)
                .frame(height: foot)
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.white.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom).frame(height: 4)
                }
            AppleIIGrain.paint(0.35)
        }
        .overlay(alignment: .top) {
            if slim {
                LinearGradient(colors: [.white.opacity(0.65), .clear], startPoint: .top, endPoint: .bottom).frame(height: 3)
            } else {
                // The monitor's shadow.
                LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.12), .clear], startPoint: .top, endPoint: .bottom).frame(height: 26)
            }
        }
        .frame(width: width, height: height)
        .clipShape(outline)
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
        .background {
            let plate = RoundedRectangle(cornerRadius: 3, style: .continuous)
            plate.fill(LinearGradient(colors: [Color(hex: 0x5A5247), Color(hex: 0x3A342B)], startPoint: .top, endPoint: .bottom))
                .overlay { plate.strokeBorder(.white.opacity(0.2), lineWidth: 0.7) }
                .shadow(color: .black.opacity(0.45), radius: 1.2, y: 1)
        }
        .accessibilityHidden(true)
    }

    private var vents: some View {
        HStack(spacing: 5) {
            ForEach(0..<14, id: \.self) { slot in
                Capsule().fill(Color(hex: 0x2B251B).shadow(.inner(color: .black, radius: 1, y: 1)))
                    .background { Capsule().fill(.white.opacity(0.7)).offset(x: 0.7, y: 0.8) }
                    .frame(maxWidth: 3)
                    .rotationEffect(.degrees(Double(6 - slot) * (slim ? 1.5 : 0.6)))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: slim ? 10 : 18)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 2)
        .accessibilityHidden(true)
    }
}

/// Key positions set from outside instead of by fingers, for the preview film (Tools/film_apple_keyboard.sh).
struct AppleIIDemo: Equatable {
    var depths: [UInt32: CGFloat] = [:]
    var lit: Set<UInt32> = []
}

private struct AppleIIDemoKey: EnvironmentKey {
    static let defaultValue: AppleIIDemo? = nil
}

extension EnvironmentValues {
    var appleIIDemo: AppleIIDemo? {
        get { self[AppleIIDemoKey.self] }
        set { self[AppleIIDemoKey.self] = newValue }
    }
}

/// The keys. CONTROL and SHIFT stay down after a tap until the next key, so one finger can type a combination, or can be
/// held with another finger. CAPS LOCK locks down, as on the machine, and starts down: early games read capitals only.
/// The two Apple keys are the paddles' buttons too, so they are down only while a finger is on them.
struct AppleIIKeyboard: View {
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
    @Environment(\.appleIIDemo) private var demo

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
        // Every row is 14.5 keys wide. A nearer key covers the one behind it, and in a row the key closer to the middle
        // covers the one beyond it.
        let view = AppleIIPerspective(width: width, height: keyHeight * AppleIIPerspective.rows)
        ZStack(alignment: .topLeading) {
            ForEach(Self.rows.indices, id: \.self) { row in
                ForEach(Self.rows[row].indices, id: \.self) { index in
                    let key = Self.rows[row][index]
                    let column = Self.rows[row][..<index].reduce(0) { $0 + $1.width }
                    let mould = view.mould(column: column, span: key.width, row: CGFloat(row))
                    AppleIIKeycap(legend: key.legend, shifted: key.shifted, name: key.name ?? key.legend,
                                  locked: demo?.lit.contains(key.code) ?? (key.role == .lock ? capsLock : latched.contains(key.code)),
                                  mould: mould, pose: demo.map { $0.depths[key.code] ?? 0 }) { down in
                        press(key, down: down)
                    }
                    .offset(x: mould.origin.x, y: mould.origin.y)
                    .zIndex(Double(row) * 20 - abs(Double(column + key.width / 2 - AppleIIPerspective.units / 2)))
                }
            }
        }
        .frame(width: width, height: view.height, alignment: .topLeading)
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
        GeometryReader { space in
            let mould = AppleIIMould.single(space.size)
            AppleIIKeycap(legend: "RESET", shifted: nil, name: "Reset", locked: false, mould: mould) { down in
                KeyClack.shared.play(down: down, key: RetroKey.end, wide: false)
                if down { PadHaptics.press() } else { PadHaptics.release() }
                if !down || input.isHeld(RetroKey.leftControl) { input.setKey(RetroKey.end, down: down) }
            }
            .position(x: space.size.width / 2, y: space.size.height / 2)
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
    let mould: AppleIIMould
    /// How far down, when something else than a finger decides.
    var pose: CGFloat? = nil
    let send: (Bool) -> Void
    /// Resets itself when the system takes the touch away, so a key can't stay stuck.
    @GestureState private var touched = false
    @State private var down = false

    /// Seconds a key takes to go down. It counts as pressed from the first moment.
    static let strike = 0.04
    private static let spring = Animation.spring(duration: 0.16, bounce: 0.35)

    var body: some View {
        AppleIIKeyFace(legend: legend, shifted: shifted, depth: pose ?? (down ? 1 : (locked ? 0.7 : 0)), locked: locked, mould: mould)
        .animation(Self.spring, value: locked)
        // The touch areas meet, so there are no gaps between the keys.
        .contentShape(Path { $0.addLines(mould.cell); $0.closeSubpath() })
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
        withAnimation(now ? .easeOut(duration: Self.strike) : Self.spring) { down = now }
        send(now)
    }
}

/// How a key looks: a moulded plastic cap with sloping sides and a dished top, seen from where you sit.
/// Pressed, the whole cap goes down and its shadow closes up.
struct AppleIIKeyFace: View {
    let legend: String
    let shifted: String?
    /// From 0, up, to 1, all the way down.
    let depth: CGFloat
    let locked: Bool
    let mould: AppleIIMould

    var body: some View {
        let face = mould.face
        ZStack(alignment: .topLeading) {
            AppleIIMould.rounded(mould.base, 3).fill(.black.opacity(0.85)).offset(y: 2.5).blur(radius: 1.2)
            ZStack(alignment: .topLeading) {
                Canvas { [mould, legend] context, _ in Self.draw(&context, mould, bar: legend.isEmpty) }
                label(face.size)
                    .frame(width: face.width, height: face.height)
                    .transformEffect(CGAffineTransform(a: 1, b: 0, c: -mould.lean, d: 1, tx: mould.lean * face.height / 2, ty: 0))
                    .offset(x: face.minX, y: face.minY)
                if locked {
                    Circle().fill(AppleIIColor.lamp).frame(width: 3.5, height: 3.5)
                        .shadow(color: AppleIIColor.lamp, radius: 2)
                        .offset(x: mould.top[1].x - 7, y: mould.top[1].y + 2.5)
                }
            }
            .brightness(-0.07 * depth)
            .scaleEffect(1 - 0.02 * depth)
            .offset(y: mould.travel * depth)
        }
        .frame(width: mould.size.width, height: mould.size.height, alignment: .topLeading)
    }

    private static func draw(_ context: inout GraphicsContext, _ mould: AppleIIMould, bar: Bool) {
        let (base, corners) = (mould.base, mould.top)
        let face = mould.face
        let round = min(6, min(face.width, face.height) * 0.22)
        let top = AppleIIMould.rounded(corners, round)
        let middle = CGPoint(x: face.midX, y: face.midY)
        /// Corners moved towards the middle of the key.
        func shrunk(_ points: [CGPoint], _ by: CGFloat) -> [CGPoint] {
            points.map { CGPoint(x: $0.x + ($0.x < middle.x ? by : -by), y: $0.y + ($0.y < middle.y ? by : -by)) }
        }
        func shape(_ points: [CGPoint]) -> Path {
            Path { $0.addLines(points); $0.closeSubpath() }
        }
        let inner = shrunk(corners, min(round, face.width / 3))

        context.drawLayer { cap in
            // The cap's outline, its corners rounded by the stroke.
            cap.clipToLayer { mask in
                let soft = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
                let (foot, head) = (shrunk(base, 2.5), shrunk(corners, 2.5))
                for path in [shape(foot), shape(head), shape([head[0], head[3], foot[3], foot[0]]),
                             shape([head[1], head[2], foot[2], foot[1]]), shape([head[3], head[2], foot[2], foot[3]])] {
                    mask.fill(path, with: .color(.white))
                    mask.stroke(path, with: .color(.white), style: soft)
                }
            }
            let everywhere = Path(CGRect(origin: .zero, size: mould.size))
            cap.fill(everywhere, with: .color(AppleIIColor.slopeFront))
            cap.drawLayer { layer in
                layer.addFilter(.blur(radius: 0.6))
                layer.fill(shape([base[0], inner[0], inner[1], base[1]]), with: .color(AppleIIColor.slopeTop))
                layer.fill(shape([base[0], inner[0], inner[3], base[3]]),
                           with: .linearGradient(Gradient(colors: [AppleIIColor.slopeLeft, AppleIIColor.slopeFront]), startPoint: base[0], endPoint: base[3]))
                layer.fill(shape([base[1], inner[1], inner[2], base[2]]),
                           with: .linearGradient(Gradient(colors: [AppleIIColor.slopeFront, AppleIIColor.slopeRight]), startPoint: base[1], endPoint: base[2]))
                layer.fill(shape([base[3], inner[3], inner[2], base[2]]),
                           with: .linearGradient(Gradient(colors: [AppleIIColor.slopeFront, AppleIIColor.slopeFoot]),
                                                 startPoint: CGPoint(x: 0, y: corners[3].y), endPoint: CGPoint(x: 0, y: base[3].y)))
            }

            // The top: hollow on a key, so the far wall is in shade and the near one lit; the space bar is rounded instead.
            let shades = [AppleIIColor.keyFace, Color(hex: 0x5B493B), AppleIIColor.keyTop]
            cap.fill(top, with: .linearGradient(Gradient(colors: bar ? shades.reversed() : shades),
                                                startPoint: CGPoint(x: middle.x, y: face.minY), endPoint: CGPoint(x: middle.x, y: face.maxY)))
            cap.drawLayer { layer in
                layer.clip(to: top)
                if !bar {
                    let wall = min(12, face.width * 0.36)
                    layer.fill(top, with: .linearGradient(Gradient(colors: [.black.opacity(0.3), .clear]),
                                                          startPoint: CGPoint(x: face.minX, y: 0), endPoint: CGPoint(x: face.minX + wall, y: 0)))
                    layer.fill(top, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.13)]),
                                                          startPoint: CGPoint(x: face.maxX - wall, y: 0), endPoint: CGPoint(x: face.maxX, y: 0)))
                    // The soft shine of a ceiling light in the hollow.
                    let shine = CGPoint(x: face.minX + face.width * 0.6, y: face.minY + face.height * 0.74)
                    layer.fill(top, with: .radialGradient(Gradient(colors: [.white.opacity(0.14), .clear]), center: shine,
                                                          startRadius: 0, endRadius: max(8, min(face.width, face.height) * 0.6)))
                } else {
                    let line = CGRect(x: face.minX, y: face.minY + face.height * 0.14, width: face.width, height: face.height * 0.2)
                    layer.addFilter(.blur(radius: 2))
                    layer.fill(Path(line), with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.22), .white.opacity(0.1), .clear]),
                                                                 startPoint: CGPoint(x: face.minX, y: 0), endPoint: CGPoint(x: face.maxX, y: 0)))
                }
            }
            // The rim, worn smooth, catches the light at the front.
            cap.stroke(top, with: .linearGradient(Gradient(colors: [.white.opacity(0.08), .white.opacity(0.03), .white.opacity(0.25)]),
                                                  startPoint: CGPoint(x: 0, y: face.minY), endPoint: CGPoint(x: 0, y: face.maxY)), lineWidth: 0.7)
            cap.opacity = 0.4
            cap.fill(everywhere, with: .tiledImage(AppleIIGrain.tile))
        }
    }

    /// Cream letters moulded into the cap.
    private func label(_ size: CGSize) -> some View {
        // Words stay clear of the rim on a phone's narrow keys.
        let longest = legend.split(separator: "\n").map(\.count).max() ?? 1
        let small = min(10, max(4.5, size.height * 0.24), max(4.5, size.width * 0.88 / (CGFloat(longest) * 0.7)))
        let large = min(20, max(10, min(size.height * 0.46, size.width * 0.74)))
        return Group {
            if let shifted {
                VStack(spacing: 0) {
                    Text(verbatim: shifted)
                    Text(verbatim: legend)
                }
                .font(.custom("HelveticaNeue-Medium", fixedSize: min(large * 0.82, size.height * 0.35)))
            } else if legend.count > 1 {
                Text(verbatim: legend).font(.custom("HelveticaNeue-Medium", fixedSize: small)).multilineTextAlignment(.center)
                    .lineLimit(legend.contains("\n") ? 2 : 1)
            } else {
                Text(verbatim: legend).font(.custom("HelveticaNeue-Medium", fixedSize: large))
            }
        }
        .minimumScaleFactor(0.5)
        .foregroundStyle(AppleIIColor.legend)
        .shadow(color: .black.opacity(0.35), radius: 0.4, y: 0.5)
    }
}
