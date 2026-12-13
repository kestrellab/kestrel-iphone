import Foundation

/// Why a 3DS game didn't start, in plain words. The 3DS core (Azahar) reports the reason as an on-screen message
/// while loading (citra_libretro.cpp, do_load_game); without this the player only saw "The core couldn't open this
/// game."
enum ThreeDSLoadProblem {
    /// `int texel_azahar_load_error(char *detail, size_t capacity)` (core patch azahar-0014): the reason code of the
    /// core's last load failure, 0 for none, and a technical detail for the log.
    typealias CoreFunction = @convention(c) (UnsafeMutablePointer<CChar>?, Int) -> Int32

    /// The core's own reason for its last load failure, or nil when nothing failed or the core predates azahar-0014.
    static func fromCore(_ function: CoreFunction) -> String? {
        var buffer = [CChar](repeating: 0, count: 512)
        let code = function(&buffer, buffer.count)
        guard code != 0 else { return nil }
        NSLog("texel-emu 3DS load error %d: %@", code, String(cString: buffer))
        switch code {
        case 1: return "Kestrel Lab couldn't read this game's file. Delete the game from your library and add it again.".localized
        case 2: return "This .cia couldn't be prepared for playing. Delete the game from your library and add it again.".localized
        case 3: return "This file isn't a 3DS game the emulator can open. Use a .3ds, .cci, .cxi, .cia or .3dsx file.".localized
        case 4: return "This game is still encrypted. Add the keys from your own 3DS (aes_keys.txt) in Settings › System files, then add the game again.".localized
        case 5: return "This 3DS file is damaged or isn't a game. Copy the game again from your console, then add it.".localized
        case 6: return "This is a Game Boy Advance Virtual Console title, which the 3DS emulator can't run.".localized
        case 7: return "This game's file is incomplete or damaged. Copy the game again from your console, then add it.".localized
        case 8: return "This game needs a New 3DS. Quit and reopen Kestrel Lab, then try again.".localized
        case 9: return "This file is an update or extra content, not the game itself. Add the game first, then add this file after it.".localized
        case 10: return "The graphics couldn't start for this game. Quit and reopen Kestrel Lab, then try again.".localized
        default: return String(format: "The 3DS emulator couldn't start this game (error %d). Add the game again; if it still doesn't start, send a report.".localized, code)
        }
    }

    static func explain(_ coreMessage: String?, fileName: String) -> String? {
        let ext = (fileName as NSString).pathExtension.lowercased()
        guard let raw = coreMessage?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            // The core said nothing: the most common cause by file type.
            if ext == "cia" {
                return "This .cia file couldn't be opened. If it's encrypted, add the keys from your own 3DS (aes_keys.txt) in Settings › System files, then add the game again: Kestrel Lab decrypts it as it's added.".localized
            }
            return nil
        }
        let message = raw.lowercased()
        if message.contains("decrypt") || message.contains("encrypted") {
            return "This game is still encrypted. Add the keys from your own 3DS (aes_keys.txt, and seeddb.bin for newer games) in Settings › System files, then add the game again: Kestrel Lab decrypts it as it's added. A copy decrypted on your console works too.".localized
        }
        if message.contains("gba virtual console") {
            return "This is a Game Boy Advance Virtual Console title, which the 3DS emulator can't run.".localized
        }
        if message.contains("format is not supported") {
            return String(format: "The 3DS emulator doesn't recognise this file (.%@). Use a decrypted .3ds, .cci, .cxi, .cia or .3dsx file.".localized, ext.isEmpty ? "?" : ext)
        }
        if message.contains("system archive") || message.contains("system files") {
            return "This game needs 3DS system data (such as the shared fonts) that isn't installed, so it can't start yet.".localized
        }
        if message.contains("system mode") || message.contains("rom metadata") || message.contains("obtain loader") {
            return "The 3DS emulator couldn't read this game's header. The file may be damaged or incomplete: try copying it again from your console.".localized
        }
        if message.contains("failed to load rom") {
            return "The 3DS emulator couldn't load this game. The file may be damaged, incomplete, or an update or DLC rather than the game itself.".localized
        }
        return nil
    }
}
