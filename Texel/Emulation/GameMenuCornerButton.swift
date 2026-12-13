import SwiftUI

/// The round menu button in the top corner of the players. It is a tap target, not a `Button`: on an iPad a controller's
/// south button could still press a `Button` marked unfocusable, so attacking in a game opened the menu at random. A
/// gesture has no primary action for a controller to trigger. See `ControllerEventsToGame`.
struct GameMenuCornerButton: View {
    let action: () -> Void

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 15, weight: .bold))
            .frame(width: 40, height: 40)
            .background(.black.opacity(0.45), in: Circle())
            .contentShape(Circle())
            .onTapGesture(perform: action)
            .touchOnlyTapTarget()
            .accessibilityLabel("Game menu")
            .accessibilityAction { action() }
    }
}

/// The round rewind button beside it, with a controller connected on consoles that rewind. A tap target for the same
/// reason: a controller press on it opened rewind (and, without Pro, the subscription screen) during play.
struct GameRewindCornerButton: View {
    let action: () -> Void

    var body: some View {
        Image(systemName: "backward.fill")
            .font(.system(size: 14, weight: .bold))
            .frame(width: 44, height: 44)
            .background(.black.opacity(0.45), in: Circle())
            .contentShape(Circle())
            .onTapGesture(perform: action)
            .touchOnlyTapTarget()
            .accessibilityLabel("Open rewind")
            .accessibilityAction { action() }
    }
}

/// Any other small round control over a running game (the Wii U's screen swap): touch only, like the menu button.
struct GameCornerTapButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Image(systemName: systemImage)
            .frame(width: 40, height: 40)
            .background(.black.opacity(0.45), in: Circle())
            .contentShape(Circle())
            .onTapGesture(perform: action)
            .touchOnlyTapTarget()
            .accessibilityLabel(label.localized)
            .accessibilityAction { action() }
    }
}
