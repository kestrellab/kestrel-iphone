// Checks what the Apple II keyboard sends the engine, and draws the keyboard skin and its key sounds to files, on a Mac.
// Run: Tools/test_apple_keyboard.sh [folder for the pictures]
import AppKit
import AVFoundation
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
@MainActor enum PadHaptics {
    static func press() {}
    static func release() {}
}

if CommandLine.arguments.count == 6, CommandLine.arguments[2] == "film" {
    let numbers = CommandLine.arguments[3...].compactMap { Int($0) }
    MainActor.assumeIsolated {
        film(folder: URL(fileURLWithPath: CommandLine.arguments[1]), slow: Double(numbers[0]), part: numbers[1], of: numbers[2])
    }
}

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "ok   \(what)" : "FAIL \(what)")
    if !ok { failures += 1 }
}

// MARK: What reaches the engine

var sent: [(down: Bool, code: UInt32, character: UInt32, modifiers: UInt16)] = []
let input = ComputerInput()
input.typesForAppleII = true
input.keyboardEvent = { down, code, character, modifiers in sent.append((down, code, character, modifiers)) }

/// The character AppleWin puts in the Apple II for a key (Game::processKeyDown): symbols as typed, letters by modifier.
func typed(_ key: Character, holding modifier: UInt32? = nil) -> Character? {
    sent = []
    let code = UInt32(key.asciiValue!)
    if let modifier { input.setKey(modifier, down: true) }
    input.setKey(code, down: true)
    input.poll()
    input.setKey(code, down: false)
    if let modifier { input.setKey(modifier, down: false) }
    input.poll()
    guard let event = sent.first(where: { $0.down && $0.code == code }) else { return nil }
    switch event.character {
    case 0x20...0x40, 0x5B...0x60, 0x7B...0x7E: return Character(UnicodeScalar(UInt8(event.character)))
    default: break
    }
    guard code >= 97 && code <= 122 else { return nil }
    let letter = UInt8(code - 97 + 1)
    if event.modifiers & 0x02 != 0 { return Character(UnicodeScalar(letter)) }
    return Character(UnicodeScalar(letter + (event.modifiers & 0x01 != 0 ? 0x60 : 0x40)))
}

check(typed("a") == "A", "A with CAPS LOCK down")
check(typed("a", holding: RetroKey.leftShift) == "A", "Shift-A with CAPS LOCK down")
check(typed("c", holding: RetroKey.leftControl) == "\u{3}", "Control-C")
for (plain, shifted) in zip("1234567890-=[]\\;',./`", "!@#$%^&*()_+{}|:\"<>?~") {
    check(typed(plain) == plain && typed(plain, holding: RetroKey.rightShift) == shifted, "\(plain) and \(shifted)")
}
input.setKey(RetroKey.capsLock, down: true)
input.setKey(RetroKey.capsLock, down: false)
check(!input.capsLock && typed("a") == "a", "a with CAPS LOCK up")
check(typed("a", holding: RetroKey.leftShift) == "A", "Shift-A with CAPS LOCK up")
check(AppleIIKeyboard.rows.allSatisfy { abs($0.reduce(0) { $0 + $1.width } - 14.5) < 0.001 }, "every row is as wide")
let codes = AppleIIKeyboard.rows.flatMap { $0.map(\.code) }
check(Set(codes).count == codes.count, "no key twice")

