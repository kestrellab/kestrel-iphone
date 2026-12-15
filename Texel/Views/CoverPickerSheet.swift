import PhotosUI
import SwiftUI

struct ArtworkSelection: Identifiable {
    let id: Game.ID
    let slot: ArtKind
}

struct ChangeArtworkButton: View {
    let game: Game
    let slot: ArtKind
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var body: some View {
        Button("Change artwork", systemImage: "photo.on.rectangle") {
            app.artworkSelection = ArtworkSelection(id: game.id, slot: slot)
        }
        if game.coverUpdatedAt != nil, !game.isDemo {
            Button("Reset to automatic artwork", systemImage: "arrow.uturn.backward") {
                let game = game
                Task { _ = await library.resetArt(for: game) }
            }
        }
    }
}

/// A game's artwork slots can be chosen independently from the catalog or Photos.
struct CoverPickerSheet: View {
    let game: Game
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var slot: ArtKind
    @State private var choices: [ArtKind: [CoverArt.Option]] = [:]
    @State private var failedThumbnails: Set<URL> = []
    @State private var selectedSources: [ArtKind: URL] = [:]
    @State private var applying: URL?
    @State private var loadingPhoto = false
    @State private var showSaveError = false
    @State private var photo: PhotosPickerItem?
    @State private var resetting = false
    @State private var resetNote: String?
    /// The name in the search field, and the one last searched for (nil: the game's own name).
    @State private var searchText = ""
    @State private var searchedName: String?
    @FocusState private var searchFocused: Bool

    init(game: Game, initialSlot: ArtKind = .wide) {
        self.game = game
        _slot = State(initialValue: initialSlot)
    }

    private var currentImage: UIImage? {
        guard let current = library.games.first(where: { $0.id == game.id }) else { return nil }
        if slot == .wide || slot == .portrait {
            return CoverFiles.image(for: current, preferring: slot, fitting: slot.aspectRatio())
        }
        return CoverFiles.image(for: current, exactly: slot)
    }

