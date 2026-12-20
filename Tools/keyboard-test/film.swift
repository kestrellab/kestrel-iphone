// Films the Apple II keyboard skin: the app's own drawing and spring, frame by frame, with the key sounds beside it.
// Run by Tools/film_apple_keyboard.sh, a part of the film per process.
import AppKit
import AVFoundation
import SwiftUI

/// What the fingers do, and where that puts each key at any moment.
struct KeyScript {
    struct Move { let key: UInt32, at: Double, to: CGFloat, press: Bool }
    struct Sound { let at: Double, key: UInt32, down: Bool }
    var moves: [Move] = []
    var sounds: [Sound] = []
    var text: [(at: Double, what: String)] = []
    var clock = 0.0

    static let wide: Set<UInt32> = Set(AppleIIKeyboard.rows.flatMap { $0 }.filter { $0.width >= 1.5 }.map(\.code))

    mutating func tap(_ key: UInt32, hold: Double = 0.09, next: Double = 0.2, rest: CGFloat = 0, types: String? = nil) {
        moves.append(Move(key: key, at: clock, to: 1, press: true))
        moves.append(Move(key: key, at: clock + hold, to: rest, press: false))
        sounds += [Sound(at: clock, key: key, down: true), Sound(at: clock + hold, key: key, down: false)]
        if let types { text.append((clock + 0.02, types)) }
        clock += next
    }

    func demo(at time: Double) -> AppleIIDemo {
        var depths: [UInt32: CGFloat] = [:]
        var lit: Set<UInt32> = [RetroKey.capsLock]
        for key in Set(moves.map(\.key)) {
            let own = moves.filter { $0.key == key && $0.at <= time }
            var value: CGFloat = 0
            for (index, move) in own.enumerated() {
                let elapsed = (index + 1 < own.count ? own[index + 1].at : time) - move.at
                let from = value
                value = move.press
                    ? from + (1 - from) * UnitCurve.easeOut.value(at: min(1, elapsed / AppleIIMotion.strike))
                    : from + Spring(duration: AppleIIMotion.rise, bounce: AppleIIMotion.bounce).value(target: move.to - from, time: elapsed)
            }
            depths[key] = value
            if let last = own.last, !last.press, last.to > 0 { lit.insert(key) }
        }
        depths[RetroKey.capsLock] = 0.7
        return AppleIIDemo(depths: depths, lit: lit)
    }

    /// The key sounds at their moments, as the app plays them.
    func track(length: Double, slow: Double) -> [Float] {
        var track = [Float](repeating: 0, count: Int(length * KeyClack.sampleRate))
        for sound in sounds {
            let start = Int(sound.at * slow * KeyClack.sampleRate)
            for (offset, sample) in KeyClack.samples(pitch: Int(sound.key) % KeyClack.pitches, down: sound.down, wide: Self.wide.contains(sound.key)).enumerated()
            where start + offset < track.count { track[start + offset] += sample * KeyClack.level }
        }
        return track
    }
}

private func code(_ character: Character) -> UInt32 { UInt32(Character(character.lowercased()).asciiValue!) }

/// Two commands to the adventure on the screen, with the story's answers.
func typingScript() -> KeyScript {
    var script = KeyScript()
    script.clock = 0.6
    let steps = [0.19, 0.17, 0.21, 0.18, 0.2, 0.16]
    var count = 0
    func line(_ text: String, pause: Double, answer: String) {
        for character in text {
            script.tap(code(character), next: character == " " ? 0.23 : steps[count % 6], types: String(character))
            count += 1
        }
        script.tap(RetroKey.returnKey, next: pause, types: "\n" + answer + "\n>")
    }
    line("GO NORTH", pause: 1.0, answer: "YOU SAIL ACROSS. THE GATE IS SHUT.")
    line("OPEN GATE", pause: 1.1, answer: "IT IS LOCKED. SOMETHING GROWLS.")
    return script
}

/// Three single presses, for slow motion.
func closeScript() -> KeyScript {
    var script = KeyScript()
    script.clock = 0.08
    for key in "jnk" { script.tap(code(key), hold: 0.12, next: 0.42) }
    return script
}