// Every point of the keys belongs to exactly one key, and each legend sits inside its own key's touch area.
for size in [CGSize(width: 376, height: 208), CGSize(width: 349, height: 180), CGSize(width: 848, height: 130), CGSize(width: 808, height: 290)] {
    let view = AppleIIPerspective(width: size.width, height: size.height)
    var areas: [Path] = []
    var inside = true
    for (row, keys) in AppleIIKeyboard.rows.enumerated() {
        var column: CGFloat = 0
        for key in keys {
            let mould = view.mould(column: column, span: key.width, row: CGFloat(row))
            let area = Path { $0.addLines(mould.cell); $0.closeSubpath() }
            inside = inside && area.contains(CGPoint(x: mould.face.midX, y: mould.face.midY))
            areas.append(area.offsetBy(dx: mould.origin.x, dy: mould.origin.y))
            column += key.width
        }
    }
    var missed = 0, doubled = 0
    for row in 0..<50 {
        for column in 0..<145 {
            let spot = view.point(CGFloat(column) / 10 + 0.053, CGFloat(row) / 10 + 0.053, lift: min(10, size.height / 5 * 0.17) * 0.5)
            let hits = areas.filter { $0.contains(spot) }.count
            if hits == 0 { missed += 1 }
            if hits > 1 { doubled += 1 }
        }
    }
    check(inside && missed == 0 && doubled == 0, "touch areas at \(Int(size.width))x\(Int(size.height)): \(missed) missed, \(doubled) doubled")
}

// The glass shows the whole bent picture, corners included.
for (width, height) in [(402.0, 840.0), (375.0, 667.0), (874.0, 402.0), (834.0, 1194.0), (1194.0, 834.0), (1032.0, 1376.0), (1376.0, 1032.0)] {
    for shape in [4.0 / 3, 560.0 / 384] {
        let area = AppleIIPlayArea(size: CGSize(width: width, height: height), landscape: width > height, aspect: shape, input: input) { _ in EmptyView() }
        let (inside, margin) = (area.pictureSize, area.frame.margin)
        let glass = AppleIITube.outline(CGRect(x: 0, y: 0, width: inside.width + margin * 2, height: inside.height + margin * 2))
        let corner = AppleIITube.seen(CGPoint(x: 1, y: 1))
        let spot = CGPoint(x: margin + (corner.x + 1) / 2 * inside.width - 0.5, y: margin + (corner.y + 1) / 2 * inside.height - 0.5)
        check(glass.contains(spot), "the picture's corner shows at \(Int(width))x\(Int(height)), shape \(String(format: "%.2f", shape))")
    }
}

// MARK: Keys that stay down

@MainActor func keyChecks() {
    let input = ComputerInput()
    let (keys, reset) = (AppleIIKeys(input: input), AppleIIKeys(input: input))
    let all = Dictionary(uniqueKeysWithValues: (AppleIIKeyboard.rows.flatMap { $0 } + [AppleIIResetKey.key]).map { ($0.code, $0) })
    let (control, shift, a, b) = (all[RetroKey.leftControl]!, all[RetroKey.leftShift]!, all[97]!, all[98]!)
    func tap(_ key: AppleIIKeyboard.Key, on pad: AppleIIKeys) { pad.press(key, down: true); pad.press(key, down: false) }
    func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    tap(shift, on: keys)
    check(keys.locked(shift) && input.isHeld(shift.code), "a tap leaves SHIFT down")
    keys.press(a, down: true)
    check(input.isHeld(shift.code) && input.isHeld(a.code), "SHIFT is held with the next key")
    keys.press(a, down: false)
    check(!keys.locked(shift) && input.isHeld(shift.code), "SHIFT comes up after it, a moment later for the engine")
    wait(0.15)
    check(!input.isHeld(shift.code) && !input.isHeld(a.code), "then nothing is held")

    tap(shift, on: keys); tap(shift, on: keys)
    check(!keys.locked(shift) && !input.isHeld(shift.code), "a second tap lets SHIFT go")
    keys.press(shift, down: true); tap(a, on: keys); tap(b, on: keys)
    check(input.isHeld(shift.code), "SHIFT under a finger stays for several keys")
    keys.press(shift, down: false)
    check(!keys.locked(shift) && !input.isHeld(shift.code), "and goes with the finger")

    let before = input.capsLock
    tap(all[RetroKey.capsLock]!, on: keys)
    check(input.capsLock != before && keys.locked(all[RetroKey.capsLock]!) == input.capsLock, "CAPS LOCK changes and shows it")

    reset.press(AppleIIResetKey.key, down: true)
    check(!input.isHeld(RetroKey.end), "RESET alone does nothing")
    reset.press(AppleIIResetKey.key, down: false)
    tap(control, on: keys)
    reset.press(AppleIIResetKey.key, down: true)
    check(input.isHeld(RetroKey.end) && input.isHeld(control.code), "CONTROL, then RESET restarts")
    reset.press(AppleIIResetKey.key, down: false)
    check(!input.isHeld(RetroKey.end), "RESET comes up")

    keys.letGo()
    check(!keys.locked(control) && !input.isHeld(control.code), "leaving the keyboard lets everything go")
}
MainActor.assumeIsolated { keyChecks() }

