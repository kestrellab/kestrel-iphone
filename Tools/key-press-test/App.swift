// The Apple II keyboard alone in an app, for real touches in the simulator (Tools/film_key_presses.sh).
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
@MainActor enum PadHaptics {
    static func press() {}
    static func release() {}
}

@main struct KeyPressApp: App {
    @State private var input = ComputerInput()
    var body: some Scene {
        WindowGroup {
            GeometryReader { space in
                AppleIIPlayArea(size: space.size, landscape: space.size.width > space.size.height, aspect: 560.0 / 384, input: input) { _ in BusyGame() }
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

extension String { var localized: String { self } }

/// Stands in for a running game: a picture that changes every frame, and an app with little time left over for the keys.
struct BusyGame: UIViewRepresentable {
    final class Screen: UIView {
        private var link: CADisplayLink?
        private var count = 0
        private let pictures: [CGImage] = (0..<8).map { step in
            let context = CGContext(data: nil, width: 280, height: 192, bitsPerComponent: 8, bytesPerRow: 1120, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(red: 0.1, green: 0.6, blue: 0.2, alpha: 1))
            for line in 0..<12 { context.fill(CGRect(x: 0, y: line * 16 + step * 2, width: 280, height: 8)) }
            return context.makeImage()!
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            link?.invalidate()
            link = nil
            guard window != nil else { return }
            link = CADisplayLink(target: self, selector: #selector(frame(_:)))
            link?.add(to: .main, forMode: .common)
        }

        @objc private func frame(_ link: CADisplayLink) {
            count += 1
            layer.contents = pictures[count % pictures.count]
            let end = CACurrentMediaTime() + 0.011
            while CACurrentMediaTime() < end {}
        }
    }

    func makeUIView(context: Context) -> Screen { Screen() }
    func updateUIView(_ view: Screen, context: Context) {}
}
