import Foundation
import CoreGraphics
import Observation

// The libretro API as the watch's cores call it. `Int` is `size_t` on both watch architectures (32-bit on arm64_32).
private typealias RetroEnvironment = @convention(c) (UInt32, UnsafeMutableRawPointer?) -> Bool
private typealias RetroVideoRefresh = @convention(c) (UnsafeRawPointer?, UInt32, UInt32, Int) -> Void
private typealias RetroAudioSample = @convention(c) (Int16, Int16) -> Void
private typealias RetroAudioSampleBatch = @convention(c) (UnsafePointer<Int16>?, Int) -> Int
private typealias RetroInputPoll = @convention(c) () -> Void
private typealias RetroInputState = @convention(c) (UInt32, UInt32, UInt32, UInt32) -> Int16

private struct RetroGameInfo {
    var path: UnsafePointer<CChar>?
    var data: UnsafeRawPointer?
    var size: Int
    var meta: UnsafePointer<CChar>?
}

private struct RetroGeometry { var baseWidth: UInt32; var baseHeight: UInt32; var maxWidth: UInt32; var maxHeight: UInt32; var aspect: Float }
private struct RetroTiming { var fps: Double; var sampleRate: Double }
private struct RetroAVInfo { var geometry: RetroGeometry; var timing: RetroTiming }

/// The RetroPad buttons, by libretro's ids.
enum WatchButton: UInt32, CaseIterable {
    case b = 0, y = 1, select = 2, start = 3, up = 4, down = 5, left = 6, right = 7, a = 8, x = 9, l = 10, r = 11
}

/// The consoles the watch plays (the iPhone app's GameSystem names), each with its core and buttons.
enum WatchSystem: String, CaseIterable {
    case gb, gbc, gba, nes, masterSystem, gameGear, sg1000, pcEngine, ngp, wonderSwan, lynx, pokemonMini

    /// For games kept by build 370, which had only the game file.
    init?(fileExtension ext: String) {
        switch ext.lowercased() {
        case "gb", "sgb": self = .gb
        case "gbc": self = .gbc
        case "gba": self = .gba
        default: return nil
        }
    }

    var core: String {
        switch self {
        case .gb, .gbc: "watch_gambatte_libretro"
        case .gba: "watch_mgba_libretro"
        case .nes: "watch_fceumm_libretro"
        case .masterSystem, .gameGear, .sg1000: "watch_gearsystem_libretro"
        case .pcEngine: "watch_pce_fast_libretro"
        case .ngp: "watch_ngp_libretro"
        case .wonderSwan: "watch_wswan_libretro"
        case .lynx: "watch_handy_libretro"
        case .pokemonMini: "watch_pokemini_libretro"
        }
    }

    var shortName: String {
        switch self {
        case .gb: "GB"
        case .gbc: "GBC"
        case .gba: "GBA"
        case .nes: "NES"
        case .masterSystem: "SMS"
        case .gameGear: "GG"
        case .sg1000: "SG"
        case .pcEngine: "PCE"
        case .ngp: "NGP"
        case .wonderSwan: "WS"
        case .lynx: "LYNX"
        case .pokemonMini: "MINI"
        }
    }

    /// The two face buttons as the console labels them (right one first), and whether it has L and R.
    var faceLabels: (String, String) {
        switch self {
        case .masterSystem, .sg1000, .gameGear: ("2", "1")
        case .pcEngine: ("I", "II")
        case .ngp: ("A", "B")
        default: ("A", "B")
        }
    }
    var hasShoulders: Bool { self == .gba }
    /// SELECT, where the console has one.
    var hasSelect: Bool { ![.masterSystem, .gameGear, .sg1000, .ngp, .lynx].contains(self) }
    /// START, or what the console has in its place.
    var startLabel: String {
        switch self {
        case .masterSystem, .sg1000: "PAUSE"
        case .ngp: "OPTION"
        case .lynx: "PAUSE"
        case .pokemonMini: "C"
        case .pcEngine: "RUN"
        default: "START"
        }
    }
}

