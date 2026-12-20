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

    /// How thick the monitor's parts are.
    var frame: AppleIITube {
        if !landscape { return AppleIITube(roof: 12, rim: 9, chin: 25, wall: 10, margin: size.width > 600 ? 14 : 7, strip: 0) }
        return size.height > 600 ? AppleIITube(roof: 10, rim: 10, chin: 10, wall: 11, margin: size.height > 900 ? 17 : 12, strip: 46)
            : AppleIITube(roof: 5, rim: 5, chin: 5, wall: 6, margin: 5, strip: 34)
    }
    private var deck: CGFloat { min(340, max(176, size.height * 0.49)) } // Sideways.

    /// The game's picture inside the monitor.
    var pictureSize: CGSize {
        if landscape {
            let high = size.height - deck - frame.around.height - 4
            let wide = min(size.width - frame.around.width, high * shape)
            return CGSize(width: wide, height: high)
        }
        let wide = size.width - 8 - frame.around.width
        return CGSize(width: wide, height: min(wide / shape, size.height * 0.42))
    }

    private var screen: some View {
        let inside = pictureSize
        return AppleIIMonitor(tube: frame, inside: inside) {
            picture(inside).frame(width: inside.width, height: inside.height).environment(\.appleIIGlass, true)
        }
    }

    private var upright: some View {
        let top: CGFloat = 54 // The buttons at the top of the screen.
        let monitor = pictureSize.height + frame.around.height
        return VStack(spacing: 0) {
            Color.black.frame(height: top)
            screen.zIndex(1)
            AppleIICase(width: size.width, height: max(200, size.height - top - monitor), input: input)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(alignment: .bottom) { AppleIIColor.edge.frame(height: 40).ignoresSafeArea() }
        .background(Color.black)
    }

    /// Sideways the picture stays clear of the keys, since an Apple II game types at the bottom of its screen.
    private var sideways: some View {
        VStack(spacing: 0) {
            screen.padding(.top, 4).zIndex(1)
            AppleIICase(width: size.width, height: deck, input: input, slim: true)
        }
        .frame(width: size.width, height: size.height)
        .background(alignment: .bottom) { AppleIIColor.edge.frame(height: 40).ignoresSafeArea() }
        .background(Color.black)
    }
}

private struct AppleIIGlassKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The game's picture is behind the monitor's curved glass, so it's drawn bent to match (`ScreenEffect.curvedGlass`).
    var appleIIGlass: Bool {
        get { self[AppleIIGlassKey.self] }
        set { self[AppleIIGlassKey.self] = newValue }
    }
}

enum AppleIIColor {
    static let caseHigh = Color(hex: 0xE9E1CB)
    static let caseMid = Color(hex: 0xDAD0B5)
    static let caseLow = Color(hex: 0xC2B696)
    static let edge = Color(hex: 0x8F8468)
    /// The set-back frame around the tube: its walls by how they face the light.
    static let wallTop = Color(hex: 0x5F5646)
    static let wallLeft = Color(hex: 0x8B7F69)
    static let wallRight = Color(hex: 0x776C58)
    static let wallBottom = Color(hex: 0xC3B69C)
    static let mask = Color(hex: 0xA5987F)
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

/// A picture tube's shape and the thickness of the monitor's parts around it.
struct AppleIITube: Equatable {
    /// The monitor's top seen from above, its front's rim, the wider rim under the tube, the walls going in, the black
    /// border around the picture, and the panel beside the tube.
    let roof, rim, chin, wall, margin, strip: CGFloat

    /// Looking from a little above, the lower wall shows more than the upper one.
    var wallAbove: CGFloat { wall * 0.6 }
    var wallBelow: CGFloat { wall * 1.3 }
    var around: CGSize {
        CGSize(width: 2 * (rim + wall + margin) + strip, height: roof + rim + chin + wallAbove + wallBelow + 2 * margin)
    }

    /// How far the sides bulge. The same numbers bend the picture (kTubeWarpX and kTubeWarpY in ScreenEffects.metal).
    static let bend = CGSize(width: 0.06, height: 0.08)

