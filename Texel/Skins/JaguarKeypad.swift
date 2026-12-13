import SwiftUI

/// The Jaguar controller's twelve-key keypad, opened over the game with the keypad button at the top of the screen.
/// Many Jaguar games use it (weapon choice in Doom and Alien vs Predator, options, overlays). Keys reach Virtual Jaguar
/// as the keyboard's number row, which the core reads as the keypad whatever the controller does (`GameInput.keypadKey`).
/// The Intellivision, ColecoVision and Atari 5200 controllers have the same twelve keys; their cores read them the same way
/// (the ColecoVision, Intellivision and 5200 keypads: buttons 16 to 27, GameInput.sharedKeypadSystems).
struct JaguarKeypad: View {
    let input: GameInput
    /// The keys' names, in `labels` order.
    let labels: [String]

    init(input: GameInput, system: GameSystem = .jaguar) {
        self.input = input
        labels = Self.keyLabels(for: system)
    }

    /// In the keypad's own order, top row first.
    static let labels = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]

    /// The Intellivision's bottom row is Clear, 0 and Enter.
    static func keyLabels(for system: GameSystem) -> [String] {
        system == .intellivision ? ["1", "2", "3", "4", "5", "6", "7", "8", "9", "Clear", "0", "Enter"] : Self.labels
    }

    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(0..<4, id: \.self) { row in
                GridRow {
                    ForEach(0..<3, id: \.self) { column in
                        JaguarKeypadKey(input: input, index: row * 3 + column, label: labels[row * 3 + column])
                    }
                }
            }
        }
        .padding(8)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityIdentifier("jaguar.keypad")
    }
}

private struct JaguarKeypadKey: View {
    let input: GameInput
    let index: Int
    let label: String
    @State private var pressed = false

    var body: some View {
        Text(label)
            .font(.system(size: label.count > 1 ? 13 : 18, weight: .bold, design: .rounded))
            .minimumScaleFactor(0.7)
            .foregroundStyle(.white)
            .frame(width: 46, height: 38)
            .background(Color.white.opacity(pressed ? 0.38 : 0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        input.setKeypad(index, pressed: true)
                    }
                    .onEnded { _ in
                        pressed = false
                        input.setKeypad(index, pressed: false)
                    }
            )
            .onDisappear {
                if pressed {
                    pressed = false
                    input.setKeypad(index, pressed: false)
                }
            }
            .accessibilityLabel("Keypad \(label)")
            .accessibilityAddTraits(.isButton)
    }
}

extension GameSystem {
    /// Consoles whose controller has a twelve-key keypad, opened on screen with the keypad button while playing.
    var hasKeypad: Bool { [.jaguar, .intellivision, .colecoVision, .atari5200].contains(self) }
}
