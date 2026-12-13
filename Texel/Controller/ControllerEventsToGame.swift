import GameController
import SwiftUI

/// While a game is on screen, controller presses reach only the Game Controller framework (Kestrel's own input and
/// menu navigation), never UIKit. With `GCSupportsControllerUserInteraction` on, iPadOS otherwise moves focus with the
/// controller and treats the south button as Select: once focus landed on the game menu or rewind button in the top
/// corner, every press of that button opened it in the middle of play.
///
/// The interaction goes on the window, because the player is a full-screen cover in the app's window and its sheets
/// (game settings, cheats) are presented above it; it comes off when the player leaves, so the library behaves as before.
struct ControllerEventsToGame: UIViewRepresentable {
    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) {}

    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.detach() }

    final class Anchor: UIView {
        private let interaction: GCEventInteraction = {
            let interaction = GCEventInteraction()
            interaction.handledEventTypes = .gamepad
            // Exclusive delivery: no UIKit presses, so nothing on screen can be focused or pressed by the controller.
            if #available(iOS 26.0, *) { interaction.receivesEventsInView = false }
            return interaction
        }()
        private weak var host: UIView?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { attach(to: window) } else { detach() }
        }

        private func attach(to window: UIWindow) {
            guard host !== window else { return }
            detach()
            window.addInteraction(interaction)
            host = window
        }

        func detach() {
            host?.removeInteraction(interaction)
            host = nil
        }

        /// Whether this anchor currently routes the window's controller events (for tests).
        var isRouting: Bool { host?.interactions.contains { $0 === interaction } == true }
    }
}

/// The player's views take controller events through the Game Controller framework, only there from iOS 26.
private struct GamepadEventsToGame: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.handlesGameControllerEvents(matching: .gamepad, withOptions: .receivesEventsInView(false))
        } else {
            content.handlesGameControllerEvents(matching: .gamepad)
        }
    }
}

extension View {
    /// See `ControllerEventsToGame`.
    func controllerEventsGoToGame() -> some View {
        background(ControllerEventsToGame().frame(width: 0, height: 0).accessibilityHidden(true))
            // SwiftUI's own switch as well: the window's interaction alone still let the east button reach the player
            // as a Back press.
            .modifier(GamepadEventsToGame())
    }

    /// An on-screen control a controller must never reach: touch only.
    func touchOnlyControl() -> some View {
        focusable(false).focusEffectDisabled()
    }

    /// A round on-screen control drawn as a tap target instead of a `Button`, so there is nothing a controller can
    /// press: a tap gesture, never focusable, and still a button to VoiceOver (whose activation goes through
    /// `accessibilityAction`).
    func touchOnlyTapTarget() -> some View {
        touchOnlyControl()
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
    }
}
