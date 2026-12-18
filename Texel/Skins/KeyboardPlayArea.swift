import SwiftUI

/// The home computers' keyboard skin, for games played mostly from the keyboard (adventures, strategy, text games):
/// the game picture with a full keyboard (`ComputerKeyboard`, arrow keys included) in place of a pad. Upright, the
/// picture sits at the top and the keyboard fills the space under it; sideways, the picture fills the screen and the
/// keyboard is docked along the bottom over it.
struct KeyboardPlayArea<Picture: View>: View {
    let size: CGSize
    let landscape: Bool
    let aspect: CGFloat
    let system: GameSystem
    let input: ComputerInput
    @ViewBuilder let picture: (CGSize) -> Picture

    var body: some View {
        if system == .appleII {
            AppleIIPlayArea(size: size, landscape: landscape, aspect: aspect, input: input, picture: picture)
        } else if landscape {
            ZStack(alignment: .bottom) {
                picture(size)
                    .frame(width: size.width, height: size.height)
                ComputerKeyboard(system: system, input: input)
                    .frame(maxWidth: 940)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }
            .frame(width: size.width, height: size.height)
        } else {
            let safeAspect = aspect.isFinite && aspect > 0 ? aspect : 4.0 / 3
            // The picture as wide as the screen, but never so tall that the keyboard has no room.
            let pictureHeight = min(size.width / safeAspect, size.height * 0.5)
            VStack(spacing: 0) {
                picture(CGSize(width: size.width, height: pictureHeight))
                    .frame(width: size.width, height: pictureHeight)
                    .padding(.top, 54)
                Spacer(minLength: 8)
                ComputerKeyboard(system: system, input: input)
                    .padding(.horizontal, 6)
                Spacer(minLength: 8)
            }
            .frame(width: size.width, height: size.height)
            .background(Color.black)
        }
    }
}
