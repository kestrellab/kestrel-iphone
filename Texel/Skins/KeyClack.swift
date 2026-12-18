import AVFoundation
#if canImport(UIKit)
import UIKit
#endif

/// The clack of an old computer's keys: a sharp one going down and a lighter one coming up, each key at a slightly
/// different pitch and the wide ones deeper. The sounds are worked out here, so there are no recordings to ship. They
/// follow the silent switch, like the game's own sound, and play on a queue of their own so typing never waits for them.
final class KeyClack {
    static let shared = KeyClack()
    static let preference = "keyboard.clack"
    static let sampleRate = 44_100.0

    private let queue = DispatchQueue(label: "kestrel.keyclack", qos: .userInteractive)
    private var engine: AVAudioEngine?
    private var voices: [AVAudioPlayerNode] = []
    private var next = 0
    private var users = 0
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: KeyClack.sampleRate, channels: 1)!

    private init() {
        #if canImport(UIKit)
        // A running engine would keep the app awake in the background (GameAudio.suspendOutput).
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { self?.engine?.pause() }
        }
        #endif
    }

    private static var enabled: Bool { UserDefaults.standard.object(forKey: preference) as? Bool ?? true }

    func start() {
        queue.async { [self] in
            users += 1
            guard engine == nil else { return }
            let engine = AVAudioEngine()
            voices = (0..<6).map { _ in
                let voice = AVAudioPlayerNode()
                engine.attach(voice)
                engine.connect(voice, to: engine.mainMixerNode, format: format)
                return voice
            }
            if buffers.isEmpty {
                for pitch in 0..<5 {
                    for down in [true, false] {
                        for wide in [true, false] {
                            buffers[Self.name(pitch, down, wide)] = buffer(Self.samples(pitch: pitch, down: down, wide: wide))
                        }
                    }
                }
            }
            self.engine = engine
            if Self.enabled { try? engine.start() }
        }
    }

    func stop() {
        queue.async { [self] in
            users = max(0, users - 1)
            guard users == 0 else { return }
            engine?.stop()
            engine = nil
            voices = []
            next = 0
        }
    }

    func play(down: Bool, key: UInt32, wide: Bool) {
        guard Self.enabled else { return }
        queue.async { [self] in
            guard let engine, !voices.isEmpty, let sound = buffers[Self.name(Int(key) % 5, down, wide)] else { return }
            // Headphones plugged in, a phone call or the app's return from the background stop the engine.
            if !engine.isRunning { try? engine.start() }
            guard engine.isRunning else { return }
            let voice = voices[next]
            next = (next + 1) % voices.count
            voice.scheduleBuffer(sound, at: nil, options: .interrupts)
            if !voice.isPlaying { voice.play() }
        }
    }

    private static func name(_ pitch: Int, _ down: Bool, _ wide: Bool) -> String { "\(pitch)\(down)\(wide)" }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let data = buffer.floatChannelData else { return nil }
        for (index, sample) in samples.enumerated() { data[0][index] = sample }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }

    /// One sound: the switch's snap, then the key striking its plate, with the hollow case ringing a little under both.
    static func samples(pitch: Int, down: Bool, wide: Bool) -> [Float] {
        let length = Int(sampleRate * (down ? 0.09 : 0.06))
        let tune = (0.92 + 0.04 * Double(pitch)) * (wide ? 0.74 : 1) * (down ? 1 : 1.3)
        let strike = down ? 0.006 : 0.002 // Seconds from the snap to the strike.
        var seed = UInt64(pitch * 4 + (down ? 2 : 0) + (wide ? 1 : 0)) &* 0x9E37_79B9_7F4A_7C15 &+ 1
        // A resonant band of the noise, around 2.6 kHz: the plastic.
        let f = 2 * sin(Double.pi * 2600 * tune / sampleRate)
        var low = 0.0, band = 0.0
        var out = [Double](repeating: 0, count: length)
        for index in 0..<length {
            let t = Double(index) / sampleRate
            seed ^= seed << 13
            seed ^= seed >> 7
            seed ^= seed << 17
            let noise = Double(seed >> 11) / Double(1 << 53) * 2 - 1
            low += f * band
            band += f * (noise - low - 0.45 * band)
            var value = 0.55 * noise * exp(-t / 0.0009)
            let s = t - strike
            if s >= 0 {
                let turn = 2 * Double.pi * tune * s
                value += 0.75 * band * exp(-s / 0.006)
                value += 0.38 * sin(1180 * turn) * exp(-s / 0.007)
                value += 0.42 * sin(430 * turn) * exp(-s / 0.013)
                if down { value += (wide ? 0.5 : 0.3) * sin(170 * turn) * exp(-s / 0.022) }
            }
            out[index] = value * min(1, Double(length - index) / 300) // Ends at silence.
        }
        let peak = out.map { abs($0) }.max() ?? 1
        let level = down ? 0.42 : 0.2
        return out.map { Float($0 / max(peak, 0.001) * level) }
    }
}
