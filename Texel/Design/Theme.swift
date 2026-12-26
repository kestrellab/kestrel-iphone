import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

/// The app's colour themes (Settings › Appearance › Colour theme). Neon, the violet-blue-mint look, is the default.
/// Each theme names the same roles, so every screen recolours without knowing which theme is on.
enum ThemePalette: String, CaseIterable, Identifiable {
    case neon, dusk, crimson, sakura, emerald, arctic, onyx

    static let key = "appearance.palette"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .neon: "Neon"
        case .dusk: "Dusk"
        case .crimson: "Crimson"
        case .sakura: "Sakura"
        case .emerald: "Emerald"
        case .arctic: "Arctic"
        case .onyx: "Onyx"
        }
    }

    struct Colors {
        /// The gradient's start, middle and end (also the glow, and the accent for small labels and controls).
        var violet, u, v: UInt32
        var rose: UInt32 = 0xFF5C9A
        /// The ground and raised surfaces.
        var graphite, substrate: UInt32
        /// The background mesh's middle and bottom rows (left, centre, right).
        var middle: (UInt32, UInt32, UInt32)
        var bottom: (UInt32, UInt32, UInt32)
    }

    var colors: Colors {
        switch self {
        case .neon:
            Colors(violet: 0x8A5CFF, u: 0x3B6BFF, v: 0x2EE6C5, graphite: 0x080A12, substrate: 0x141927,
                   middle: (0x1B1C5C, 0x10245E, 0x0B3A52), bottom: (0x1A1550, 0x0C1C4A, 0x073A44))
        case .dusk:
            Colors(violet: 0xC4552B, u: 0xE8832E, v: 0xFFC86B, rose: 0xE8504A, graphite: 0x100D0A, substrate: 0x1E1A15,
                   middle: (0x3A1A12, 0x48260F, 0x4A3614), bottom: (0x2C130D, 0x341E0C, 0x3A2A10))
        case .crimson:
            Colors(violet: 0x9E1030, u: 0xE8283C, v: 0xFF8A5C, rose: 0xFF5C7A, graphite: 0x10070A, substrate: 0x201014,
                   middle: (0x3E0E18, 0x4E1018, 0x4A1A14), bottom: (0x2E0A12, 0x380C14, 0x36140F))
        case .sakura:
            Colors(violet: 0xB04BFF, u: 0xFF4FA3, v: 0xFFB0CF, rose: 0xFF5C7A, graphite: 0x110A12, substrate: 0x201421,
                   middle: (0x34124A, 0x4A1240, 0x4A1F3A), bottom: (0x280C38, 0x340C2E, 0x3A162C))
        case .emerald:
            Colors(violet: 0x138A6A, u: 0x2FD38A, v: 0xC4F56A, rose: 0xFF6B6B, graphite: 0x07100C, substrate: 0x112019,
                   middle: (0x0C3A2C, 0x0E4A30, 0x284A16), bottom: (0x082A20, 0x0A3322, 0x1C3812))
        case .arctic:
            Colors(violet: 0x3D5BD9, u: 0x2A8BDB, v: 0x9FDCFF, rose: 0xFF6FA0, graphite: 0x060A12, substrate: 0x121B28,
                   middle: (0x14285C, 0x10406E, 0x285670), bottom: (0x0C1C44, 0x0A2C50, 0x183E54))
        case .onyx:
            Colors(violet: 0x3A3F4C, u: 0x6B7385, v: 0xB9C0D0, rose: 0xFF6F8A, graphite: 0x09090B, substrate: 0x17181C,
                   middle: (0x202228, 0x26282F, 0x2C2E35), bottom: (0x18191D, 0x1C1D22, 0x202127))
        }
    }

    /// Three swatches for the picker.
    var swatches: [Color] { let c = colors; return [Color(hex: c.violet), Color(hex: c.u), Color(hex: c.v)] }
}

/// The theme in use. Views that read a `Theme` colour redraw by themselves when it changes (Observation).
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    var palette: ThemePalette {
        didSet {
            UserDefaults.standard.set(palette.rawValue, forKey: ThemePalette.key)
            WatchTransfer.shared.sendTheme()
            Task { @MainActor in WindowTint.applyEverywhere() }
        }
    }

    private init() {
        palette = ThemePalette(rawValue: UserDefaults.standard.string(forKey: ThemePalette.key) ?? "") ?? .neon
    }
}

enum Theme {
    private static var colors: ThemePalette.Colors { ThemeStore.shared.palette.colors }

