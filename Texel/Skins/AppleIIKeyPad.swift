#if canImport(UIKit)
import SwiftUI
import UIKit

/// The Apple II's keys under the fingers. Each key is drawn once; after that only finished pictures move, and the system
/// moves them by itself, so a key goes down at once and smoothly however busy the game keeps the app.
struct AppleIIKeyPad: UIViewRepresentable {
    enum Shape: Hashable {
        case keyboard(width: CGFloat, height: CGFloat)
        case reset(CGSize)

        var places: [AppleIIKeyboard.Place] {
            switch self {
            case .keyboard(let width, let height): AppleIIKeyboard.places(AppleIIPerspective(width: width, height: height))
            case .reset(let size): [AppleIIKeyboard.Place(key: AppleIIResetKey.key, mould: .single(size))]
            }
        }
        /// Where the places start: RESET stands in the middle of its space.
        func start(_ place: AppleIIKeyboard.Place) -> CGPoint {
            guard case .reset(let size) = self else { return place.mould.origin }
            return CGPoint(x: (size.width - place.mould.size.width) / 2, y: (size.height - place.mould.size.height) / 2)
        }
    }

    let input: ComputerInput
    let shape: Shape
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale

    func makeUIView(context: Context) -> AppleIIKeyPadView { AppleIIKeyPadView() }

    func updateUIView(_ view: AppleIIKeyPadView, context: Context) {
        view.show(shape, scale: displayScale, input: input)
        if !isEnabled { view.letGo() }
        view.isUserInteractionEnabled = isEnabled
    }

    static func dismantleUIView(_ view: AppleIIKeyPadView, coordinator: ()) { view.letGo() }
}

/// The keys' finished pictures.
private struct AppleIIKeyPictures {
    /// Every key's shadow, in place, with `edge` points around it.
    let feet: CGImage?
    /// The caps side by side, and the same in the shade of a pressed key.
    let caps: CGImage?
    let pressed: CGImage?
    /// Each key's part of those, from 0 to 1, and its size in points.
    let parts: [(area: CGRect, size: CGSize)]

    static let edge: CGFloat = 8
    private static var made: [(shape: AppleIIKeyPad.Shape, scale: CGFloat, pictures: AppleIIKeyPictures)] = []

    /// Kept for the last few sizes, so switching to the pad and back or turning the phone doesn't draw them again.
    @MainActor static func of(_ shape: AppleIIKeyPad.Shape, size: CGSize, scale: CGFloat) -> AppleIIKeyPictures {
        if let known = made.first(where: { $0.shape == shape && $0.scale == scale }) { return known.pictures }
        let pictures = draw(shape, size: size, scale: scale)
        made.append((shape, scale, pictures))
        if made.count > 4 { made.removeFirst() }
        return pictures
    }

    @MainActor private static func draw(_ shape: AppleIIKeyPad.Shape, size: CGSize, scale: CGFloat) -> AppleIIKeyPictures {
        let places = shape.places
        func whole(_ value: CGFloat) -> CGFloat { (value * scale).rounded(.up) / scale }
        let wide: CGFloat = max(700, places.map(\.mould.size.width).max() ?? 0)
        var spots: [CGRect] = []
        var at = CGPoint.zero, line: CGFloat = 0
        for place in places {
            let own = CGSize(width: whole(place.mould.size.width), height: whole(place.mould.size.height))
            if at.x + own.width > wide { at = CGPoint(x: 0, y: at.y + line + 1); line = 0 }
            spots.append(CGRect(origin: at, size: own))
            at.x += own.width + 1
            line = max(line, own.height)
        }
        let sheet = CGSize(width: wide, height: at.y + line)
        let caps = shaded(picture(sheet, scale) {
            ForEach(places.indices, id: \.self) { index in
                AppleIIKeyFace(legend: places[index].key.legend, shifted: places[index].key.shifted, depth: 0, locked: false, mould: places[index].mould).cap
                    .offset(x: spots[index].minX, y: spots[index].minY)
            }
        }, by: 0)
        let feet = picture(CGSize(width: size.width + edge * 2, height: size.height + edge * 2), scale) {
            ForEach(places.indices, id: \.self) { index in
                let start = shape.start(places[index])
                AppleIIKeyFace.foot(places[index].mould).offset(x: start.x + edge, y: start.y + edge)
            }
        }
        return AppleIIKeyPictures(feet: feet, caps: caps, pressed: shaded(caps, by: AppleIIKeyFace.shade), parts: spots.map {
            (CGRect(x: $0.minX / sheet.width, y: $0.minY / sheet.height, width: $0.width / sheet.width, height: $0.height / sheet.height), $0.size)
        })
    }

