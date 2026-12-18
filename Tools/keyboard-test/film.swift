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
                    ? from + (1 - from) * UnitCurve.easeOut.value(at: min(1, elapsed / AppleIIKeycap.strike))
                    : from + Spring(duration: 0.16, bounce: 0.35).value(target: move.to - from, time: elapsed)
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
            for (offset, sample) in KeyClack.samples(pitch: Int(sound.key) % 5, down: sound.down, wide: Self.wide.contains(sound.key)).enumerated()
            where start + offset < track.count { track[start + offset] += sample }
        }
        return track
    }
}

private func code(_ character: Character) -> UInt32 { UInt32(Character(character.lowercased()).asciiValue!) }

/// Types a two-word program at a brisk pace and runs it.
func typingScript() -> KeyScript {
    var script = KeyScript()
    script.clock = 0.6
    func plain(_ text: String) {
        for character in text { script.tap(code(character), next: character == " " ? 0.24 : 0.2, types: String(character)) }
    }
    func quote() {
        script.tap(RetroKey.leftShift, next: 0.3, rest: 0.7)
        let typed = script.clock
        script.tap(39, types: "\"")
        script.moves.append(.init(key: RetroKey.leftShift, at: typed + 0.15, to: 0, press: false))
    }
    plain("10 PRINT ")
    quote()
    plain("HELLO")
    quote()
    script.tap(RetroKey.returnKey, next: 0.55, types: "\n]")
    plain("RUN")
    script.tap(RetroKey.returnKey, next: 1.1, types: "\nHELLO\n]")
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

private struct FilmScreen: View {
    let size: CGSize
    let text: String

    var body: some View {
        Text(verbatim: text + "\u{2588}")
            .font(.system(size: size.height / 16, weight: .bold, design: .monospaced))
            .lineSpacing(5)
            .foregroundStyle(Color(hex: 0x5CFF7A))
            .padding(16)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(Color.black)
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
            let text = "]" + script.text.filter { $0.at <= time }.map(\.what).joined()
            // Nothing moved: the same picture again.
            if last == nil || last!.demo != demo || last!.text != text {
                if shown?.text != text { shown = (text, bent(FilmScreen(size: inside, text: text), scale: 2)) }
                let screen = shown!.image
                let skin = AppleIIPlayArea(size: size, landscape: false, aspect: 4.0 / 3, input: input) { _ in screen.resizable() }
                    .environment(\.appleIIDemo, demo)
                    .frame(width: size.width, height: size.height)
                let image: CGImage?
                if close {
                    let renderer = ImageRenderer(content: skin.offset(x: -150, y: -612)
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