    static var u: Color { Color(hex: colors.u) }
    static var v: Color { Color(hex: colors.v) }
    static var violet: Color { Color(hex: colors.violet) }
    static var rose: Color { Color(hex: colors.rose) }
    static var graphite: Color { Color(hex: colors.graphite) }
    static var substrate: Color { Color(hex: colors.substrate) }
    static let wafer = Color(hex: 0xEEF1F5)

    /// The signature sweep: violet through U blue into V mint (or the theme's own three colours).
    static var brand: LinearGradient {
        LinearGradient(colors: [violet, u, v], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var brandAngular: AngularGradient {
        AngularGradient(colors: [violet, u, v, u, violet], center: .center)
    }

    /// The background mesh's lower rows.
    static var meshMiddle: [Color] { let m = colors.middle; return [Color(hex: m.0), Color(hex: m.1), Color(hex: m.2)] }
    static var meshBottom: [Color] { let m = colors.bottom; return [Color(hex: m.0), Color(hex: m.1), Color(hex: m.2)] }

    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Numbers, timers and small labels: the system font with even-width digits, so counters don't jitter.
    /// (It was a monospaced typewriter face, which read as retro.)
    static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }
}

/// The app's ground: a slow-moving mesh of the brand colours that falls away into graphite.
struct AuroraBackground: View {
    var intensity: Double = 1

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { context in
            let t = Float(context.date.timeIntervalSinceReferenceDate)
            let a = sin(t * 0.21) * 0.08
            let b = cos(t * 0.17) * 0.08
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.5 + a, 0], [1, 0],
                    [0, 0.42 + b], [0.5 - b, 0.36 + a], [1, 0.46 - a],
                    [0, 1], [0.5 + b, 1], [1, 1],
                ],
                colors: [
                    Theme.violet.opacity(0.95 * intensity), Theme.u.opacity(0.95 * intensity), Theme.v.opacity(0.85 * intensity),
                    Theme.meshMiddle[0].opacity(0.9), Theme.meshMiddle[1].opacity(0.9), Theme.meshMiddle[2].opacity(0.9),
                    // The bottom keeps some colour so the lower part of a screen never reads as a black band.
                    Theme.meshBottom[0], Theme.meshBottom[1], Theme.meshBottom[2],
                ])
        }
        .background(Theme.graphite)
        .overlay(
            // A scrim over the whole mesh keeps white text and icons readable at the bright top edge.
            LinearGradient(
                colors: [Theme.graphite.opacity(0.34), Theme.graphite.opacity(0.6), Theme.graphite.opacity(0.5)],
                startPoint: .top, endPoint: .bottom))
        .ignoresSafeArea()
    }
}

extension View {
    /// Content fades softly under navigation and tool bars instead of meeting them at a hard line.
    @ViewBuilder
    func softScrollEdges() -> some View {
        if #available(iOS 26.0, *) {
            // Top only: at the bottom the effect blurs far too much of a cover grid.
            self.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }

    /// A row that scrolls sideways fades out before the iPhone Duo's clock and camera, which sit at one side of the
    /// screen, instead of running underneath them. Everywhere else it still scrolls to the screen's edges.
    func fadesBeforeSideCamera() -> some View {
        mask {
            GeometryReader { geo in
                let insets = geo.safeAreaInsets
                let aside = insets.leading < 1 && insets.trailing > 40
                HStack(spacing: 0) {
                    Color.black
                    if aside { LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 20) }
                }
                .padding(.leading, -insets.leading - 30)
                .padding(.trailing, aside ? 0 : -insets.trailing - 30)
                .padding(.vertical, -30)
            }
        }
    }

    /// Liquid Glass on iOS 26 and later, a material card before that.
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = 24) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.12)))
        }
    }

    /// The gradient ring and lift that mark the focused tile in controller mode.
    /// `scale` is the lift: wide controls (PadFocus) use a smaller one so they don't cover their neighbours.
    func focusRing(_ focused: Bool, cornerRadius: CGFloat, scale: CGFloat = 1.07, lineWidth: CGFloat = 4) -> some View {
        self
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.brand, lineWidth: focused ? lineWidth : 0))
            .shadow(color: Theme.u.opacity(focused ? 0.65 : 0), radius: 22, y: 8)
            .scaleEffect(focused ? scale : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: focused)
    }
}

/// The foreground of the app icon. Each image set links to its original Icon Composer layer.
struct TexelMark: View {
    // Kestrel Lab's mark (its app icon) in place of Texel's five-tile logo.
    var body: some View {
        Image(.kestrelMark)
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }
}