    @MainActor private static func picture(_ size: CGSize, _ scale: CGFloat, @ViewBuilder _ content: () -> some View) -> CGImage? {
        let renderer = ImageRenderer(content: ZStack(alignment: .topLeading) { Color.clear; content() }
            .frame(width: size.width, height: size.height, alignment: .topLeading))
        renderer.scale = scale
        return renderer.cgImage
    }

    /// A copy with every colour darker by the same amount, as SwiftUI's brightness does it.
    private static func shaded(_ image: CGImage?, by amount: Double) -> CGImage? {
        guard let image, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = context.data else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = data.assumingMemoryBound(to: UInt8.self), drop = Int(amount * 255)
        if drop > 0 {
            for pixel in stride(from: 0, to: image.width * image.height * 4, by: 4) where bytes[pixel + 3] > 0 {
                let less = drop * Int(bytes[pixel + 3]) / 255
                for channel in pixel..<pixel + 3 { bytes[channel] = UInt8(max(0, Int(bytes[channel]) - less)) }
            }
        }
        return context.makeImage()
    }
}

final class AppleIIKeyPadView: UIView {
    private final class Part {
        let key: AppleIIKeyboard.Key
        let cap = CALayer()
        let shade = CALayer()
        let lamp = CALayer()
        let cell: UIBezierPath
        let travel: CGFloat
        var depth: CGFloat = 0
        var touches = 0

        init(_ place: AppleIIKeyboard.Place, start: CGPoint) {
            key = place.key
            travel = place.mould.travel
            cell = UIBezierPath()
            for (index, point) in place.mould.cell.enumerated() {
                let point = CGPoint(x: point.x + start.x, y: point.y + start.y)
                if index == 0 { cell.move(to: point) } else { cell.addLine(to: point) }
            }
            cell.close()
        }
    }

