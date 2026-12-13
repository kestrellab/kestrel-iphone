import Foundation

// A 3DS game's update and DLC from its page (`GameAddOnsView`): the same `install` as Add games, after checking the
// picked .cia belongs to this game, plus what is installed and taking it off again.

extension N3DSPackage {
    /// The title folder `<category>/<low half of the game's ID>` in the core's virtual SD card, when it has content.
    private static func installedTitle(_ category: String, forGame base: UInt64, userDirectory: URL) -> URL? {
        let low = String(format: "%08x", UInt32(base & 0xFFFF_FFFF))
        for root in sdmcTitleRoots(userDirectory) {
            let folder = root.appending(path: "\(category)/\(low)", directoryHint: .isDirectory)
            if FileManager.default.fileExists(atPath: folder.appending(path: "content").path) { return folder }
        }
        return nil
    }

    /// The installed DLC's title folder for a game, when DLC is installed (a 3DS game has one DLC title holding all of it).
    static func installedAddOnContent(forGame base: UInt64, userDirectory: URL = coreUserDirectory) -> URL? {
        installedTitle("0004008c", forGame: base, userDirectory: userDirectory)
    }

    /// Takes the game's update, or its DLC, out of the virtual SD card. The game's save stays.
    static func remove(_ slot: AddOnSlot, forGame base: UInt64, userDirectory: URL = coreUserDirectory) {
        let folder = slot == .update ? installedUpdate(forGame: base, userDirectory: userDirectory)
            : installedAddOnContent(forGame: base, userDirectory: userDirectory)
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    /// Checks that a .cia is `slot` content for the game whose title ID is `base`. Compares the low half of the IDs, so
    /// an update installs for a demo's full game ID the same way the console matches them.
    static func check(_ file: URL, as slot: AddOnSlot, forGame base: UInt64) throws {
        guard file.pathExtension.lowercased() == "cia" else {
            throw AddOnMismatch.wrongType("Pick a .cia file: 3DS updates and DLC come as .cia packages.".localized)
        }
        guard let kind = kind(of: file) else { throw AddOnMismatch.unreadable }
        switch (kind, slot) {
        case (.game, _): throw AddOnMismatch.isGame(slot)
        case (.unusable, _): throw AddOnMismatch.wrongType("This file isn't a 3DS update or DLC Kestrel Lab can install.".localized)
        case (.addOn, .update), (.update, .dlc): throw AddOnMismatch.wrongKind(slot)
        case (.update(let owner), .update), (.addOn(let owner), .dlc):
            guard owner & 0xFFFF_FFFF == base & 0xFFFF_FFFF else { throw AddOnMismatch.otherGame(slot) }
        }
    }

    /// Adds a picked .cia as the game's update or DLC, as Add games installs one (decrypted first with the player's own
    /// keys when it needs it). Blocks; call it off the main thread. The picked file stays where it was.
    static func add(picked: URL, as slot: AddOnSlot, forGame base: UInt64, progress: @escaping (Double) -> Void) throws {
        try AddOnInstall.withPickedItem(picked) { file in
            try check(file, as: slot, forGame: base)
            if isComplete(file) == false {
                throw AddOnInstall.Message(String(format: "%@ is incomplete or damaged: it's shorter than its own header says. Copy it again.".localized, file.lastPathComponent))
            }
            try install(file)
            progress(1)
        }
    }
}