/// Draws a view the way the app's curved-glass shader shows the game (screenEffectCurvedGlass).
@MainActor func bent(_ view: some View, scale: CGFloat) -> Image {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    let flat = renderer.cgImage!
    let (w, h) = (flat.width, flat.height)
    func canvas() -> CGContext {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
    let (from, to) = (canvas(), canvas())
    from.draw(flat, in: CGRect(x: 0, y: 0, width: w, height: h))
    let source = from.data!.assumingMemoryBound(to: UInt8.self), target = to.data!.assumingMemoryBound(to: UInt8.self)
    let (bendX, bendY) = (Double(AppleIITube.bend.width), Double(AppleIITube.bend.height))
    for y in 0..<h {
        for x in 0..<w {
            let (u, v) = ((Double(x) + 0.5) / Double(w) * 2 - 1, (Double(y) + 0.5) / Double(h) * 2 - 1)
            let px = (u * (1 + v * v * bendX) + 1) / 2 * Double(w) - 0.5, py = (v * (1 + u * u * bendY) + 1) / 2 * Double(h) - 0.5
            let at = (y * w + x) * 4
            target[at + 3] = 255
            guard px >= 0, py >= 0, px < Double(w - 1), py < Double(h - 1) else { continue }
            let (cx, cy) = (Int(px), Int(py))
            let (fx, fy) = (px - Double(cx), py - Double(cy))
            for channel in 0..<3 {
                func value(_ dx: Int, _ dy: Int) -> Double { Double(source[((cy + dy) * w + cx + dx) * 4 + channel]) }
                target[at + channel] = UInt8((value(0, 0) * (1 - fx) + value(1, 0) * fx) * (1 - fy) + (value(0, 1) * (1 - fx) + value(1, 1) * fx) * fy)
            }
        }
    }
    return Image(decorative: to.makeImage()!, scale: scale)
}

/// A made-up adventure on the Apple II's screen: a picture of 280 by 160 dots (scene.png, drawn for this) over four lines
/// of text, 40 letters wide.
enum SampleGame {
    static let opening = "YOU STAND BY A MOONLIT LAKE. A CASTLE\nGUARDS THE FAR SHORE. A BOAT WAITS.\n>"

    /// Five dots by seven, a number for each row.
    private static let letters: [Character: [UInt8]] = [
        "A": [14, 17, 17, 31, 17, 17, 17], "B": [30, 17, 17, 30, 17, 17, 30], "C": [14, 17, 16, 16, 16, 17, 14],
        "D": [30, 17, 17, 17, 17, 17, 30], "E": [31, 16, 16, 30, 16, 16, 31], "F": [31, 16, 16, 30, 16, 16, 16],
        "G": [15, 16, 16, 19, 17, 17, 15], "H": [17, 17, 17, 31, 17, 17, 17], "I": [14, 4, 4, 4, 4, 4, 14],
        "J": [1, 1, 1, 1, 1, 17, 14], "K": [17, 18, 20, 24, 20, 18, 17], "L": [16, 16, 16, 16, 16, 16, 31],
        "M": [17, 27, 21, 21, 17, 17, 17], "N": [17, 17, 25, 21, 19, 17, 17], "O": [14, 17, 17, 17, 17, 17, 14],
        "P": [30, 17, 17, 30, 16, 16, 16], "Q": [14, 17, 17, 17, 21, 18, 13], "R": [30, 17, 17, 30, 20, 18, 17],
        "S": [14, 17, 16, 14, 1, 17, 14], "T": [31, 4, 4, 4, 4, 4, 4], "U": [17, 17, 17, 17, 17, 17, 14],
        "V": [17, 17, 17, 17, 17, 10, 4], "W": [17, 17, 17, 21, 21, 27, 17], "X": [17, 17, 10, 4, 10, 17, 17],
        "Y": [17, 17, 10, 4, 4, 4, 4], "Z": [31, 1, 2, 4, 8, 16, 31], ".": [0, 0, 0, 0, 0, 0, 4], ">": [8, 4, 2, 1, 2, 4, 8],
        "\u{2588}": [31, 31, 31, 31, 31, 31, 31],
    ]
    private static let scene: CGImage = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: "Tools/keyboard-test/scene.png")))!.cgImage!

    static func screen(_ text: String) -> CGImage {
        let context = CGContext(data: nil, width: 280, height: 192, bitsPerComponent: 8, bytesPerRow: 280 * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 280, height: 192))
        context.draw(scene, in: CGRect(x: 0, y: 32, width: 280, height: 160))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        for (row, line) in (text + "\u{2588}").split(separator: "\n", omittingEmptySubsequences: false).suffix(4).enumerated() {
            for (column, letter) in line.prefix(40).enumerated() {
                for (y, bits) in (letters[letter] ?? []).enumerated() {
                    for x in 0..<5 where bits & (16 >> x) != 0 {
                        context.fill(CGRect(x: column * 7 + 1 + x, y: 31 - row * 8 - y, width: 1, height: 1))
                    }
                }
            }
        }
        return context.makeImage()!
    }
}

