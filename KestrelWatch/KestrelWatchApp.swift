import SwiftUI

/// Kestrel Lab on Apple Watch: Game Boy, Game Boy Color and Game Boy Advance games sent from the iPhone app.
@main
struct KestrelWatchApp: App {
    @State private var library = WatchLibrary()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                WatchGameList()
            }
            .environment(library)
        }
    }
}

struct WatchGameList: View {
    @Environment(WatchLibrary.self) private var library

    var body: some View {
        List {
            if library.games.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No games yet").font(.headline)
                    Text("On your iPhone, open a Game Boy, Game Boy Color or Game Boy Advance game in Kestrel Lab and tap Send to Apple Watch.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            }
            ForEach(library.games) { game in
                NavigationLink(value: game) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(game.title).font(.system(.body, design: .rounded, weight: .semibold)).lineLimit(2)
                        Text(game.system).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button(role: .destructive) { library.delete(game) } label: { Label("Delete", systemImage: "trash") }
                }
            }
        }
        .navigationTitle("Kestrel")
        .navigationDestination(for: WatchLibrary.Game.self) { game in
            WatchGameView(game: game)
        }
        .onAppear { library.reload() }
    }
}
