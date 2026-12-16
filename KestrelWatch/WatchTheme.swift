import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The iPhone app's colour theme on the watch: sent by the phone (WatchTransfer.sendTheme) and kept here, Neon until the
/// first one arrives.
struct WatchTheme: Equatable {
    var violet = 0x8A5CFF, u = 0x3B6BFF, v = 0x2EE6C5, rose = 0xFF5C9A
    var graphite = 0x080A12, substrate = 0x141927
    var middle = [0x1B1C5C, 0x10245E, 0x0B3A52]
    var bottom = [0x1A1550, 0x0C1C4A, 0x073A44]

    static let key = "theme"

    init() {}

    init(_ values: [String: Any]) {
        violet = values["violet"] as? Int ?? violet
        u = values["u"] as? Int ?? u
        v = values["v"] as? Int ?? v
        rose = values["rose"] as? Int ?? rose
        graphite = values["graphite"] as? Int ?? graphite
        substrate = values["substrate"] as? Int ?? substrate
        if let m = values["middle"] as? [Int], m.count == 3 { middle = m }
        if let b = values["bottom"] as? [Int], b.count == 3 { bottom = b }
    }

    static func saved() -> WatchTheme {
        (UserDefaults.standard.dictionary(forKey: key)).map(WatchTheme.init) ?? WatchTheme()
    }

    var brand: LinearGradient {
        LinearGradient(colors: [Color(hex: violet), Color(hex: u), Color(hex: v)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    var accent: Color { Color(hex: v) }
    var card: Color { Color(hex: substrate) }

    /// The phone's ground in small: the theme's mesh colours fading into graphite.
    var background: some View {
        ZStack {
            Color(hex: graphite)
            LinearGradient(colors: [Color(hex: middle[0]), Color(hex: middle[1]).opacity(0.6), .clear],
                           startPoint: .topLeading, endPoint: .center)
            LinearGradient(colors: [.clear, Color(hex: bottom[2]).opacity(0.7)], startPoint: .center, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(hex: violet).opacity(0.35), .clear], center: .top, startRadius: 0, endRadius: 140)
        }
        .ignoresSafeArea()
    }

    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}
