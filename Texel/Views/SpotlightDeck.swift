import SwiftUI

/// The "Jump back in" rows as a wheel: they follow the finger over any number of games and run on when let go, further
/// the faster the swipe was. A gentle swipe still moves one game.
final class DeckWheel {
    /// Where the deck is on screen. While it turns, its view's own state already holds where it will stop.
    private(set) var shown: Double = 0
    /// Counts turns, so the end of one that was interrupted is told from the end of the latest.
    var turn = 0

    func passes(_ position: Double) { shown = position }

    /// How many more games a wheel let go at `speed` games a second runs on.
    static func coast(_ speed: Double) -> Double {
        let v = min(max(speed, -16), 16)
        return v * (0.2 + 0.02 * abs(v))
    }

    /// The game a wheel let go at `at` stops on, having been taken hold of at `from`.
    static func landing(from: Double, at: Double, speed: Double, last: Double) -> Double {
        let start = from.rounded(), moved = at - from, end = (at + coast(speed)).rounded()
        var target = end
        if end == start {
            if (moved > 0.02 && speed > 1) || (moved > 0.2 && speed > -0.5) { target = start + 1 }
            else if (moved < -0.02 && speed < -1) || (moved < -0.2 && speed < 0.5) { target = start - 1 }
        }
        return min(max(target, 0), max(last, 0))
    }

    /// Slows evenly from the finger's speed to a stop `way` games on, without a bounce.
    static func spin(way: Double, speed: Double) -> Animation {
        guard way * speed > 0 else { return .interpolatingSpring(mass: 1, stiffness: 81, damping: 18, initialVelocity: 0) }
        let pull = min(max(speed / way, abs(way) < 1.5 ? 5 : 2), 12.5)
        return .interpolatingSpring(mass: 1, stiffness: pull * pull, damping: 2 * pull, initialVelocity: speed / way)
    }
}

/// The same for the rows that scroll natively: the system's own glide, shortened so a casual flick doesn't run past
/// several games, and resting on a game.
struct WheelScroll: ScrollTargetBehavior {
    /// From one game to the next, in points.
    let step: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let start = context.originalTarget.rect.origin.x
        let games = (target.rect.origin.x - start) / max(step, 1)
        let far = abs(games)
        var count = (far <= 1 ? far : 1 + (far - 1) * 0.6).rounded()
        if count == 0 && far > 0.2 { count = 1 }
        target.rect.origin.x = start + (games < 0 ? -count : count) * step
        ViewAlignedScrollTargetBehavior(limitBehavior: .never).updateTarget(&target, context: context)
    }
}

/// Landscape "Jump back in" layouts other than the spotlight row: book stacks, cinema and spines.
///
/// `position` is where the deck is, in games (1.4 is 40% of the way from the second game to the third). It is the
/// view's animatable data, so a drag sets it directly and the spring that settles it is played through `body` frame
/// by frame: every card's place, size, angle and order is worked out from it, and moves continuously.
struct SpotlightDeck: View, Animatable {
    enum Style: String, CaseIterable, Identifiable {
        case spotlight, stacks, cinema, spines
        var id: String { rawValue }
        static let key = "home.landscapeStyle"

        var title: String {
            switch self {
            case .spotlight: "Spotlight row"
            case .stacks: "Book stacks"
            case .cinema: "Cinema"
            case .spines: "Spines"
            }
        }

        /// How far a finger moves for one game.
        var step: CGFloat {
            switch self {
            case .spotlight: 400
            case .stacks: 190
            case .cinema: 150
            case .spines: 130
            }
        }
    }

    var position: Double
    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    let style: Style
    let games: [Game]
    let width: CGFloat
    let height: CGFloat
    /// The console, title, facts and buttons for a game.
    let info: (Game, CGFloat) -> AnyView
    let open: (Game) -> Void
    let select: (Int) -> Void
    /// Where the deck is going, while it turns: `position` is then on its way there.
    var goal: Double? = nil
    /// Told where the deck is, frame by frame.
    var wheel: DeckWheel? = nil

    private var current: Int { min(max(Int(position.rounded()), 0), games.count - 1) }
    /// 1 when the deck rests on a game, 0 halfway between two: details fade out and back in as a game changes.
    private var settled: Double { resting(2.4) }