    /// Where a point of the flat picture is seen on the curved glass. Both from -1 to 1 across it.
    static func seen(_ point: CGPoint) -> CGPoint {
        var out = point
        for _ in 0..<6 {
            out = CGPoint(x: point.x / (1 + out.y * out.y * bend.width), y: point.y / (1 + out.x * out.x * bend.height))
        }
        return out
    }

    /// The glass's outline: a rounded rectangle, bulging like the picture on it. The corners are tight enough to show the
    /// picture's own corners, where a game may have text.
    static func outline(_ rect: CGRect) -> Path {
        if let last, last.rect == rect { return last.path }
        let corner = 0.075 * min(rect.width, rect.height)
        let flat = Path(roundedRect: CGRect(x: 0, y: 0, width: rect.width, height: rect.height), cornerRadius: corner, style: .continuous)
        let path = Path { path in
            let steps = 240
            for step in 0..<steps {
                // A point on the flat outline, then where it is seen.
                let share = CGFloat(step) / CGFloat(steps)
                guard let spot = flat.trimmedPath(from: share, to: min(1, share + 0.002)).currentPoint else { continue }
                let at = seen(CGPoint(x: spot.x / rect.width * 2 - 1, y: spot.y / rect.height * 2 - 1))
                let place = CGPoint(x: rect.midX + at.x * rect.width / 2, y: rect.midY + at.y * rect.height / 2)
                if path.isEmpty { path.move(to: place) } else { path.addLine(to: place) }
            }
            path.closeSubpath()
        }
        last = (rect, path)
        return path
    }

    /// Working the outline out takes a while, and the same one is asked for again and again. Main thread only.
    private static var last: (rect: CGRect, path: Path)?
}

extension View {
    /// Draws the view once into a picture of its own. The game behind or above it changes 60 times a second, and the many
    /// shades, blurs and grains of the plastic would be put together again each time.
    @ViewBuilder func drawnOnce() -> some View {
        #if canImport(UIKit)
        drawingGroup()
        #else
        self
        #endif
    }
}

/// The beige monitor: the top of its box, a front with a deep set-back frame, and a tube with curved glass over the game.
/// The game's picture lies under the front, which has a hole the shape of the glass: nothing has to be cut out of it.
struct AppleIIMonitor<Picture: View>: View {
    let tube: AppleIITube
    let inside: CGSize
    @ViewBuilder let picture: Picture

    var body: some View {
        let back = AppleIIMonitorFront(tube: tube, inside: inside).back
        ZStack(alignment: .topLeading) {
            Color.black.frame(width: back.width, height: back.height).offset(x: back.minX, y: back.minY)
            picture.offset(x: back.minX + tube.margin, y: back.minY + tube.margin)
            AppleIIMonitorFront(tube: tube, inside: inside).equatable().drawnOnce().allowsHitTesting(false)
        }
        .frame(width: inside.width + tube.around.width, height: inside.height + tube.around.height, alignment: .topLeading)
    }
}

/// Everything of the monitor but the game.
struct AppleIIMonitorFront: View, Equatable {
    let tube: AppleIITube
    let inside: CGSize

    private var size: CGSize { CGSize(width: inside.width + tube.around.width, height: inside.height + tube.around.height) }
    private var front: CGRect { CGRect(x: 0, y: tube.roof, width: size.width, height: size.height - tube.roof) }
    private var opening: CGRect {
        CGRect(x: tube.rim, y: front.minY + tube.rim, width: front.width - tube.rim * 2 - tube.strip, height: front.height - tube.rim - tube.chin)
    }
    /// The space the glass takes.
    var back: CGRect {
        CGRect(x: opening.minX + tube.wall, y: opening.minY + tube.wallAbove, width: opening.width - tube.wall * 2,
               height: opening.height - tube.wallAbove - tube.wallBelow)
    }