    private var slotNote: String {
        switch slot {
        case .wide: "Used for the featured game and wide library tiles."
        case .portrait: "Used for the other quick-play covers and portrait library tiles."
        case .box: "Shown when one console is selected."
        case .hero: "A panoramic background used when a game has no cover."
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        if let currentImage {
                            Image(uiImage: currentImage).resizable().scaledToFit()
                                .frame(width: 76, height: 60)
                                .background(.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 6))
                                .accessibilityLabel("Current \(slot.label.localized.lowercased()) artwork")
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(game.title).font(Theme.display(19)).lineLimit(2)
                            Text(game.system.name).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 2)
                        PhotosPicker(selection: $photo, matching: .images) {
                            Image(systemName: "photo.badge.plus")
                                .frame(width: 44, height: 44)
                                .background(.white.opacity(0.1), in: Circle())
                        }
                        .accessibilityLabel("Choose from Photos")
                        .disabled(applying != nil || loadingPhoto)
                    }
                    Picker("Artwork shape", selection: $slot) {
                        ForEach(ArtKind.allCases) { Text($0.label.localized).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padPicker("slot", style: .ring(cornerRadius: 9), selection: $slot, values: Array(ArtKind.allCases))
                    Text(slotNote.localized).font(.footnote).foregroundStyle(.secondary)
                    searchRow
                    resetRow
                    catalog
                }
                .padding(20)
            }
            .softScrollEdges()
            .navigationTitle("Artwork")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            // Left and right on the shape bar change the shape; A on a cover uses it; B closes.
            .padFocusScope("artwork", initial: "slot", suspended: showSaveError, back: { dismiss() })
        }
        .task(id: slot) { await load(slot) }
        .onAppear { if searchText.isEmpty { searchText = library.catalogTitle(for: game) } }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            let destination = slot
            loadingPhoto = true
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let cover = CoverFiles.normalized(data),
                   library.setArt(cover, kind: destination, for: game.id, custom: true) {
                    selectedSources[destination] = nil
                } else {
                    showSaveError = true
                }
                photo = nil
                loadingPhoto = false
            }
        }
        .alert("Couldn’t save artwork", isPresented: $showSaveError) {
            Button("OK") {}
        } message: {
            Text("Try the image again or choose another cover.")
        }
    }

    /// A name to look the artwork up by, for games whose file name the catalogs don't know.
    private var searchRow: some View {
        HStack(spacing: 10) {
            TextField("Name to search for", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit { search() }
                .accessibilityIdentifier("artworkSearchField")
            Button("Search") { search() }
                .buttonStyle(.bordered)
                .disabled(searchText.trimmingCharacters(in: .whitespaces).isEmpty)
                .padFocusable("search", cornerRadius: 8) { search() }
        }
    }

    /// Looks every shape up again under the typed name.
    private func search() {
        let name = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        searchFocused = false
        searchedName = name
        choices.removeAll()
        failedThumbnails.removeAll()
        let requested = slot
        Task { await load(requested) }
    }

    /// Drops the player's own picks for every shape and fetches the automatic artwork again.
    @ViewBuilder
    private var resetRow: some View {
        if library.games.first(where: { $0.id == game.id })?.coverUpdatedAt != nil || resetNote != nil {
            HStack(spacing: 10) {
                Button { resetArtwork() } label: {
                    Label("Reset to automatic artwork", systemImage: "arrow.uturn.backward")
                }
                .disabled(resetting || applying != nil || loadingPhoto)
                .padFocusable("reset", cornerRadius: 8) {
                    if !resetting && applying == nil && !loadingPhoto { resetArtwork() }
                }
                if resetting { ProgressView() }
            }
            if let resetNote { Text(resetNote.localized).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder
    private var catalog: some View {
        Text(slot == .box ? "Box art database" : "SteamGridDB")
            .font(.headline).accessibilityAddTraits(.isHeader)
        if let options = choices[slot] {
            let visible = options.filter { !failedThumbnails.contains($0.url) }
            if visible.isEmpty {
                if let searchedName {
                    Text("No artwork of this shape was found for “\(searchedName)”. Try a shorter name, or the one it has in another country.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("No choices loaded for this artwork. Search for another name, try again or choose from Photos.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button("Try again") { retry() }
                    .padFocusable("retry", cornerRadius: 8) { retry() }
            } else {
                if (slot == .wide && !visible.contains { $0.kind == .wide })
                    || (slot == .portrait && !visible.contains { $0.kind == .portrait }) {
                    Text("These covers come in other proportions. Kestrel Lab will fit the whole image into this tile.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                let minimum: CGFloat = slot == .portrait || slot == .box ? 124 : 190
                LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: 12)], spacing: 16) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, option in
                        choice(option, index: index)
                    }
                }
            }
        } else {
            HStack(spacing: 10) { ProgressView(); Text("Looking for artwork…") }
                .foregroundStyle(.secondary)
        }
    }

    private func choice(_ option: CoverArt.Option, index: Int) -> some View {
        let selected = selectedSources[slot] == option.url
        let preview = option.thumb.flatMap { failedThumbnails.contains($0) ? nil : $0 } ?? option.url
        return Button { apply(option, to: slot) } label: {
            VStack(alignment: .leading, spacing: 5) {
                AsyncImage(url: preview) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFit()
                    case .failure: Color.clear.onAppear { failedThumbnails.insert(preview) }
                    default: ProgressView()
                    }
                }
                .id(preview)
                .frame(maxWidth: .infinity)
                .frame(height: slot == .portrait || slot == .box ? 172 : 112)
                .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette).foregroundStyle(.black, Theme.v)
                            .padding(6)
                    }
                }
                .overlay { if applying == option.url { ProgressView().controlSize(.large) } }
                Text(option.kind.label.localized).font(.caption.weight(.semibold))
                if !option.region.isEmpty {
                    Text(option.region).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                } else if CoverArt.key(option.name) != CoverArt.key(game.title) {
                    Text(option.name).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(applying != nil || loadingPhoto)
        .accessibilityLabel("\(option.kind.label.localized) \(index + 1), \(option.name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("artworkOption.\(slot.rawValue).\(index)")
        .padFocusable("option-\(slot.rawValue)-\(option.url.absoluteString)", cornerRadius: 10) {
            if applying == nil && !loadingPhoto { apply(option, to: slot) }
        }
    }

    private func resetArtwork() {
        resetting = true
        resetNote = nil
        Task {
            defer { resetting = false }
            switch await library.resetArt(for: game) {
            case .found: resetNote = "Automatic artwork restored."
            case .noneFound: resetNote = "No automatic artwork found; the console's placeholder is shown."
            case .unreachable(let sources): resetNote = "Couldn’t reach \(sources). Your artwork wasn’t changed."
            }
            selectedSources.removeAll()
        }
    }

    private func retry() {
        let requested = slot
        choices[requested] = nil
        failedThumbnails.removeAll()
        Task { await load(requested) }
    }

    private func load(_ requested: ArtKind) async {
        guard choices[requested] == nil else { return }
        let name = searchedName
        let options = await CoverArt.shared.options(for: requested, originalName: name ?? game.originalName ?? game.title,
                                                    title: name ?? library.catalogTitle(for: game), system: game.system)
        // A newer search replaced this one while it was running.
        guard !Task.isCancelled, name == searchedName else { return }
        choices[requested] = options
    }

    private func apply(_ option: CoverArt.Option, to destination: ArtKind) {
        applying = option.url
        Task {
            if let data = await CoverArt.shared.download(option), library.setArt(data, kind: destination, for: game.id, custom: true) {
                selectedSources[destination] = option.url
            } else {
                showSaveError = true
            }
            applying = nil
        }
    }
}
