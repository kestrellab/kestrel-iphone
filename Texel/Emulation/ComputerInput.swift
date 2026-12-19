import Foundation
import GameController

/// The keyboard and mouse of a home computer (MSX, Commodore 64, Amiga, DOS). Only computer cores get one, so nothing
/// here runs for a console.
///
/// Keys arrive from the on-screen keyboard (`ComputerKeyboard`) and from a hardware keyboard (`GCKeyCode`s, through
/// `ControllerManager.onRawKey`), on the main thread. The cores read them two ways, so both are served: blueMSX polls the
/// libretro keyboard device every frame, and VICE, PUAE and DOSBox Pure take key events through the keyboard callback
/// they register (RETRO_ENVIRONMENT_SET_KEYBOARD_CALLBACK), which is called here on the emulation thread at the start of
/// each frame, never from the main thread.
final class ComputerInput {
    /// `retro_keyboard_event_t`: down, the RETROK key code, the character, the RETROKMOD modifiers.
    typealias KeyboardEvent = @convention(c) (Bool, UInt32, UInt32, UInt16) -> Void

    /// RETROK_LAST.
    static let keyCount = 512

    private let lock = NSLock()
    /// Keys held now (main thread writes, under the lock).
    private var held = [Bool](repeating: false, count: keyCount)
    /// Key changes since the last frame, in order.
    private var pending: [(code: UInt32, down: Bool)] = []
    /// What the core sees this frame: held keys, and keys pressed and released again within the frame (so a quick tap
    /// still reaches a core that only polls).
    private var frameKeys = [Bool](repeating: false, count: keyCount)
    /// Set by the core through the environment; called on the emulation thread only.
    var keyboardEvent: KeyboardEvent?
    /// AppleWin takes the typed character from the event, and reads a letter with Shift as a small one: the app works out
    /// the symbols and CAPS LOCK for it. Set before the game starts.
    var typesForAppleII = false
    private var capsLockDown = true

    /// The Apple II's CAPS LOCK, which starts down: early software reads capitals only.
    var capsLock: Bool { lock.withLock { capsLockDown } }

    /// Mouse movement waiting for the next frame, in mouse units.
    private var moveX: Float = 0
    private var moveY: Float = 0
    private var buttonHeld = (left: false, right: false)
    /// Frames a tap's click is still held, so a tap of a finger is a whole click for the core.
    private var clickFrames = (left: 0, right: 0)
    private var frameMove = (x: Int16(0), y: Int16(0))
    private var frameButtons = (left: false, right: false)

    // MARK: Main thread

    func setKey(_ code: UInt32, down: Bool) {
        // Key 0 is RETROK_UNKNOWN, which blueMSX polls for the keys it leaves unmapped.
        guard code > 0, Int(code) < Self.keyCount else { return }
        lock.withLock {
            guard held[Int(code)] != down else { return }
            held[Int(code)] = down
            if down, code == RetroKey.capsLock { capsLockDown.toggle() }
            pending.append((code, down))
        }
    }

    /// A hardware keyboard key. Returns false for keys a computer has no use for.
    @discardableResult
    func setHardwareKey(_ key: GCKeyCode, down: Bool) -> Bool {
        guard let code = Self.retroKey(for: key) else { return false }
        setKey(code, down: down)
        return true
    }

    func isHeld(_ code: UInt32) -> Bool {
        guard Int(code) < Self.keyCount else { return false }
        return lock.withLock { held[Int(code)] }
    }

    /// Moves the mouse by a finger's travel, already in mouse units.
    func moveMouse(x: Float, y: Float) {
        lock.withLock {
            moveX += x
            moveY += y
        }
    }

    func setMouseButton(right: Bool, down: Bool) {
        lock.withLock {
            if right { buttonHeld.right = down } else { buttonHeld.left = down }
        }
    }

    /// A whole click: down for a few frames, then up.
    func click(right: Bool) {
        lock.withLock {
            if right { clickFrames.right = 4 } else { clickFrames.left = 4 }
        }
    }

    /// Lets go of every key and button, for leaving the game or opening the menu.
    func releaseAll() {
        lock.withLock {
            for code in held.indices where held[code] {
                held[code] = false
                pending.append((UInt32(code), false))
            }
            buttonHeld = (false, false)
            clickFrames = (0, 0)
            moveX = 0
            moveY = 0
        }
    }

    // MARK: Emulation thread

    /// At the start of each frame, before the core reads input.
    func poll() {
        let events: [(code: UInt32, down: Bool)] = lock.withLock {
            let changes = pending
            pending.removeAll(keepingCapacity: true)
            frameKeys = held
            for change in changes where change.down { frameKeys[Int(change.code)] = true }
            let x = moveX.rounded(.towardZero), y = moveY.rounded(.towardZero)
            frameMove = (Int16(max(-32767, min(32767, x))), Int16(max(-32767, min(32767, y))))
            moveX -= x
            moveY -= y
            frameButtons = (buttonHeld.left || clickFrames.left > 0, buttonHeld.right || clickFrames.right > 0)
            clickFrames = (max(0, clickFrames.left - 1), max(0, clickFrames.right - 1))
            return changes
        }
        guard let keyboardEvent, !events.isEmpty else { return }
        if typesForAppleII {
            let shift = shiftHeld, capitals = capsLock || shift
            for event in events {
                var mods = modifiers
                if event.code >= 97 && event.code <= 122 { mods = capitals ? mods & ~0x01 : mods | 0x01 }
                let typed = Self.character(event.code, shifted: shift)
                keyboardEvent(event.down, event.code, shift ? Self.shiftedSymbols[typed] ?? typed : typed, mods)
            }
            return
        }
        for event in events {
            keyboardEvent(event.down, event.code, Self.character(event.code, shifted: shiftHeld), modifiers)
        }
    }