    var body: some View {
        let glass = AppleIITube.outline(back)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                box(size, front: front)
                recess(opening, back: back, glass: glass)
                glass.fill(.black).blendMode(.destinationOut)
            }
            .compositingGroup()
            shine(back, glass: glass)
            trim(front, opening: opening)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func box(_ size: CGSize, front: CGRect) -> some View {
        let roof = AppleIIMould.rounded([CGPoint(x: size.width * 0.075, y: 0), CGPoint(x: size.width * 0.925, y: 0),
                                         CGPoint(x: size.width - 2, y: front.minY + 6), CGPoint(x: 2, y: front.minY + 6)], 2)
        let face = AppleIIMould.rounded([CGPoint(x: 0, y: front.minY), CGPoint(x: size.width, y: front.minY),
                                         CGPoint(x: size.width - 4, y: front.maxY), CGPoint(x: 4, y: front.maxY)], 7)
        return ZStack {
            roof.fill(LinearGradient(colors: [Color(hex: 0x6F6550), Color(hex: 0xA3977C)], startPoint: .top,
                                     endPoint: UnitPoint(x: 0.5, y: front.minY / size.height)))
            face.fill(LinearGradient(colors: [AppleIIColor.caseHigh, AppleIIColor.caseHigh, AppleIIColor.caseMid],
                                     startPoint: .top, endPoint: .bottom))
            AppleIIGrain.paint(0.3).clipShape(face)
            face.stroke(LinearGradient(colors: [.white.opacity(0.9), .white.opacity(0.15), .black.opacity(0.3)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
    }

    private func recess(_ opening: CGRect, back: CGRect, glass: Path) -> some View {
        Canvas { context, _ in
            func quad(_ points: [CGPoint]) -> Path { Path { $0.addLines(points); $0.closeSubpath() } }
            let (a, b) = (CGPoint(x: opening.minX, y: opening.minY), CGPoint(x: opening.maxX, y: opening.minY))
            let (c, d) = (CGPoint(x: opening.maxX, y: opening.maxY), CGPoint(x: opening.minX, y: opening.maxY))
            let (e, f) = (CGPoint(x: back.minX, y: back.minY), CGPoint(x: back.maxX, y: back.minY))
            let (g, h) = (CGPoint(x: back.maxX, y: back.maxY), CGPoint(x: back.minX, y: back.maxY))
            // The gap between the front and the frame, then the frame's four walls.
            let edge = Path(roundedRect: opening, cornerRadius: 4, style: .continuous)
            context.stroke(Path(roundedRect: opening.insetBy(dx: -0.8, dy: -0.8), cornerRadius: 5, style: .continuous),
                           with: .color(.white.opacity(0.7)), lineWidth: 1)
            context.drawLayer { layer in
                layer.clip(to: edge)
                layer.fill(edge, with: .color(AppleIIColor.mask))
                layer.drawLayer { walls in
                    walls.addFilter(.blur(radius: 0.4))
                    walls.fill(quad([a, e, h, d]), with: .linearGradient(Gradient(colors: [AppleIIColor.wallTop, AppleIIColor.wallLeft]), startPoint: a, endPoint: d))
                    walls.fill(quad([b, f, g, c]), with: .linearGradient(Gradient(colors: [AppleIIColor.wallTop, AppleIIColor.wallRight]), startPoint: b, endPoint: c))
                    walls.fill(quad([d, h, g, c]), with: .linearGradient(Gradient(colors: [AppleIIColor.mask, AppleIIColor.wallBottom]),
                                                                         startPoint: h, endPoint: CGPoint(x: h.x, y: d.y)))
                    walls.fill(quad([a, e, f, b]), with: .color(AppleIIColor.wallTop))
                }
                // The front's shadow falls into the frame from above.
                layer.fill(edge, with: .linearGradient(Gradient(colors: [.black.opacity(0.45), .clear]), startPoint: a,
                                                       endPoint: CGPoint(x: a.x, y: a.y + tube.wall * 2.4)))
                layer.opacity = 0.35
                layer.fill(edge, with: .tiledImage(AppleIIGrain.tile))
            }
            context.stroke(edge, with: .color(Color(hex: 0x3A3225)), lineWidth: 1.2)
            // The tube's rubber edge, and the dark glass.
            context.stroke(glass, with: .color(.white.opacity(0.25)), lineWidth: 5)
            context.stroke(glass, with: .color(Color(hex: 0x16130E)), lineWidth: 3.6)
        }
    }

    /// The room in the glass: a window's soft light, and darker edges where the glass turns away.
    private func shine(_ back: CGRect, glass: Path) -> some View {
        Canvas { context, _ in
            context.clip(to: glass)
            let middle = CGPoint(x: back.midX, y: back.midY)
            let reach = hypot(back.width, back.height) / 2
            context.fill(glass, with: .radialGradient(Gradient(stops: [.init(color: .clear, location: 0.72), .init(color: .black.opacity(0.4), location: 1)]),
                                                      center: middle, startRadius: 0, endRadius: reach))
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: back.height * 0.07))
                let (w, h) = (back.width, back.height)
                let window = Path { path in
                    path.move(to: CGPoint(x: back.minX + w * 0.1, y: back.minY + h * 0.06))
                    path.addQuadCurve(to: CGPoint(x: back.minX + w * 0.5, y: back.minY + h * 0.03),
                                      control: CGPoint(x: back.minX + w * 0.3, y: back.minY + h * 0.01))
                    path.addQuadCurve(to: CGPoint(x: back.minX + w * 0.28, y: back.minY + h * 0.62),
                                      control: CGPoint(x: back.minX + w * 0.42, y: back.minY + h * 0.36))
                    path.addQuadCurve(to: CGPoint(x: back.minX + w * 0.08, y: back.minY + h * 0.68),
                                      control: CGPoint(x: back.minX + w * 0.18, y: back.minY + h * 0.67))
                    path.closeSubpath()
                }
                layer.fill(window, with: .linearGradient(Gradient(colors: [Color(hex: 0xC9E0E4).opacity(0.2), Color(hex: 0xC9E0E4).opacity(0.03)]),
                                                         startPoint: CGPoint(x: back.minX, y: back.minY), endPoint: CGPoint(x: back.minX + w * 0.3, y: back.minY + h * 0.7)))
                let low = Path(ellipseIn: CGRect(x: back.minX + w * 0.45, y: back.maxY - h * 0.1, width: w * 0.5, height: h * 0.1))
                layer.fill(low, with: .color(Color(hex: 0xE9DFC4).opacity(0.1)))
            }
            // The glass's turned edge catches a thin line of light.
            context.stroke(glass, with: .linearGradient(Gradient(colors: [.white.opacity(0.3), .clear, .white.opacity(0.12)]),
                                                        startPoint: CGPoint(x: back.minX, y: back.minY), endPoint: CGPoint(x: back.maxX, y: back.maxY)), lineWidth: 1.6)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The lamp, name and knobs: under the tube, or on the panel beside it.
    private func trim(_ front: CGRect, opening: CGRect) -> some View {
        let beside = tube.strip > 0
        let area = beside ? CGRect(x: opening.maxX + 2, y: front.minY + 4, width: front.maxX - opening.maxX - 4, height: front.height - 10)
            : CGRect(x: opening.minX + 10, y: opening.maxY, width: opening.width - 20, height: front.maxY - opening.maxY)
        let lamp = Circle().fill(AppleIIColor.lamp).frame(width: 5, height: 5).shadow(color: AppleIIColor.lamp, radius: 3)
        let knobs = ForEach(0..<2, id: \.self) { _ in
            Circle().fill(LinearGradient(colors: [AppleIIColor.caseHigh, AppleIIColor.edge], startPoint: .top, endPoint: .bottom))
                .frame(width: 13, height: 13)
                .overlay(alignment: .top) { Capsule().fill(AppleIIColor.keySide.opacity(0.7)).frame(width: 1.5, height: 5) }
                .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
        }
        return Group {
            if beside {
                VStack(spacing: 8) {
                    lamp.padding(.top, 8)
                    Spacer()
                    knobs
                }
                .padding(.bottom, 6)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .leading) {
                    HStack(spacing: 0) { Color.black.opacity(0.35).frame(width: 0.8); Color.white.opacity(0.7).frame(width: 0.8) }
                }
            } else {
                HStack(spacing: 9) {
                    lamp
                    Text(verbatim: "MONITOR ][").font(.system(size: 9, weight: .semibold, design: .rounded)).foregroundStyle(AppleIIColor.edge)
                    Spacer()
                    knobs
                }
            }
        }
        .frame(width: area.width, height: area.height)
        .offset(x: area.minX, y: area.minY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
                            cell: quad(column, column + span, row, row + 1, lift: lift * 0.5), travel: lift * 0.9)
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

/// The computer's case: a lid with a badge, and the keyboard in its well.
struct AppleIICase: View {
    let width: CGFloat
    let height: CGFloat
    let input: ComputerInput
    /// Sideways and over a game: a narrow lid, so the keys get the room.
    var slim = false

    var body: some View {
        let layout = AppleIICaseLayout(width: width, height: height, slim: slim)
        VStack(spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                Color.clear
                AppleIIResetKey(input: input).frame(width: slim ? 54 : 48, height: slim ? 22 : 28).padding(.bottom, 4)
            }
            .frame(width: layout.lidWidth, height: layout.lid)
            AppleIIKeyboard(input: input, width: layout.view.width, keyHeight: layout.keyHeight)
                .padding(.top, layout.rise)
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height, alignment: .top)
        .background { AppleIICaseShell(layout: layout).equatable().drawnOnce() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("computer.keyboard")
    }
}

/// Where the case's parts go.
struct AppleIICaseLayout: Equatable {
    let width: CGFloat
    let height: CGFloat
    let slim: Bool

    var foot: CGFloat { slim ? 7 : 22 }
    private var deck: CGFloat { min(width - 12, 980) }
    private var shortLid: CGFloat { slim ? 30 : min(110, max(44, height * 0.22)) }
    /// Five rows, and about half a row for the opening's far and near edges.
    private var room: CGFloat { (height - shortLid - foot - 14) / 5.55 }
    /// Keys keep a real key's proportions where there is height to spare; the lid takes most of the rest.
    var keyHeight: CGFloat { min(60, max(24, room), max(30, (deck - 14) / 14.5 * 1.6)) }
    var lid: CGFloat { shortLid + (slim ? 0 : max(0, room - keyHeight) * 5 * 0.7) }
    var view: AppleIIPerspective { AppleIIPerspective(width: deck - 14, height: keyHeight * 5) }
    /// From the lid's parts down to the far row of keys: room for the opening's far edge.
    var rise: CGFloat { max(12, 4 - view.point(0, Self.farEdge).y) }
    var near: CGFloat { height - lid - rise - view.height }
    var lidWidth: CGFloat { deck * view.scale(above: view.height + rise) - 6 }
    /// Where the lid ends and the part with the keys begins.
    var ledge: CGFloat { lid - 38 }

    static let farEdge: CGFloat = -0.34
}

/// The case without its keys.
struct AppleIICaseShell: View, Equatable {
    let layout: AppleIICaseLayout

    private var width: CGFloat { layout.width }
    private var height: CGFloat { layout.height }
    private var slim: Bool { layout.slim }

    var body: some View {
        let view = layout.view, ledge = layout.ledge
        ZStack(alignment: .top) {
            shell(view, near: layout.near, foot: layout.foot, ledge: ledge)
            badge.frame(height: slim ? layout.lid : ledge).offset(y: slim ? 1 : (ledge > 60 ? 4 : 1))
            well(view).frame(width: view.width, height: view.height).offset(y: layout.lid + layout.rise)
        }
        .frame(width: width, height: height, alignment: .top)
    }

    /// The opening the keys stand in, with a lip: its far edge is in shade and its near edge catches the light.
    private func well(_ view: AppleIIPerspective) -> some View {
        let hole = AppleIIMould.rounded(view.quad(-0.22, AppleIIPerspective.units + 0.22, AppleIICaseLayout.farEdge, AppleIIPerspective.rows + 0.16), 8)
        return ZStack {
            hole.stroke(LinearGradient(colors: [AppleIIColor.edge, AppleIIColor.caseMid, AppleIIColor.caseHigh],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 5)
            hole.fill(AppleIIColor.well.shadow(.inner(color: .black, radius: 6, y: 5)))
        }
    }

    /// The case itself, widening towards you, with its upright front edge at the bottom.
    private func shell(_ view: AppleIIPerspective, near: CGFloat, foot: CGFloat, ledge: CGFloat) -> some View {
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
            if !slim { lid(view, top: top, above: height - near, ledge: ledge) }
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

    /// The lid's removable panel: two seams running towards you, and the step down to the keys.
    private func lid(_ view: AppleIIPerspective, top: CGFloat, above: CGFloat, ledge: CGFloat) -> some View {
        Canvas { context, size in
            let shrink = view.scale(above: above - ledge) / view.scale(above: above)
            let step = Path { path in
                path.move(to: CGPoint(x: 0, y: ledge))
                path.addLine(to: CGPoint(x: size.width, y: ledge))
            }
            // The step's rounded edge: lit on top, in shade below.
            context.fill(Path(CGRect(x: 0, y: ledge - 12, width: size.width, height: 12)),
                         with: .linearGradient(Gradient(colors: [.clear, .white.opacity(0.4)]), startPoint: CGPoint(x: 0, y: ledge - 12), endPoint: CGPoint(x: 0, y: ledge)))
            context.fill(Path(CGRect(x: 0, y: ledge, width: size.width, height: 9)),
                         with: .linearGradient(Gradient(colors: [.black.opacity(0.28), .clear]), startPoint: CGPoint(x: 0, y: ledge), endPoint: CGPoint(x: 0, y: ledge + 9)))
            context.stroke(step, with: .color(.white.opacity(0.7)), lineWidth: 1)
            for side in [-1.0, 1.0] {
                let seam = Path { path in
                    path.move(to: CGPoint(x: size.width / 2 + side * top * 0.74, y: 0))
                    path.addLine(to: CGPoint(x: size.width / 2 + side * top * 0.74 * shrink, y: ledge))
                }
                context.stroke(seam.offsetBy(dx: 1, dy: 0), with: .color(.white.opacity(0.8)), lineWidth: 1)
                context.stroke(seam, with: .color(Color(hex: 0x6B614C)), lineWidth: 1.1)
            }
        }
        .allowsHitTesting(false)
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

    let input: ComputerInput
    let width: CGFloat
    let keyHeight: CGFloat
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

    /// A key and its place. Every row is 14.5 keys wide.
    struct Place: Identifiable {
        let key: Key
        let mould: AppleIIMould
        var id: UInt32 { key.code }
    }

    /// In the order they are drawn: a nearer key covers the one behind it, and in a row the key closer to the middle covers
    /// the one beyond it.
    static func places(_ view: AppleIIPerspective) -> [Place] {
        var found: [(place: Place, order: Double)] = []
        for (row, keys) in rows.enumerated() {
            var column: CGFloat = 0
            for key in keys {
                found.append((Place(key: key, mould: view.mould(column: column, span: key.width, row: CGFloat(row))),
                              Double(row) * 20 - abs(Double(column + key.width / 2 - AppleIIPerspective.units / 2))))
                column += key.width
            }
        }
        return found.sorted { $0.order < $1.order }.map(\.place)
    }

    var body: some View {
        let view = AppleIIPerspective(width: width, height: keyHeight * AppleIIPerspective.rows)
        Group {
            #if canImport(UIKit)
            AppleIIKeyPad(input: input, shape: .keyboard(width: view.width, height: view.height))
            #else
            // The Mac only draws pictures of it.
            ZStack(alignment: .topLeading) {
                ForEach(Self.places(view)) { place in
                    AppleIIKeyFace(legend: place.key.legend, shifted: place.key.shifted, depth: demo?.depths[place.id] ?? (place.key.role == .lock ? 0.7 : 0),
                                   locked: demo?.lit.contains(place.id) ?? (place.key.role == .lock), mould: place.mould)
                        .offset(x: place.mould.origin.x, y: place.mould.origin.y)
                }
            }
            #endif
        }
        .frame(width: width, height: view.height, alignment: .topLeading)
        .onAppear { KeyClack.shared.start() }
        .onDisappear { KeyClack.shared.stop() }
    }
}

/// What pressing the keys does: the engine's keys, the keys that stay down, the sound and the feel.
@MainActor final class AppleIIKeys {
    private struct Finger {
        let since = Date()
        let wasLatched: Bool
        /// Another key was typed while this one was held.
        var used = false
    }

    let input: ComputerInput
    /// Modifiers a tap left down.
    private var latched: Set<UInt32> = []
    /// Modifiers under a finger.
    private var fingers: [UInt32: Finger] = [:]

    init(input: ComputerInput) { self.input = input }

    /// Down without a finger.
    func locked(_ key: AppleIIKeyboard.Key) -> Bool { key.role == .lock ? input.capsLock : latched.contains(key.code) }

    func letGo() {
        for code in latched.union(fingers.keys) { input.setKey(code, down: false) }
        latched.removeAll()
        fingers.removeAll()
    }

    func press(_ key: AppleIIKeyboard.Key, down: Bool) {
        KeyClack.shared.play(down: down, key: key.code, wide: key.width >= 1.5)
        if down { PadHaptics.press() } else { PadHaptics.release() }
        // RESET works as on the Apple IIe, only with CONTROL: the engine restarts the machine.
        if key.code == RetroKey.end, down, !input.isHeld(RetroKey.leftControl) { return }
        switch key.role {
        case .lock:
            input.setKey(key.code, down: down)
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
            if down, key.code != RetroKey.end { latched.forEach { input.setKey($0, down: true) } }
            input.setKey(key.code, down: down)
            if down {
                for code in Array(fingers.keys) { fingers[code]?.used = true }
            } else if !latched.isEmpty {
                // The modifiers were for this key: let them go just after it, so the core sees them held with it.
                let done = latched.subtracting(fingers.keys)
                latched.removeAll()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [self] in
                    for code in done where !latched.contains(code) && fingers[code] == nil { input.setKey(code, down: false) }
                }
            }
        }
    }
}

/// RESET, apart from the other keys.
struct AppleIIResetKey: View {
    static let key = AppleIIKeyboard.Key(legend: "RESET", code: RetroKey.end, name: "Reset")
    let input: ComputerInput

    var body: some View {
        #if canImport(UIKit)
        GeometryReader { space in AppleIIKeyPad(input: input, shape: .reset(space.size)) }
        #else
        GeometryReader { space in
            AppleIIKeyFace(legend: "RESET", shifted: nil, depth: 0, locked: false, mould: .single(space.size))
                .position(x: space.size.width / 2, y: space.size.height / 2)
        }
        #endif
    }
}

/// How a key moves.
enum AppleIIMotion {
    /// Seconds a key takes to go down. It counts as pressed from the first moment.
    static let strike = 0.04
    /// Seconds from the finger lifting, which hides the key, to the key coming up. The game hears about the release at once.
    static let linger = 0.1
    static let rise = 0.26
    static let bounce = 0.35
    /// CAPS LOCK, or a modifier waiting for its key.
    static let lockedDepth: CGFloat = 0.7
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

    static let shade = 0.12
    static let shrink: CGFloat = 0.02

    var body: some View {
        ZStack(alignment: .topLeading) {
            Self.foot(mould)
            ZStack(alignment: .topLeading) {
                cap
                if locked {
                    Circle().fill(AppleIIColor.lamp).frame(width: 3.5, height: 3.5)
                        .shadow(color: AppleIIColor.lamp, radius: 2)
                        .offset(x: mould.top[1].x - 7, y: mould.top[1].y + 2.5)
                }
            }
            .brightness(-Self.shade * depth)
            .scaleEffect(1 - Self.shrink * depth)
            .offset(y: mould.travel * depth)
        }
        .frame(width: mould.size.width, height: mould.size.height, alignment: .topLeading)
    }

    /// The shadow the key stands in. It stays when the key moves.
    static func foot(_ mould: AppleIIMould) -> some View {
        AppleIIMould.rounded(mould.base, 3).fill(.black.opacity(0.85)).offset(y: 2.5).blur(radius: 1.2)
    }

    var cap: some View {
        let face = mould.face
        return ZStack(alignment: .topLeading) {
            Canvas { [mould, legend] context, _ in Self.draw(&context, mould, bar: legend.isEmpty) }
            label(face.size)
                .frame(width: face.width, height: face.height)
                .transformEffect(CGAffineTransform(a: 1, b: 0, c: -mould.lean, d: 1, tx: mould.lean * face.height / 2, ty: 0))
                .offset(x: face.minX, y: face.minY)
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