/// One game running on the watch: the core loaded from the app's Frameworks folder, run on its own thread at the
/// core's rate. Pictures come out as `CGImage`s for SwiftUI; sound goes to `WatchAudio`; the battery save is written
/// beside the game when the game stops and every half minute while it runs.
@Observable
final class WatchCore {
    private(set) var picture: CGImage?
    private(set) var problem: String?
    private(set) var fps: Double = 0
    /// Holds the game (the pause menu, the wrist lowered); the battery save is written when it pauses.
    @ObservationIgnored var paused = false {
        didSet { if paused && !oldValue { saveSoon = true } }
    }
    @ObservationIgnored private var saveSoon = false

    @ObservationIgnored private var handle: UnsafeMutableRawPointer?
    @ObservationIgnored private var thread: Thread?
    @ObservationIgnored private let lock = NSLock()
    @ObservationIgnored private var held: UInt32 = 0
    @ObservationIgnored private var running = false
    @ObservationIgnored private var pixelFormat: UInt32 = 0 // 0RGB1555, 1 XRGB8888, 2 RGB565
    @ObservationIgnored private let audio = WatchAudio()
    @ObservationIgnored private let game: URL
    @ObservationIgnored private let system: WatchSystem
    @ObservationIgnored private var systemPath: [CChar] = []

    // The core's entry points.
    @ObservationIgnored private var run: (@convention(c) () -> Void)?
    @ObservationIgnored private var unload: (@convention(c) () -> Void)?
    @ObservationIgnored private var deinitCore: (@convention(c) () -> Void)?
    @ObservationIgnored private var memoryData: (@convention(c) (UInt32) -> UnsafeMutableRawPointer?)?
    @ObservationIgnored private var memorySize: (@convention(c) (UInt32) -> Int)?

    /// Only one core runs at a time; the C callbacks reach it through here.
    fileprivate static weak var current: WatchCore?

    init(game: URL, system: WatchSystem) {
        self.game = game
        self.system = system
    }

    var saveURL: URL { game.deletingPathExtension().appendingPathExtension("sav") }

    func setButton(_ button: WatchButton, down: Bool) {
        lock.lock()
        if down { held |= 1 << button.rawValue } else { held &= ~(1 << button.rawValue) }
        lock.unlock()
    }

