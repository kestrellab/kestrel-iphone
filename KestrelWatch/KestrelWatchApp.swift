import SwiftUI
import WatchKit

/// Kestrel Lab on Apple Watch: handheld and 8-bit console games sent from the iPhone app, in the phone's colour theme.
@main
struct KestrelWatchApp: App {
    @State private var library = WatchLibrary()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                WatchGameList()
            }
            .environment(library)
            .tint(library.theme.accent)
        }
    }
}

struct WatchGameList: View {
    @Environment(WatchLibrary.self) private var library

    var body: some View {
        let theme = library.theme
        List {
            header(theme)
                .listRowBackground(Color.clear)
            if library.games.isEmpty {
                empty(theme)
                    .listRowBackground(Color.clear)
            }
            ForEach(library.games) { game in
                NavigationLink(value: game) {
                    GameCard(game: game, theme: theme)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 3, leading: 2, bottom: 3, trailing: 2))
                .swipeActions {
                    Button(role: .destructive) { library.delete(game) } label: { Label("Delete", systemImage: "trash") }
                }
            }
        }
        .listStyle(.plain)
        .containerBackground(for: .navigation) { theme.background }
        .navigationDestination(for: WatchLibrary.Game.self) { game in
            WatchGameView(game: game, theme: theme)
        }
        .onAppear { library.reload() }
    }

    private func header(_ theme: WatchTheme) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.brand)
            Text("Kestrel")
                .font(WatchTheme.display(18, weight: .heavy))
                .foregroundStyle(theme.brand)
            Spacer()
            if !library.games.isEmpty {
                Text("\(library.games.count)")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 2)
    }

    private func empty(_ theme: WatchTheme) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "iphone.and.arrow.forward")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(theme.brand)
            Text("No games yet").font(WatchTheme.display(15))
            Text("On your iPhone, open a game in Kestrel Lab and tap Send to Apple Watch.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card.opacity(0.8), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// A game in the list: its cover, title and console on a raised card with the theme's hairline.
private struct GameCard: View {
    let game: WatchLibrary.Game
    let theme: WatchTheme

    var body: some View {
        HStack(spacing: 10) {
            cover
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(game.title)
                    .font(WatchTheme.display(14, weight: .semibold))
                    .lineLimit(2)
                    .foregroundStyle(.white)
                Text(game.system.shortName)
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(theme.brand.opacity(0.85), in: Capsule())
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(theme.card.opacity(0.85), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 0.6)
        }
    }

    @ViewBuilder
    private var cover: some View {
        if let url = game.cover, let image = UIImage(contentsOfFile: url.path) {
            Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                theme.brand
                Text(game.system.shortName)
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.6)
            }
        }
    }
}
