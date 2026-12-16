import AVFoundation

/// The game's sound through the watch's speaker (or its Bluetooth headphones): the core's 16-bit stereo samples in a
/// ring buffer, read by an AVAudioSourceNode at the core's own rate. When the buffer runs dry the node plays silence.
final class WatchAudio {
    private let engine = AVAudioEngine()
    private var node: AVAudioSourceNode?
    private let lock = NSLock()
    /// About a third of a second of stereo frames.
    private var ring = [Int16](repeating: 0, count: 2 * 16384)
    private var readIndex = 0
    private var writeIndex = 0
    private var stored = 0

    func start(sampleRate: Double) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }
        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, buffers -> OSStatus in
            guard let self else { return noErr }
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            guard list.count >= 2, let left = list[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = list[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            self.lock.lock()
            for i in 0..<Int(frameCount) {
                if self.stored > 0 {
                    left[i] = Float(self.ring[self.readIndex * 2]) / 32768
                    right[i] = Float(self.ring[self.readIndex * 2 + 1]) / 32768
                    self.readIndex = (self.readIndex + 1) % (self.ring.count / 2)
                    self.stored -= 1
                } else {
                    left[i] = 0; right[i] = 0
                }
            }
            self.lock.unlock()
            return noErr
        }
        self.node = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try? engine.start()
    }

    func push(_ samples: UnsafePointer<Int16>, frames: Int) {
        lock.lock()
        let capacity = ring.count / 2
        for i in 0..<frames {
            if stored == capacity {
                // Full (the game runs ahead of the speaker): drop the oldest frame.
                readIndex = (readIndex + 1) % capacity
                stored -= 1
            }
            ring[writeIndex * 2] = samples[i * 2]
            ring[writeIndex * 2 + 1] = samples[i * 2 + 1]
            writeIndex = (writeIndex + 1) % capacity
            stored += 1
        }
        lock.unlock()
    }

    func stop() {
        engine.stop()
        if let node { engine.detach(node) }
        node = nil
        try? AVAudioSession.sharedInstance().setActive(false)
    }
}