    func start() {
        guard !running else { return }
        let core = system.core
        let path = Bundle.main.privateFrameworksURL!
            .appendingPathComponent(core + ".framework").appendingPathComponent(core).path
        guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else {
            problem = "The emulator couldn't start."
            return
        }
        self.handle = handle
        func symbol<T>(_ name: String, _: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
        }
        systemPath = Array(WatchLibrary.systemFolder.path.utf8CString)

        WatchCore.current = self
        symbol("retro_set_environment", (@convention(c) (RetroEnvironment) -> Void).self)?(watchEnvironment)
        symbol("retro_set_video_refresh", (@convention(c) (RetroVideoRefresh) -> Void).self)?(watchVideo)
        symbol("retro_set_audio_sample", (@convention(c) (RetroAudioSample) -> Void).self)?(watchAudioSample)
        symbol("retro_set_audio_sample_batch", (@convention(c) (RetroAudioSampleBatch) -> Void).self)?(watchAudioBatch)
        symbol("retro_set_input_poll", (@convention(c) (RetroInputPoll) -> Void).self)?(watchInputPoll)
        symbol("retro_set_input_state", (@convention(c) (RetroInputState) -> Void).self)?(watchInputState)
        symbol("retro_init", (@convention(c) () -> Void).self)?()

        guard let data = try? Data(contentsOf: game) else {
            problem = "The game file couldn't be read."
            return
        }
        let loaded: Bool = game.path.withCString { cPath in
            data.withUnsafeBytes { bytes in
                var info = RetroGameInfo(path: cPath, data: bytes.baseAddress, size: data.count, meta: nil)
                return symbol("retro_load_game", (@convention(c) (UnsafeRawPointer) -> Bool).self)?(&info) ?? false
            }
        }
        guard loaded else {
            problem = "The emulator couldn't open this game."
            return
        }
        var av = RetroAVInfo(geometry: RetroGeometry(baseWidth: 160, baseHeight: 144, maxWidth: 240, maxHeight: 160, aspect: 0),
                             timing: RetroTiming(fps: 60, sampleRate: 32768))
        symbol("retro_get_system_av_info", (@convention(c) (UnsafeMutableRawPointer) -> Void).self)?(&av)
        run = symbol("retro_run", (@convention(c) () -> Void).self)
        unload = symbol("retro_unload_game", (@convention(c) () -> Void).self)
        deinitCore = symbol("retro_deinit", (@convention(c) () -> Void).self)
        memoryData = symbol("retro_get_memory_data", (@convention(c) (UInt32) -> UnsafeMutableRawPointer?).self)
        memorySize = symbol("retro_get_memory_size", (@convention(c) (UInt32) -> Int).self)
        loadSave()
        audio.start(sampleRate: av.timing.sampleRate > 0 ? av.timing.sampleRate : 32768)

        running = true
        let frameTime = 1 / (av.timing.fps > 0 ? av.timing.fps : 60)
        let thread = Thread { [weak self] in self?.loop(frameTime: frameTime) }
        thread.qualityOfService = .userInteractive
        thread.name = "Kestrel watch core"
        self.thread = thread
        thread.start()
    }

    private func loop(frameTime: Double) {
        var next = ProcessInfo.processInfo.systemUptime
        var lastSave = next
        var counted = 0
        var countStart = next
        while running {
            if paused {
                if saveSoon { saveSoon = false; writeSave() }
                Thread.sleep(forTimeInterval: 0.05)
                next = ProcessInfo.processInfo.systemUptime
                continue
            }
            run?()
            counted += 1
            let now = ProcessInfo.processInfo.systemUptime
            if now - countStart >= 1 {
                let rate = Double(counted) / (now - countStart)
                DispatchQueue.main.async { self.fps = rate }
                counted = 0
                countStart = now
            }
            if now - lastSave > 30 {
                writeSave()
                lastSave = now
            }
            next += frameTime
            let wait = next - ProcessInfo.processInfo.systemUptime
            if wait > 0 {
                Thread.sleep(forTimeInterval: wait)
            } else if wait < -0.25 {
                // Too far behind (the watch is slower than the game): run on from now rather than racing to catch up.
                next = ProcessInfo.processInfo.systemUptime
            }
        }
    }

    func stop() {
        guard running || handle != nil else { return }
        running = false
        // Let the thread finish its frame.
        while thread?.isExecuting == true { Thread.sleep(forTimeInterval: 0.005) }
        writeSave()
        audio.stop()
        unload?()
        deinitCore?()
        if WatchCore.current === self { WatchCore.current = nil }
        if let handle { dlclose(handle) }
        handle = nil
    }

    // MARK: The battery save (RETRO_MEMORY_SAVE_RAM)

    private func loadSave() {
        guard let pointer = memoryData?(0), let size = memorySize?(0), size > 0,
              let saved = try? Data(contentsOf: saveURL) else { return }
        saved.prefix(size).copyBytes(to: pointer.assumingMemoryBound(to: UInt8.self), count: min(size, saved.count))
    }

    private func writeSave() {
        guard let pointer = memoryData?(0), let size = memorySize?(0), size > 0 else { return }
        let data = Data(bytes: pointer, count: size)
        if (try? Data(contentsOf: saveURL)) != data { try? data.write(to: saveURL, options: .atomic) }
    }

    // MARK: Callbacks

