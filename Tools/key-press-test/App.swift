// The Apple II keyboard alone in an app, for real touches in the simulator (Tools/film_key_presses.sh).
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
enum PadHaptics {
    static func press() {}
    static func release() {}
}

@main struct KeyPressApp: App {
    @State private var input = ComputerInput()
    var body: some Scene {
        WindowGroup {
            GeometryReader { space in
                AppleIIPlayArea(size: space.size, landscape: space.size.width > space.size.height, aspect: 560.0 / 384, input: input) { _ in Color.black }
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }
}