// MARK: The sounds

let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
KeyClack.file = URL(fileURLWithPath: "Texel/Resources/KeyClack.wav")
var track = [Float](repeating: 0, count: Int(KeyClack.sampleRate * 2.6))
for (index, wide) in [false, false, false, true, false, false, false, true].enumerated() {
    for (down, at) in [(true, 0.1 + 0.27 * Double(index)), (false, 0.19 + 0.27 * Double(index))] {
        let sound = KeyClack.samples(pitch: index * 2 % KeyClack.pitches, down: down, wide: wide)
        check(sound.count == 5733 && sound.contains { abs($0) > 0.1 } && sound.allSatisfy { $0.isFinite && abs($0) <= 0.9 } && abs(sound.last!) < 0.01, "sound \(index) \(down ? "down" : "up")")
        for (offset, sample) in sound.enumerated() { track[Int(at * KeyClack.sampleRate) + offset] += sample }
    }
}
do {
    let format = AVAudioFormat(standardFormatWithSampleRate: KeyClack.sampleRate, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(track.count))!
    buffer.frameLength = AVAudioFrameCount(track.count)
    for (index, sample) in track.enumerated() { buffer.floatChannelData![0][index] = sample }
    let file = try AVAudioFile(forWriting: folder.appendingPathComponent("keys.wav"), settings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: KeyClack.sampleRate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
    ])
    try file.write(from: buffer)
}

// MARK: The pictures

@MainActor func draw(_ name: String, scale: CGFloat = 2, _ view: some View) {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let image = renderer.cgImage, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        check(false, "picture \(name)")
        return
    }
    try? png.write(to: folder.appendingPathComponent(name + ".png"))
    check(true, "picture \(name) \(image.width)x\(image.height)")
}

MainActor.assumeIsolated {
    for (name, width, height) in [("iphone", 402.0, 840.0), ("iphone-small", 375.0, 667.0), ("iphone-sideways", 874.0, 402.0),
                                  ("ipad", 834.0, 1194.0), ("ipad-sideways", 1194.0, 834.0)] {
        let size = CGSize(width: width, height: height)
        let inside = AppleIIPlayArea(size: size, landscape: width > height, aspect: 4.0 / 3, input: input) { _ in EmptyView() }.pictureSize
        let screen = bent(SampleScreen(size: inside), scale: 2)
        draw(name, AppleIIPlayArea(size: size, landscape: width > height, aspect: 4.0 / 3, input: input) { _ in screen.resizable() })
    }
    draw("keys", scale: 5, HStack(spacing: 8) {
        ForEach(0..<3, id: \.self) { state in
            HStack(spacing: 0) {
                AppleIIKeyFace(legend: "A", shifted: nil, depth: [0, 1, 0.7][state], locked: state == 2, mould: .single(CGSize(width: 50, height: 54)))
                AppleIIKeyFace(legend: "1", shifted: "!", depth: [0, 1, 0.7][state], locked: state == 2, mould: .single(CGSize(width: 50, height: 54)))
            }
        }
    }.padding(12).background(AppleIIColor.well))
}

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