    /// The libretro keyboard device: 1 while the key is down this frame.
    func key(_ code: UInt32) -> Int16 {
        guard code > 0, Int(code) < Self.keyCount else { return 0 }
        return frameKeys[Int(code)] ? 1 : 0
    }

    /// The libretro mouse device: relative movement this frame, and the buttons.
    func mouse(_ id: UInt32) -> Int16 {
        switch id {
        case 0: frameMove.x
        case 1: frameMove.y
        case 2: frameButtons.left ? 1 : 0
        case 3: frameButtons.right ? 1 : 0
        default: 0
        }
    }

    private var shiftHeld: Bool { frameKeys[Int(RetroKey.leftShift)] || frameKeys[Int(RetroKey.rightShift)] }

    private var modifiers: UInt16 {
        var mods: UInt16 = 0
        if shiftHeld { mods |= 0x01 }
        if frameKeys[Int(RetroKey.leftControl)] || frameKeys[Int(RetroKey.rightControl)] { mods |= 0x02 }
        if frameKeys[Int(RetroKey.leftAlt)] || frameKeys[Int(RetroKey.rightAlt)] { mods |= 0x04 }
        if frameKeys[Int(RetroKey.leftSuper)] || frameKeys[Int(RetroKey.rightSuper)] { mods |= 0x08 }
        return mods
    }

    /// The character a key types, for cores that read it from the event: printable ASCII keys only.
    private static func character(_ code: UInt32, shifted: Bool) -> UInt32 {
        guard code >= 32 && code < 127 else { return code == RetroKey.returnKey ? 13 : 0 }
        if shifted, code >= 97 && code <= 122 { return code - 32 }
        return code
    }

    /// What Shift types on the Apple IIe's symbol keys (the US layout).
    private static let shiftedSymbols: [UInt32: UInt32] = {
        let plain = Array("1234567890-=[]\\;',./`".utf8), shifted = Array("!@#$%^&*()_+{}|:\"<>?~".utf8)
        return Dictionary(uniqueKeysWithValues: zip(plain, shifted).map { (UInt32($0), UInt32($1)) })
    }()

    // MARK: Hardware keyboard

    /// A GameController key (a USB HID usage) as a libretro RETROK code.
    static func retroKey(for key: GCKeyCode) -> UInt32? {
        let usage = Int(key.rawValue)
        switch usage {
        case 4...29: return UInt32(97 + usage - 4) // a to z
        case 30...38: return UInt32(49 + usage - 30) // 1 to 9
        case 39: return 48 // 0
        case 58...69: return UInt32(282 + usage - 58) // F1 to F12
        case 89...97: return UInt32(257 + usage - 89) // keypad 1 to 9
        default: return hidMap[usage]
        }
    }

    private static let hidMap: [Int: UInt32] = [
        40: RetroKey.returnKey, 41: RetroKey.escape, 42: 8, 43: 9, 44: 32, 45: 45, 46: 61, 47: 91, 48: 93, 49: 92, 50: 35,
        51: 59, 52: 39, 53: 96, 54: 44, 55: 46, 56: 47, 57: 301, 70: 316, 71: 302, 72: 19, 73: 277, 74: 278, 75: 280,
        76: 127, 77: 279, 78: 281, 79: 275, 80: 276, 81: 274, 82: 273, 83: 300, 84: 267, 85: 268, 86: 269, 87: 270,
        88: 271, 98: 256, 99: 266, 100: 323, 103: 272,
        224: RetroKey.leftControl, 225: RetroKey.leftShift, 226: RetroKey.leftAlt, 227: RetroKey.leftSuper,
        228: RetroKey.rightControl, 229: RetroKey.rightShift, 230: RetroKey.rightAlt, 231: RetroKey.rightSuper,
    ]
}

/// The libretro key codes (RETROK_*) the frontend itself names.
enum RetroKey {
    static let backspace: UInt32 = 8
    static let tab: UInt32 = 9
    static let returnKey: UInt32 = 13
    static let escape: UInt32 = 27
    static let space: UInt32 = 32
    static let delete: UInt32 = 127
    static let up: UInt32 = 273
    static let down: UInt32 = 274
    static let right: UInt32 = 275
    static let left: UInt32 = 276
    static let insert: UInt32 = 277
    static let home: UInt32 = 278
    static let end: UInt32 = 279
    static let pageUp: UInt32 = 280
    static let pageDown: UInt32 = 281
    static func f(_ number: Int) -> UInt32 { UInt32(281 + number) }
    static let capsLock: UInt32 = 301
    static let rightShift: UInt32 = 303
    static let leftShift: UInt32 = 304
    static let rightControl: UInt32 = 305
    static let leftControl: UInt32 = 306
    static let rightAlt: UInt32 = 307
    static let leftAlt: UInt32 = 308
    static let leftSuper: UInt32 = 311
    static let rightSuper: UInt32 = 312
    static let pause: UInt32 = 19
}
