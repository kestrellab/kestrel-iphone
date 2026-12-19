import AVFoundation
#if canImport(UIKit)
import UIKit
#endif

/// The clack of an old computer's keys: a sharp one going down and a lighter one coming up, each key at a slightly
/// different pitch and the wide ones deeper. The sounds are in KeyClack.wav, made by Tools/keyboard-test/keys.py. They
/// follow the silent switch, like the game's own sound, and play on a queue of their own so typing never waits for them.
final class KeyClack {
    static let shared = KeyClack()
    static let preference = "keyboard.clack"
    static let sampleRate = 44_100.0
    static let pitches = 7
    /// Below the game's own sound.
    static let level: Float = 0.65
    /// The sounds' file. The Mac test sets its own place for it.
    static var file = Bundle.main.url(forResource: "KeyClack", withExtension: "wav")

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
                for pitch in 0..<Self.pitches {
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
            guard let engine, !voices.isEmpty, let sound = buffers[Self.name(Int(key) % Self.pitches, down, wide)] else { return }
            // Headphones plugged in, a phone call or the app's return from the background stop the engine.
            if !engine.isRunning { try? engine.start() }
            guard engine.isRunning else { return }
            let voice = voices[next]
            next = (next + 1) % voices.count
            voice.volume = Self.level * Float.random(in: 0.82...1) // No two presses are quite the same.
            voice.scheduleBuffer(sound, at: nil, options: .interrupts)
            if !voice.isPlaying { voice.play() }
        }
    }

    private static func name(_ pitch: Int, _ down: Bool, _ wide: Bool) -> String { "\(pitch)\(down)\(wide)" }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let data = buffer.floatChannelData else { return nil }
        for (index, sample) in samples.enumerated() { data[0][index] = sample }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }

    /// Every sound one after another: for each of the seven keys, down and then up, each narrow and then wide.
    private static let recording: [Float] = {
        guard let url = file, let audio = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)),
              (try? audio.read(into: buffer)) != nil, let data = buffer.floatChannelData else { return [] }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
    }()

    /// One sound, or nothing when the file is missing.
    static func samples(pitch: Int, down: Bool, wide: Bool) -> [Float] {
        let length = recording.count / (pitches * 4)
        let start = (pitch * 4 + (down ? 0 : 2) + (wide ? 1 : 0)) * length
        return Array(recording[start..<start + length])
    }
}