    /// Games that fly past on the way to another keep their details to themselves.
    private func resting(_ quickness: Double) -> Double {
        if let goal, abs(goal - position) > 1.5 { return 0 }
        return max(0, 1 - abs(position - position.rounded()) * quickness)
    }

    var body: some View {
        let _ = wheel?.passes(position)
        ZStack(alignment: .topLeading) {
            if !games.isEmpty {
                switch style {
                case .stacks: stacks
                case .cinema: cinema
                case .spines: spines
                case .spotlight: EmptyView()
                }
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        // A light tick for every game that passes the front.
        .sensoryFeedback(.selection, trigger: wheel == nil ? 0 : current)
    }

    // MARK: Pieces

    private func art(_ game: Game, _ w: CGFloat, _ h: CGFloat, radius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return GameArtwork(game: game, showsTitle: false, art: .wide, isMixedGrid: true)
            .aspectRatio(contentMode: .fill)
            .frame(width: w, height: h)
            .clipShape(shape)
            .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.06)],
                                                         startPoint: .top, endPoint: .bottom), lineWidth: 1) }
    }

    /// A shadow cast by a plain rounded shape behind a card: cheap to redraw as the card moves, unlike a shadow
    /// worked out from the picture's own pixels every frame.
    private func lift(_ radius: CGFloat, opacity: Double, radius blur: CGFloat, y: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.black)
            .shadow(color: .black.opacity(opacity), radius: blur, y: y)
    }

    /// Darkens a card further back: a black layer's opacity, cheaper per frame than a brightness filter.
    private func dimmer(_ radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.black).allowsHitTesting(false)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

    // MARK: Book stacks

    /// The game in front heads a stack on the left, earlier games' edges showing behind it up and to the left. Its
    /// details and buttons sit in the open space beside it. The games to come lean away in a stack on the right; a
    /// swipe brings the nearest across onto the front of the left stack.
    private var stacks: some View {
        let w = min(width * 0.34, 330), h = w * 9 / 16
        let x0: CGFloat = 20 + 3 * 14, y0: CGFloat = 44
        let small: CGFloat = 0.58
        let rx = width - w * small - 3 * 22 - 28
        let infoX = x0 + w + 26
        return ZStack(alignment: .topLeading) {
            // Only the cards that can show: the rest are fully faded, and drawing them costs every frame.
            ForEach(Array(games.enumerated()).filter { abs(Double($0.offset) - position) < 4.2 }, id: \.element.id) { index, game in
                let t = stackPlace(Double(index) - position, x0: x0, y0: y0, rx: rx, small: small)
                art(game, w, h)
                    .overlay { dimmer(16).opacity(-t.dim) }
                    .background { lift(16, opacity: 0.5, radius: 14, y: 10) }
                    .scaleEffect(t.scale, anchor: .topLeading)
                    .rotation3DEffect(.degrees(t.angle), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.5)
                    .offset(x: t.x, y: t.y)
                    .opacity(t.opacity)
                    .zIndex(t.z)
                    .onTapGesture { index == current ? open(game) : select(index) }
                    .accessibilityElement()
                    .accessibilityLabel(game.displayTitle)
                    .accessibilityAddTraits(.isButton)
            }
            info(games[current], 24)
                .frame(width: max(160, rx - infoX - 18), alignment: .leading)
                .offset(x: infoX, y: y0 + 8)
                // Gone before the crossing card reaches it, and under that card (110) if it isn't.
                .opacity(resting(5))
                .allowsHitTesting(resting(5) > 0.5)
                .zIndex(105)
            if current < games.count - 1 {
                Text("Up next ›".localized.uppercased())
                    .font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(1.5)
                    .foregroundStyle(.white.opacity(0.55))
                    // Clear of the leaning card above it, whose near edge hangs lower than its far one.
                    .offset(x: rx + 4, y: min(y0 + h * small + 54, height - 16))
                    .opacity(resting(5))
                    .zIndex(40)
                    .onTapGesture { select(current + 1) }
            }
        }
    }

    private struct Place {
        var x: CGFloat, y: CGFloat, scale: CGFloat, angle: Double, dim: Double, opacity: Double, z: Double
    }

    /// Where a card sits `d` games from the front: behind the front card (d < 0), crossing from the right stack to
    /// the front (0 < d < 1), or in the right stack (d >= 1).
    private func stackPlace(_ d: Double, x0: CGFloat, y0: CGFloat, rx: CGFloat, small: CGFloat) -> Place {
        func left(_ k: Double) -> Place {
            Place(x: x0 - CGFloat(k) * 14, y: y0 - CGFloat(k) * 10, scale: 1 - CGFloat(k) * 0.03, angle: 0,
                  dim: -min(k, 4) * 0.13, opacity: k <= 3 ? 1 : max(0, 4 - k), z: 100 - k * 10)
        }
        func right(_ j: Double) -> Place {
            Place(x: rx + CGFloat(j) * 22, y: y0 + 22 - CGFloat(j) * 12, scale: small * (1 - CGFloat(j) * 0.05),
                  angle: -28, dim: -0.05 - min(j, 4) * 0.15, opacity: j <= 3 ? 1 : max(0, 4 - j), z: 50 - j * 10)
        }
        if d <= 0 { return left(-d) }
        if d >= 1 { return right(d - 1) }
        // On its way onto the front of the left stack: above everything while it travels.
        let a = left(0), b = right(0), t = CGFloat(d)
        return Place(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t), scale: lerp(a.scale, b.scale, t),
                     angle: b.angle * d, dim: b.dim * d, opacity: 1, z: 110)
    }

    // MARK: Cinema

    /// The game's art fills the screen behind (SpotlightBackdrop draws it, edge to edge); its details sit over it on
    /// the left. The other games run along a filmstrip on the right, the chosen one ringed.
    private var cinema: some View {
        // Two covers and the edge of a third beside the details on a phone. The one in front is 4% larger; its ring does
        // most of the work of marking it.
        let tw: CGFloat = min(max(width * 0.27, 170), 240), th: CGFloat = tw * 9 / 16, gap: CGFloat = 14
        let stripX = width * 0.5, stripY = height - th - 18
        return ZStack(alignment: .topLeading) {
            info(games[current], 28)
                .frame(width: width * 0.44, alignment: .leading)
                .offset(x: 20, y: height * 0.2)
                .opacity(settled)
            ForEach(Array(games.enumerated()).filter { abs(Double($0.offset) - position) < 4.5 }, id: \.element.id) { index, game in
                let d: Double = Double(index) - position
                // The one in front grows to the right and has a ring (4 points out, scaled with it): those after it
                // move over by as much, so the gap stays the same.
                let room: CGFloat = CGFloat(min(1, max(0, d))) * (tw * Self.filmGrowth + 4 * (1 + Self.filmGrowth))
                filmThumb(game, index: index, d: d, w: tw, h: th, x: stripX + CGFloat(d) * (tw + gap) + room, y: stripY)
            }
        }
    }

    /// How much larger the filmstrip's front tile is than the others.
    private static let filmGrowth: CGFloat = 0.04

    /// One filmstrip thumbnail (its own function: inline, the expression was too much for the compiler).
    private func filmThumb(_ game: Game, index: Int, d: Double, w: CGFloat, h: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        let near: Double = max(0, 1 - abs(d))
        // Games already passed slide out to the left and fade, gone before the next game's details are back.
        let fade: Double = d < -0.3 ? max(0, 1 + (d + 0.3) * 3.3) : 1
        let ring = RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Theme.brand, lineWidth: 2)
            .padding(-4)
            .opacity(near)
        return art(game, w, h, radius: 12)
            .overlay { ring }
            .overlay { dimmer(12).opacity((1 - near) * 0.12) }
            .background { lift(12, opacity: 0.45, radius: 8, y: 5) }
            .scaleEffect(1 + Self.filmGrowth * CGFloat(near), anchor: .bottomLeading)
            .offset(x: x, y: y)
            .opacity(fade)
            .onTapGesture { index == current ? open(game) : select(index) }
            .accessibilityElement()
            .accessibilityLabel(game.displayTitle)
            .accessibilityAddTraits(.isButton)
    }

    // MARK: Spines

    /// How an open book is laid out: its cover whole at the left, the words beside it.
    private struct OpenBook {
        let width: CGFloat
        /// The whole width for a game without a cover, whose pattern fills the book.
        let cover: CGFloat
        let words: CGFloat

        init(game: Game, width: CGFloat, height: CGFloat) {
            self.width = width
            // The picture GameArtwork picks for this space.
            let image = CoverFiles.hasAny(for: game)
                ? CoverFiles.image(for: game, preferring: .wide, fitting: ArtKind.wide.aspectRatio(), in: width / max(height, 1)) : nil
            let shape = image.map { $0.size.width / max($0.size.height, 1) }
            cover = shape.map { min(width, height * $0) } ?? width
            // Never too narrow for Play and the two buttons beside it.
            words = min(max(width - cover - 28, min(220, width * 0.6)), width * 0.66)
        }

        var shadeFrom: CGFloat { max(0, min(cover, width - words - 14 - 18)) }
        /// How far into the picture a book this wide looks: a closed one shows the middle of the cover.
        func offset(window: CGFloat) -> CGFloat { min(max(cover / 2 - window / 2, 0), max(width - window, 0)) }
    }

    /// The picture always as large as the open book, seen through a book as wide as it is now: opening uncovers more.
    private func spineArt(_ game: Game, book: OpenBook, window: CGFloat, height h: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return GameArtwork(game: game, showsTitle: false, art: .wide, isMixedGrid: true, standing: .leading)
            .frame(width: book.width, height: h)
            .offset(x: -book.offset(window: window))
            .frame(width: window, height: h, alignment: .leading)
            .clipShape(shape)
            .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.38), .white.opacity(0.06)],
                                                         startPoint: .top, endPoint: .bottom), lineWidth: 1) }
    }

    /// The other games stand as slim spines with their titles up them; the chosen one opens out wide like a book
    /// drawn from the shelf, its details beside its art. Swiping opens the next spine as this one closes; the others
    /// stand still, but for the shelf's own slow slide when it is longer than the screen.
    private var spines: some View {
        let spine: CGFloat = 44, gap: CGFloat = 8
        let openWidth = min(width * 0.54, 470), h = height - 10
        let last = Double(games.count - 1)
        let at = min(max(position, 0), last)
        // One book's worth of opening is shared by two neighbours, so the widths always add up to the same.
        let widths = games.indices.map { spine + (openWidth - spine) * CGFloat(max(0, 1 - abs(Double($0) - at))) }
        var xs: [CGFloat] = []
        var x: CGFloat = 0
        for w in widths { xs.append(x); x += w + gap }
        let beyond = max(0, x - gap - (width - 40))
        // Pulled past either end, the whole shelf gives a little.
        let shift = 20 - beyond * CGFloat(at / max(last, 1)) - CGFloat(position - at) * 60
        return ZStack(alignment: .topLeading) {
            ForEach(Array(games.enumerated()), id: \.element.id) { index, game in
                let w = widths[index]
                let e = Double((w - spine) / (openWidth - spine))
                let book = OpenBook(game: game, width: openWidth, height: h)
                ZStack(alignment: .topLeading) {
                    spineArt(game, book: book, window: w, height: h)
                        .overlay { dimmer(16).opacity((1 - e) * 0.35) }
                        .allowsHitTesting(false)
                    // Darker only under the words: the cover keeps its own colours.
                    LinearGradient(stops: [.init(color: .clear, location: book.shadeFrom / openWidth),
                                           .init(color: .black.opacity(0.5), location: min(1, (book.shadeFrom + 18) / openWidth))],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: openWidth, height: h)
                        .frame(width: w, height: h, alignment: .trailing)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .opacity(e)
                        .allowsHitTesting(false)
                    // The title up the spine, read bottom to top as on a book's spine.
                    Text(game.displayTitle)
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .frame(width: h - 28, alignment: .leading)
                        .rotationEffect(.degrees(-90))
                        .frame(width: spine, height: h)
                        .foregroundStyle(.white)
                        .opacity(max(0, 1 - e * 2.5))
                        .allowsHitTesting(false)
                    if e > 0.6 {
                        info(game, 21)
                            .frame(width: book.words, alignment: .leading)
                            .padding(.trailing, 14)
                            .frame(width: w, height: h, alignment: .trailing)
                            .opacity(pow((e - 0.6) / 0.4, 2))
                    }
                }
                .frame(width: w, height: h)
                .background { lift(16, opacity: 0.5, radius: 12, y: 8) }
                // Only the book itself takes a tap, not the part of its picture that is cut off.
                .contentShape(Rectangle())
                .offset(x: xs[index] + shift, y: 4)
                .zIndex(e)
                .onTapGesture { index == current ? open(game) : select(index) }
                .accessibilityLabel(game.displayTitle)
            }
        }
    }
}