    fileprivate func environment(_ command: UInt32, _ data: UnsafeMutableRawPointer?) -> Bool {
        switch command {
        case 10: // SET_PIXEL_FORMAT
            guard let data else { return false }
            pixelFormat = data.load(as: UInt32.self)
            return pixelFormat <= 2
        case 9, 31: // GET_SYSTEM_DIRECTORY, GET_SAVE_DIRECTORY
            guard let data else { return false }
            systemPath.withUnsafeBufferPointer { buffer in
                data.storeBytes(of: buffer.baseAddress, as: UnsafePointer<CChar>?.self)
            }
            return true
        case 3: // GET_CAN_DUPE
            data?.storeBytes(of: true, as: Bool.self)
            return true
        default:
            return false
        }
    }

    fileprivate func video(_ frame: UnsafeRawPointer?, _ width: UInt32, _ height: UInt32, _ pitch: Int) {
        guard let frame, width > 0, height > 0 else { return }
        let w = Int(width), h = Int(height)
        // Always hand SwiftUI 32-bit pixels.
        var pixels = [UInt32](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBufferPointer { out in
            for y in 0..<h {
                let row = frame.advanced(by: y * pitch)
                switch pixelFormat {
                case 1:
                    let source = row.assumingMemoryBound(to: UInt32.self)
                    for x in 0..<w { out[y * w + x] = source[x] | 0xFF00_0000 }
                case 2:
                    let source = row.assumingMemoryBound(to: UInt16.self)
                    for x in 0..<w {
                        let p = UInt32(source[x])
                        let r = (p >> 11) & 0x1F, g = (p >> 5) & 0x3F, b = p & 0x1F
                        out[y * w + x] = 0xFF00_0000 | ((r << 3 | r >> 2) << 16) | ((g << 2 | g >> 4) << 8) | (b << 3 | b >> 2)
                    }
                default:
                    let source = row.assumingMemoryBound(to: UInt16.self)
                    for x in 0..<w {
                        let p = UInt32(source[x])
                        let r = (p >> 10) & 0x1F, g = (p >> 5) & 0x1F, b = p & 0x1F
                        out[y * w + x] = 0xFF00_0000 | ((r << 3 | r >> 2) << 16) | ((g << 3 | g >> 2) << 8) | (b << 3 | b >> 2)
                    }
                }
            }
        }
        let data = pixels.withUnsafeBytes { Data($0) } as CFData
        guard let provider = CGDataProvider(data: data),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
        DispatchQueue.main.async { self.picture = image }
    }

    fileprivate func audioBatch(_ samples: UnsafePointer<Int16>?, _ frames: Int) -> Int {
        guard let samples else { return frames }
        audio.push(samples, frames: frames)
        return frames
    }

    fileprivate func inputState(_ port: UInt32, _ device: UInt32, _ index: UInt32, _ id: UInt32) -> Int16 {
        guard port == 0, device == 1 else { return 0 }
        lock.lock(); defer { lock.unlock() }
        if id == 256 { return Int16(truncatingIfNeeded: held) } // RETRO_DEVICE_ID_JOYPAD_MASK
        return id < 16 && held & (1 << id) != 0 ? 1 : 0
    }
}

private let watchEnvironment: RetroEnvironment = { command, data in
    WatchCore.current?.environment(command & 0xFFFF, data) ?? false
}
private let watchVideo: RetroVideoRefresh = { frame, width, height, pitch in
    WatchCore.current?.video(frame, width, height, pitch)
}
private let watchAudioSample: RetroAudioSample = { left, right in
    var pair = [left, right]
    _ = pair.withUnsafeMutableBufferPointer { WatchCore.current?.audioBatch($0.baseAddress, 1) }
}
private let watchAudioBatch: RetroAudioSampleBatch = { samples, frames in
    WatchCore.current?.audioBatch(samples, frames) ?? frames
}
private let watchInputPoll: RetroInputPoll = {}
private let watchInputState: RetroInputState = { port, device, index, id in
    WatchCore.current?.inputState(port, device, index, id) ?? 0
}
