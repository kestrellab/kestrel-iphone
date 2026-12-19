import UIKit

/// A view a game's frames can go to. When the player's layout changes (the Apple II's keyboard opening with its game, for
/// one), the old layout's view and the new one's exist together for a moment, and SwiftUI may update the old one last.
/// The newest view on screen gets the frames whatever the order, or they would go to a view about to disappear and the
/// new screen would stay black.
class PictureSurfaceView: UIView {
    /// Which of the game's pictures the view shows: the phone's, its second one (a DS screen) or the TV's.
    enum Role { case main, second, tv }

    private static var made = 0
    private let number: Int
    private var role: Role?
    /// Called when the view comes on screen: the moment a new one takes over.
    var cameOnScreen: (() -> Void)?

    override init(frame: CGRect) {
        Self.made += 1
        number = Self.made
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Whether this view should get the frames that go to `current` now.
    func takesOver(from current: CALayer?, as role: Role) -> Bool {
        let changedRole = self.role != nil && self.role != role
        self.role = role
        guard !changedRole, let owner = current?.delegate as? PictureSurfaceView, owner !== self,
              owner.role == role, owner.window != nil else { return true }
        return window != nil && number > owner.number
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { cameOnScreen?() }
    }
}