    private var parts: [Part] = []
    private var holding: [UITouch: Part] = [:]
    private var keys: AppleIIKeys?
    private var shown: (shape: AppleIIKeyPad.Shape, scale: CGFloat)?
    private let feet = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isOpaque = false
        layer.addSublayer(feet)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ shape: AppleIIKeyPad.Shape, scale: CGFloat, input: ComputerInput) {
        if keys?.input !== input {
            letGo()
            keys = AppleIIKeys(input: input)
            update(moving: false)
        }
        guard shown?.shape != shape || shown?.scale != scale else { return }
        let size = switch shape { case .keyboard(let width, let height): CGSize(width: width, height: height); case .reset(let size): size }
        guard size.width > 1, size.height > 1 else { return }
        letGo()
        shown = (shape, scale)
        let pictures = AppleIIKeyPictures.of(shape, size: size, scale: scale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        parts.forEach { $0.cap.removeFromSuperlayer() }
        let edge = AppleIIKeyPictures.edge
        feet.contents = pictures.feet
        feet.contentsScale = scale
        feet.frame = CGRect(x: -edge, y: -edge, width: size.width + edge * 2, height: size.height + edge * 2)
        parts = zip(shape.places, pictures.parts).map { place, picture in
            let start = shape.start(place)
            let part = Part(place, start: start)
            for (layer, image) in [(part.cap, pictures.caps), (part.shade, pictures.pressed)] {
                layer.contents = image
                layer.contentsRect = picture.area
                layer.contentsScale = scale
            }
            // On whole pixels, or the letters would blur.
            part.cap.frame = CGRect(origin: CGPoint(x: (start.x * scale).rounded() / scale, y: (start.y * scale).rounded() / scale), size: picture.size)
            part.shade.frame = part.cap.bounds
            part.shade.opacity = 0
            let corner = place.mould.top[1]
            part.lamp.frame = CGRect(x: corner.x - 7, y: corner.y + 2.5, width: 3.5, height: 3.5)
            part.lamp.cornerRadius = 1.75
            part.lamp.backgroundColor = UIColor(AppleIIColor.lamp).cgColor
            part.lamp.shadowColor = part.lamp.backgroundColor
            part.lamp.shadowOffset = .zero
            part.lamp.shadowRadius = 2
            part.lamp.shadowOpacity = 1
            part.lamp.shadowPath = CGPath(ellipseIn: part.lamp.bounds, transform: nil)
            part.lamp.isHidden = true
            part.cap.addSublayer(part.shade)
            part.cap.addSublayer(part.lamp)
            layer.addSublayer(part.cap)
            return part
        }
        CATransaction.commit()
        update(moving: false)
        accessibilityElements = parts.map { AppleIIKeyElement(key: $0.key, cell: $0.cell.bounds, pad: self) }
    }

    // MARK: Moving the keys

    /// Puts every key where it belongs: down under a finger, part of the way down when locked, else up.
    private func update(moving: Bool = true) {
        guard let keys else { return }
        for part in parts {
            let locked = keys.locked(part.key)
            if part.lamp.isHidden == locked {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                part.lamp.isHidden = !locked
                CATransaction.commit()
            }
            let depth: CGFloat = part.touches > 0 ? 1 : (locked ? AppleIIMotion.lockedDepth : 0)
            if depth != part.depth { move(part, to: depth, moving: moving) }
        }
    }

    private func move(_ part: Part, to depth: CGFloat, moving: Bool) {
        let place = { (depth: CGFloat) -> CATransform3D in
            let size = 1 - AppleIIKeyFace.shrink * depth
            return CATransform3DScale(CATransform3DMakeTranslation(0, part.travel * depth, 0), size, size, 1)
        }
        let down = depth > part.depth
        var from = part.cap.presentation()?.transform ?? part.cap.transform
        var shadeFrom = part.shade.presentation()?.opacity ?? part.shade.opacity
        // The same key again before it came up: it starts from halfway, or the second press wouldn't show.
        if down, from.m42 > part.travel * 0.6, part.depth == 0 { (from, shadeFrom) = (place(0.4), 0.4) }
        part.depth = depth
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        part.cap.transform = place(depth)
        part.shade.opacity = Float(depth)
        if moving {
            for (layer, path, start) in [(part.cap, "transform", NSValue(caTransform3D: from) as Any), (part.shade, "opacity", shadeFrom as Any)] {
                let animation: CABasicAnimation
                if down {
                    animation = CABasicAnimation(keyPath: path)
                    animation.duration = AppleIIMotion.strike
                    animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
                } else {
                    let spring = CASpringAnimation(perceptualDuration: AppleIIMotion.rise, bounce: path == "opacity" ? 0 : AppleIIMotion.bounce)
                    spring.keyPath = path
                    spring.duration = spring.settlingDuration
                    spring.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + AppleIIMotion.linger
                    spring.fillMode = .backwards
                    animation = spring
                }
                animation.fromValue = start
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                layer.add(animation, forKey: path)
            }
        } else {
            part.cap.removeAllAnimations()
            part.shade.removeAllAnimations()
        }
        CATransaction.commit()
    }

    // MARK: Fingers

    private func part(at point: CGPoint) -> Part? { parts.first { $0.cell.contains(point) } }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { part(at: point) != nil }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard let part = part(at: touch.location(in: self)) else { continue }
            holding[touch] = part
            press(part)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if let part = holding.removeValue(forKey: touch) { release(part) }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { touchesEnded(touches, with: event) }

    private func press(_ part: Part) {
        part.touches += 1
        guard part.touches == 1 else { return }
        keys?.press(part.key, down: true)
        update()
    }

    private func release(_ part: Part) {
        guard part.touches > 0 else { return }
        part.touches -= 1
        guard part.touches == 0 else { return }
        keys?.press(part.key, down: false)
        update()
    }

    /// Every key up: the keyboard goes away, or the game's menu covers it.
    func letGo() {
        holding.removeAll()
        for part in parts where part.touches > 0 {
            part.touches = 0
            keys?.press(part.key, down: false)
        }
        keys?.letGo()
        update(moving: false)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { letGo() }
    }

    // MARK: VoiceOver

    fileprivate func locked(_ key: AppleIIKeyboard.Key) -> Bool { keys?.locked(key) ?? false }

    fileprivate func tap(_ key: AppleIIKeyboard.Key) {
        guard let part = parts.first(where: { $0.key.code == key.code }) else { return }
        press(part)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.release(part) }
    }
}

private final class AppleIIKeyElement: UIAccessibilityElement {
    private let key: AppleIIKeyboard.Key
    private weak var pad: AppleIIKeyPadView?

    init(key: AppleIIKeyboard.Key, cell: CGRect, pad: AppleIIKeyPadView) {
        self.key = key
        self.pad = pad
        super.init(accessibilityContainer: pad)
        accessibilityLabel = key.name ?? key.legend
        accessibilityFrameInContainerSpace = cell
        if key.code == RetroKey.end { accessibilityHint = "Press Control first to restart the computer".localized }
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get { pad?.locked(key) == true ? [.button, .selected] : .button }
        set { super.accessibilityTraits = newValue }
    }

    override func accessibilityActivate() -> Bool {
        pad?.tap(key)
        return true
    }
}
#endif