struct SampleScreen: View {
    let size: CGSize
    var text = SampleGame.opening

    var body: some View {
        Image(decorative: SampleGame.screen(text), scale: 1).resizable().interpolation(.none).frame(width: size.width, height: size.height)
    }
}

@MainActor func film(folder: URL, slow: Double, part: Int, of parts: Int) {
    let close = slow > 1
    let script = close ? closeScript() : typingScript()
    let length = script.clock * slow
    let frames = Int(length * 60)
    let input = ComputerInput()
    let name = close ? "close" : "typing"

    if part == 0 {
        let track = script.track(length: length, slow: slow)
        let format = AVAudioFormat(standardFormatWithSampleRate: KeyClack.sampleRate, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(track.count))!
        buffer.frameLength = AVAudioFrameCount(track.count)
        for (index, sample) in track.enumerated() { buffer.floatChannelData![0][index] = sample }
        let file = try! AVAudioFile(forWriting: folder.appendingPathComponent(name + ".wav"), settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: KeyClack.sampleRate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
        ])
        try! file.write(from: buffer)
    }

    let size = CGSize(width: 402, height: 840)
    let pixels = close ? (width: 1280, height: 720) : (width: 804, height: 1680)
    let writer = try! AVAssetWriter(outputURL: folder.appendingPathComponent("\(name)-\(part).mp4"), fileType: .mp4)
    let track = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: pixels.width, AVVideoHeightKey: pixels.height,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000],
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: track, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: pixels.width, kCVPixelBufferHeightKey as String: pixels.height,
    ])
    writer.add(track)
    guard writer.startWriting() else { fatalError("no writer: \(String(describing: writer.error))") }
    writer.startSession(atSourceTime: .zero)

    let first = frames * part / parts, end = frames * (part + 1) / parts
    let began = Date()
    let inside = AppleIIPlayArea(size: size, landscape: false, aspect: 4.0 / 3, input: input) { _ in EmptyView() }.pictureSize
    var shown: (text: String, image: Image)?
    var last: (demo: AppleIIDemo, text: String, image: CGImage)?
    for frame in first..<end {
        autoreleasepool {
            let time = Double(frame) / 60 / slow
            let demo = script.demo(at: time)
            let text = SampleGame.opening + script.text.filter { $0.at <= time }.map(\.what).joined()
            // Nothing moved: the same picture again.
            if last == nil || last!.demo != demo || last!.text != text {
                if shown?.text != text { shown = (text, bent(SampleScreen(size: inside, text: text), scale: 2)) }
                let screen = shown!.image
                let skin = AppleIIPlayArea(size: size, landscape: false, aspect: 4.0 / 3, input: input) { _ in screen.resizable() }
                    .environment(\.appleIIDemo, demo)
                    .frame(width: size.width, height: size.height)
                let image: CGImage?
                if close {
                    let renderer = ImageRenderer(content: skin.offset(x: -150, y: -618)
                        .frame(width: 160, height: 90, alignment: .topLeading).clipped())
                    renderer.scale = 8
                    image = renderer.cgImage
                } else {
                    let renderer = ImageRenderer(content: skin)
                    renderer.scale = 2
                    image = renderer.cgImage
                }
                last = (demo, text, image!)
            }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
            CVPixelBufferLockBaseAddress(buffer!, [])
            let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer!), width: pixels.width, height: pixels.height, bitsPerComponent: 8,
                                    bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!), space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            context.draw(last!.image, in: CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
            CVPixelBufferUnlockBaseAddress(buffer!, [])
            while !track.isReadyForMoreMediaData { usleep(2000) }
            adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(frame - first), timescale: 60))
        }
    }
    track.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    print("\(name) part \(part): \(end - first) frames in \(Int(Date().timeIntervalSince(began))) s, \(writer.status == .completed ? "ok" : "FAIL")")
    exit(writer.status == .completed ? 0 : 1)
}
