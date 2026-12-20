import CoreGraphics
import Foundation
import Observation
import QuartzCore
import UIKit
import ZIPFoundation
import os
import Metal
import GameController

typealias CapturedGameText = (image: CGImage, screens: GameTextScreens)

/// One OCR consumer, completed exactly once by its video callback, timeout or cancellation.
final class ThreeDSTextFrameRequest: @unchecked Sendable {
    let fallback: GameTextScreens
    let result = AsyncStream<CapturedGameText>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private let lock = NSLock()
    private var open = true

    init(fallback: GameTextScreens) { self.fallback = fallback }

    var isOpen: Bool { lock.withLock { open } }

    func finish(_ frame: CapturedGameText? = nil) {
        let won = lock.withLock {
            guard open else { return false }
            open = false
            return true
        }
        guard won else { return }
        if let frame { result.continuation.yield(frame) }
        result.continuation.finish()
    }
}

// libretro callbacks are plain C function pointers with no context argument, so they reach the running
// session through this one reference. Only one game runs at a time.
private var activeSession: EmulatorSession?

private let systemDirectory: UnsafeMutablePointer<CChar> = {
    let fm = FileManager.default
    let url = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("System", isDirectory: true)
    try? fm.createDirectory(at: url, withIntermediateDirectories: true)
    return strdup(url.path)
}()

#if DEBUG
// A fresh Vita save for device replays, isolated from the player's existing progress.
private let temporaryVitaSaveDirectory: UnsafeMutablePointer<CChar>? = {
    let fm = FileManager.default
    let url = fm.temporaryDirectory.appendingPathComponent("VitaReplay-" + UUID().uuidString, isDirectory: true)
    do {
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        return strdup(url.path)
    } catch {
        return nil
    }
}()
#endif

private let environmentCallback: RetroEnvironment = { command, data in
    switch command {
    case RetroEnv.setPixelFormat:
        guard let data, let format = RetroPixelFormat(rawValue: data.load(as: Int32.self)) else { return false }
        activeSession?.pixelFormat = format
        return true
    case RetroEnv.getSystemDirectory, RetroEnv.getSaveDirectory:
        if let directory = activeSession?.gameSystemDirectory {
            data?.storeBytes(of: UnsafePointer(directory.path), as: UnsafePointer<CChar>?.self)
            return true
        }
        // A computer core's own folder inside System (blueMSX's machines and databases); its saves still go to the game's
        // save folder.
        if command == RetroEnv.getSystemDirectory, let directory = activeSession?.coreSystemDirectory {
            data?.storeBytes(of: UnsafePointer(directory.path), as: UnsafePointer<CChar>?.self)
            return true
        }
        if command == RetroEnv.getSaveDirectory, let directory = activeSession?.gameSaveDirectory {
            data?.storeBytes(of: UnsafePointer(directory.path), as: UnsafePointer<CChar>?.self)
            return true
        }
        #if DEBUG
        if command == RetroEnv.getSaveDirectory, activeSession?.input.system == .vita,
           ProcessInfo.processInfo.arguments.contains("-temporaryVitaSave") {
            guard let directory = temporaryVitaSaveDirectory else { return false }
            data?.storeBytes(of: UnsafePointer(directory), as: UnsafePointer<CChar>?.self)
            return true
        }
        #endif
        data?.storeBytes(of: UnsafePointer(systemDirectory), as: UnsafePointer<CChar>?.self)
        return true
    case 1: // RETRO_ENVIRONMENT_SET_ROTATION: quarter turns counter-clockwise
        // Flycast leaves the turning of upright arcade games (NAOMI, Atomiswave) to the app. Other cores keep the refusal
        // they had: they turn their own picture then.
        guard let data, let session = activeSession, session.turnsPicture else { return LibretroHost.environment(command, data) ?? false }
        session.quarterTurns = Int(data.load(as: UInt32.self) % 4)
        return true
    case 12: // RETRO_ENVIRONMENT_SET_KEYBOARD_CALLBACK
        // Computer cores take typed keys as events (ComputerInput). Other cores keep the answer they had.
        guard let computer = activeSession?.computer else { return LibretroHost.environment(command, data) ?? false }
        computer.keyboardEvent = data?.load(as: ComputerInput.KeyboardEvent?.self)
        return true
    case 51 | 0x10000: // RETRO_ENVIRONMENT_GET_INPUT_BITMASKS
        return true
    case RetroEnv.getCanDupe:
        data?.storeBytes(of: true, as: Bool.self)
        return true
    case 47 | 0x10000: // RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE
        // Answered only inside a run-ahead frame, so nothing changes for a game playing without it: the picture is
        // wanted only from the frame that is shown and the sound only from the real frame.
        guard let session = activeSession, session.runAheadActive, let data else {
            return LibretroHost.environment(command, data) ?? false
        }
        data.storeBytes(of: Int32((session.presentFrame ? 1 : 0) | (session.mutesAudio ? 0 : 2)), as: Int32.self)
        return true
    case RetroEnv.getVariableUpdate:
        let changed = LibretroHost.options.consumeLayoutChange()
        data?.storeBytes(of: changed, as: Bool.self)
        return true
    case RetroEnv.setGeometry, RetroEnv.setSystemAVInfo:
        // Flycast changes its frame rate while a game runs (a PAL game switching to 60 Hz, the Dreamcast's own video
        // timing): the loop follows it when it has no sound to pace by, instead of keeping the rate from the start.
        // retro_system_av_info: the 20-byte geometry, then the timing (fps, a double) at offset 24. Emulation thread.
        if command == RetroEnv.setSystemAVInfo, let data, let session = activeSession, session.followsCoreTiming {
            let rate = data.load(fromByteOffset: 24, as: Double.self)
            if rate >= 10 && rate <= 240 { session.fps = rate }
        }
        // Both structures start with the geometry. Only cores shown at their reported aspect use it.
        guard let data, let session = activeSession, session.usesReportedAspect else {
            return LibretroHost.environment(command, data) ?? false
        }
        session.reportedAspect = Double(data.load(fromByteOffset: 16, as: Float.self))
        return true
    case RetroEnv.setHWRender:
        // A core that wants OpenGL ES is served here; any other API goes on to the Vulkan path.
        if let data, let session = activeSession, let hooks = OpenGLRenderContext.adopt(data) {
            session.openGLHooks = hooks
            return true
        }
        return LibretroHost.environment(command, data) ?? false
    default:
        // Core options, the log and hardware rendering.
        return LibretroHost.environment(command, data) ?? false
    }
}

#if DEBUG
private let hardwareTestPattern = ProcessInfo.processInfo.arguments.contains("-hwTestPattern")
#endif

private let videoCallback: RetroVideoRefresh = { data, width, height, pitch in
    if let session = activeSession, session.openGLHooks != nil {
        // RETRO_HW_FRAME_BUFFER_VALID: the frame is in the OpenGL framebuffer, not in memory.
        if let data, Int(bitPattern: data) == -1 { session.receiveOpenGLFrame(width: Int(width), height: Int(height)) }
        return
    }
    if let session = activeSession, session.usesHardwareRender {
        // `data` is a marker here, not pixels: non-nil means the core set a new image.
        #if DEBUG
        // Test hook: `-hwTestPattern` draws a test image in place of the core's frames.
        if hardwareTestPattern {
            if texel_hw_present_test_pattern(), session.frameCount % 60 == 0 {
                NSLog("texel-emu hw test pattern presented=%llu", texel_hw_presented_frames())
            }
            return
        }
        #endif
        session.receiveHardwareFrame(isNew: data != nil, width: Int(width), height: Int(height))
        return
    }
    // A core may report a hardware frame while its context is still being created (Dolphin does).
    // That marker is the address -1 and is not pixels.
    guard let data, UInt(bitPattern: data) != UInt.max else { return }
    activeSession?.receiveFrame(data, width: Int(width), height: Int(height), pitch: pitch)
}

private let audioSampleCallback: RetroAudioSample = { left, right in
    guard let session = activeSession, !session.mutesAudio else { return }
    var pair = [left, right]
    session.audio.push(&pair, frames: 1)
}

private let audioBatchCallback: RetroAudioSampleBatch = { samples, frames in
    if let samples, let session = activeSession, !session.mutesAudio { session.audio.push(samples, frames: frames) }
    return frames
}

private let inputPollCallback: RetroInputPoll = {
    // Run-ahead's hidden frames see the same buttons as the real frame they follow.
    guard let session = activeSession, !session.holdsInput else { return }
    session.pollPlayers()
}

/// During an online match (`NetplayEngine`) the core reads these in place of the two above: the engine has already
/// polled the controller and decided both players' inputs for the frame. Outside a match they aren't installed.
private let netplayInputPollCallback: RetroInputPoll = {}

private let netplayInputStateCallback: RetroInputState = { port, requested, index, id in
    guard let session = activeSession, port < 2 else { return 0 }
    let inputs = session.netplayInputs
    return (port == 0 ? inputs.0 : inputs.1).value(device: requested & 0xFF, index: index, id: id)
}

/// In a room with a PC (`PCNetplaySession`), up to four players: the session has decided every port's inputs.
private let pcNetplayInputStateCallback: RetroInputState = { port, requested, index, id in
    guard let session = activeSession, port < UInt32(PCNetplaySession.maxPlayers) else { return 0 }
    return session.pcInputs[Int(port)].value(device: requested & 0xFF, index: index, id: id)
}

private let inputStateCallback: RetroInputState = { port, requested, index, id in
    guard let session = activeSession else { return 0 }
    // A computer's keyboard and mouse, on whichever port the core reads them. Some computer cores (81) ask with the
    // subclassed device they were given (RETRO_DEVICE_SUBCLASS), so for computers only the base device counts.
    let device = session.computer != nil ? requested & 0xFF : requested
    if let computer = session.computer {
        if device == RetroDevice.keyboard { return computer.key(id) }
        if device == RetroDevice.mouse { return port == 0 ? computer.mouse(id) : 0 }
    }
    guard let input = session.playerInput(port) else { return 0 }
    if device == RetroDevice.pointer && input.system == .vita {
        return input.vitaPointerValue(panel: index, id: id)
    }
    if device == RetroDevice.analog { return input.axis(stick: index, axis: id) }
    if device == RetroDevice.pointer { return session.usesPointer && index == 0 ? input.pointerValue(id: id) : 0 }
    // Only the Jaguar's on-screen keypad presses keys; with it closed (and on every other console) nothing is down.
    if device == RetroDevice.keyboard { return input.keypadKey(id) }
    if device == RetroDevice.mouse { return 0 }
    // Arcade light-gun games: player 1's gun is the finger on the picture.
    if device == RetroDevice.lightgun {
        guard session.usesLightgun && port == 0 else { return 0 }
        // Flycast reads Start and the coin from the gun as well (its START and SELECT): the pad's Start and Select.
        if input.system == .naomi || input.system == .atomiswave, id == 6 || id == 7 {
            return input.current & (1 << (id == 6 ? 3 : 2)) != 0 ? 1 : 0
        }
        return input.lightgunValue(id: id)
    }
    // Device 1 is the standard joypad.
    guard device == RetroDevice.joypad else { return 0 }
    let buttons = session.blastemPad ? EmulatorSession.blastemButtons(input.current) : input.current
    if id == RetroDevice.joypadMask { return Int16(truncatingIfNeeded: buttons) }
    // 16 to 27: the shared keypad (GameInput.sharedKeypadSystems).
    return id < 32 && buttons & (1 << id) != 0 ? 1 : 0
}

/// Runs one game in a libretro core: owns the emulation thread, frame output, audio, input and saves.
@Observable
final class EmulatorSession {
    enum Phase: Equatable {
        case idle, running, paused
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    /// Counts calls to `stop`, so work that finishes after the player has left (a Neo Geo set being converted) can tell
    /// not to start the game.
    private(set) var stopCount = 0
    /// 1 is normal speed; 2 and 4 are fast-forward.
    var speed = 1 {
        didSet { speedFlag = onlineLocked ? 1 : max(1, speed) }
    }
    /// The game plays online (`OnlinePlay`): fast-forward, rewind, cheats and loading a save state stay off, so the
    /// game keeps in step with the server and the other players.
    @ObservationIgnored private(set) var onlineLocked = false
    /// The frame size the core reported, for layout.
    private(set) var frameSize = CGSize(width: 240, height: 160)
    private(set) var dsScreensSideBySide = false
    private var threeDSLayout = "default"

    var translationScreens: GameTextScreens {
        switch input.system {
        case .nds: return .ds
        case .n3ds: return .threeDS(DualScreenLayout.allCases.first { $0.azaharOption == threeDSLayout })
        default: return .single
        }
    }

    /// The Lynx picture's turn, one of `LynxRotation.values`, kept per game.
    private(set) var lynxRotation = LynxRotation.automatic

    func setLynxRotation(_ value: String, for game: Game) {
        lynxRotation = value
        LynxRotation.save(value, for: game)
        if input.system == .lynx { LibretroHost.options.setLynxRotation(value) }
    }

    func setThreeDSLayout(_ value: String) {
        threeDSLayout = value
        if input.system == .n3ds { LibretroHost.options.setThreeDSLayout(value) }
    }
    /// Frames actually produced per second, measured over the last second.
    private(set) var measuredFPS: Double = 0
    private(set) var discCount = 0
    private(set) var discNumber = 0
    private var playlistDiscNumbers: [Int] = []

    @ObservationIgnored let audio = GameAudio()
    @ObservationIgnored let input = GameInput()
    @ObservationIgnored private var additionalInputs: [GameInput] = []
    /// The controller in each player port. Controller rumble follows them (`ControllerRumble`).
    @ObservationIgnored private var seats: [GCController?] = [] {
        didSet { ControllerRumble.shared.setSeats(seats) }
    }
    @ObservationIgnored private var activeSecondaryPorts: [Int] = []
    /// Ports played by another phone joined as a controller (`PhonePadHost`), read from `RemotePads`. A real
    /// controller on the same port wins. Emulation thread (or before the core loads).
    @ObservationIgnored private var remotePorts: [Int] = []
    @ObservationIgnored private var playerCount = 1
    @ObservationIgnored private var motionPlus = false
    @ObservationIgnored private var wiiController = WiiController.nunchuk

    fileprivate func playerInput(_ port: UInt32) -> GameInput? {
        if port == 0 { return input }
        return port <= UInt32(additionalInputs.count) ? additionalInputs[Int(port) - 1] : nil
    }

    fileprivate func pollPlayers() {
        computer?.poll()
        input.poll(seats.first.flatMap { $0?.extendedGamepad })
        for port in activeSecondaryPorts {
            additionalInputs[port - 1].poll(seats[port]?.extendedGamepad, includeMenu: true)
        }
        for port in remotePorts where port < playerCount && (port >= seats.count || seats[port] == nil) {
            let player = additionalInputs[port - 1]
            let pad = RemotePads.shared.pad(port) ?? RemotePads.Pad()
            player.touchBits = pad.bits
            player.setTouchStick(0, x: pad.sticks[0], y: pad.sticks[1])
            player.setTouchStick(1, x: pad.sticks[2], y: pad.sticks[3])
            // Wii: the friend's phone points like a Wii Remote.
            if let aim = pad.aim { player.setPointer(x: aim.x, y: aim.y, pressed: true) }
            player.poll(nil)
        }
    }

    /// Phones joined as controllers took these ports (main thread). Plugged in between frames, like a controller.
    func updateRemotePlayers(_ ports: [Int]) {
        guard let core else {
            remotePorts = ports
            return
        }
        runBetweenFrames { [weak self, weak core] in
            guard let self, let core, self.core === core, !self.stopFlag else { return }
            let previous = self.remotePorts
            self.remotePorts = ports.filter { $0 > 0 && $0 < self.playerCount }
            for port in Set(previous).union(self.remotePorts) where port > 0 && port < self.playerCount {
                guard previous.contains(port) != self.remotePorts.contains(port) else { continue }
                if !self.remotePorts.contains(port) {
                    self.additionalInputs[port - 1].releaseAll()
                    self.additionalInputs[port - 1].poll(nil)
                }
                if core.kind != .flycast { self.connectPort(port, core: core) }
            }
        }
    }

    private static func fourControllerSeats(_ assigned: [GCController?]) -> [GCController?] {
        var seats = Array(assigned.prefix(4))
        seats.append(contentsOf: repeatElement(nil, count: 4 - seats.count))
        return seats
    }

    /// A controller was connected, disconnected or moved to another player (ControllerManager, on the main thread).
    /// The change is handed to the emulation thread and made there between two frames: the main thread never waits
    /// for the core (it used to take `coreLock` here, so a core stuck in a frame, or a long wait for the lock, froze
    /// the whole app the moment a controller was plugged in). Before the core is loaded the seats are just kept.
    func updatePlayers(_ assigned: [GCController?], motionPlus: Bool, wiiController: WiiController = .nunchuk) {
        input.wiiController = wiiController
        guard let core else {
            seats = assigned
            seatNames = assigned.map { seat in seat.map { $0.vendorName ?? "controller" } }
            self.motionPlus = motionPlus
            self.wiiController = wiiController
            return
        }
        let controllers = Self.fourControllerSeats(assigned)
        // Read from the controllers here, on the main thread, so the emulation thread only swaps references.
        let names: [String?] = controllers.map { seat in seat.map { $0.vendorName ?? "controller" } }
        let vitaTouchpad = input.system == .vita ? VitaRearTouchpad(controller: controllers.first.flatMap { $0 }) : nil
        // Weak: a change still queued when the game closes must not keep the closed core alive.
        runBetweenFrames { [weak self, weak core] in
            guard let self, let core, self.core === core, !self.stopFlag else { return }
            self.applyPlayers(controllers, names: names, vitaTouchpad: vitaTouchpad, motionPlus: motionPlus,
                              wiiController: wiiController, core: core)
        }
    }

    /// Names of the controllers in `seats`, for the connect and disconnect notes. Emulation thread (or before it runs).
    @ObservationIgnored private var seatNames: [String?] = []

    /// `updatePlayers`, on the emulation thread between frames, with no other thread inside the core.
    private func applyPlayers(_ controllers: [GCController?], names: [String?], vitaTouchpad: VitaRearTouchpad?,
                              motionPlus: Bool, wiiController: WiiController, core: LibretroCore) {
        let previous = seats
        let previousNames = seatNames
        let changedType = self.motionPlus != motionPlus || self.wiiController != wiiController
        self.motionPlus = motionPlus
        self.wiiController = wiiController
        // The Classic Controller has a right stick of its own; with the Remote it aims the pointer.
        let pointerStick = core.kind == .dolphin && input.system == .wii && wiiController != .classic
        for player in [input] + additionalInputs {
            player.wiiController = wiiController
            player.stickDrivesPointer = pointerStick
        }
        seats = controllers
        seatNames = names
        if input.system == .vita, previous.first.flatMap({ $0 }) !== controllers.first.flatMap({ $0 }) {
            input.bindVitaTouchpad(vitaTouchpad)
        }
        activeSecondaryPorts = (1..<playerCount).filter { controllers[$0] != nil }
        for port in 1..<playerCount where previous[port] != nil && controllers[port] == nil {
            additionalInputs[port - 1].releaseAll()
            additionalInputs[port - 1].poll(nil)
        }
        for index in 0..<playerCount where changedType || previous[index] !== controllers[index] {
            connectPort(index, core: core)
        }
        // Kestrel Lab diagnostics: each controller change during a game, so a freeze right after one shows in the log.
        for index in 0..<controllers.count {
            let before: GCController? = index < previous.count ? previous[index] : nil
            guard before !== controllers[index] else { continue }
            if before != nil {
                let name = (index < previousNames.count ? previousNames[index] : nil) ?? "controller"
                KestrelLog.write("\(diagnosticTime): controller disconnected: \(name), port \(index + 1); applied between frames")
            }
            if controllers[index] != nil {
                KestrelLog.write("\(diagnosticTime): controller connected: \(names[index] ?? "controller"), port \(index + 1); applied between frames")
            }
        }
    }

    /// Runs `work` on the emulation thread between two frames, without waiting for it. For a core whose work stays on
    /// that thread (OpenGL ES, Dolphin) it runs as it is; for the others it holds `coreLock`, as `withCore` does, so a
    /// save state or cheat change from the main thread can't overlap it. The thread picks it up at the top of its next
    /// loop, paused or not. Once a game has stopped, queued work does nothing (each job checks its core).
    private func runBetweenFrames(_ work: @escaping () -> Void) {
        let ownsCore = openGLHooks != nil || runsCoreWorkOnThread
        let job: () -> Void = { [weak self] in
            guard let self else { return }
            if ownsCore {
                work()
            } else {
                self.coreLock.lock()
                work()
                self.coreLock.unlock()
            }
        }
        jobLock.lock()
        if !threadExited { threadJobs.append(job) }
        jobLock.unlock()
    }

    @ObservationIgnored private var phoneMotion = false

    /// `aim`: the phone also aims the Wii pointer (`WiiPhoneMotion.aim`), when `enabled`.
    func setPhoneMotion(_ enabled: Bool, aim: Bool) {
        phoneMotion = enabled
        WiiPhoneMotion.shared.configure(enabled: enabled, paused: phase == .paused)
        setPhoneAim(aim)
        // Off the main thread (`offMain`): a core stuck in a frame doesn't freeze the pause menu's toggle.
        if let core, input.system == .wii { offMain { _ = self.withCore { self.connectPort(0, core: core) } } }
    }

    /// Aim with iPhone, while iPhone motion is on. Off, device motion runs only if the core reads the sensors.
    func setPhoneAim(_ aim: Bool) {
        let aims = aim && phoneMotion
        WiiPhoneMotion.shared.setAiming(aims)
        input.phoneAims = aims
    }

    /// The phone's attitude now points at the middle of the picture.
    func recenterPhoneAim() {
        WiiPhoneMotion.shared.recenter()
    }

    @ObservationIgnored private var handheldMotion: Bool?

    /// 3DS games only: real motion readings while on, a console lying still while off.
    func setHandheldMotion(_ enabled: Bool) {
        handheldMotion = enabled
        HandheldMotion.shared.configure(enabled: enabled, paused: phase == .paused)
    }

    func setRearTouch(_ rear: Bool) {
        // Before the game starts nothing else touches the core; then off the main thread, in order with the rest.
        guard core != nil else { input.setVitaRearOnly(rear); return }
        offMain { _ = self.withCore { self.input.setVitaRearOnly(rear) } }
    }

    func setSwing(_ enabled: Bool) {
        let update = {
            for player in [self.input] + self.additionalInputs { player.sticksSwing = enabled }
            LibretroHost.options.setSwing(enabled)
        }
        if core == nil { input.sticksSwing = enabled } else { offMain { _ = self.withCore(update) } }
    }

    private func connectPort(_ index: Int, core: LibretroCore) {
        let system = input.system
        let type = system == .wii && core.kind == .dolphin ? wiiController.device(motionPlus: motionPlus)
            // A NAOMI or Atomiswave gun game: player 1 holds the light gun (a finger on the picture).
            : core.kind == .flycast && usesLightgun && index == 0 ? RetroDevice.lightgun
            : Computers.portDevice(core.kind, port: index, joystick: gamePreferences.computerJoystick) ?? core.kind.controllerDevice(for: system)
        if index == 0 && type == nil { return }
        // In a room with a PC every port keeps its pad, seated or not (`pcNetplay`).
        let connected = index == 0 || seats[index] != nil || pcNetplay != nil || remotePorts.contains(index)
        core.setControllerPortDevice?(UInt32(index), connected ? type ?? RetroDevice.joypad : 0)
    }

    /// The layer frames are drawn into. Set by the screen view.
    // Retain the last software image on the main thread when a display scene is replaced mid-pause.
    @ObservationIgnored private(set) var presentedSoftwareFrame: CGImage?
    @ObservationIgnored private(set) weak var tvDisplayLayer: CALayer?
    @ObservationIgnored private(set) weak var displayLayer: CALayer?
    /// A DS skin can place each half of the same emulated frame on a separate surface.
    @ObservationIgnored private(set) weak var secondaryDisplayLayer: CALayer?

    /// The game's frames go to `view` from now on, unless a newer one on screen has them (`PictureSurfaceView`).
    func sendFrames(to view: GameSurfaceView, as role: PictureSurfaceView.Role) {
        let current = switch role { case .main: displayLayer; case .second: secondaryDisplayLayer; case .tv: tvDisplayLayer }
        guard current !== view.layer, view.takesOver(from: current, as: role) else { return }
        switch role {
        case .main: displayLayer = view.layer
        case .second: secondaryDisplayLayer = view.layer
        case .tv: tvDisplayLayer = view.layer
        }
        // A paused game makes no new frame: show the last one.
        if view.hardwareLayer == nil, view.layer.contents == nil, let frame = presentedSoftwareFrame {
            GameSurfaceView.show(frame, on: view.layer)
        }
    }

    /// The Metal layer a hardware-rendered core presents into. Nil for software cores. The screen view hosts it.
    private(set) var hardwareLayer: CAMetalLayer?
    /// TV mode, 3DS: a second Metal layer for the phone. The TV shows one screen through `hardwareLayer`, the phone the
    /// other through this one (TexelHardwareRender.c draws both from the same frame).
    private(set) var secondHardwareLayer: CAMetalLayer?
    /// Where the 3DS touch screen is in the core's picture (0...1), for the phone's touches while the screens are split.
    private(set) var tvTouchRect = CGRect(x: 0.1, y: 0.5, width: 0.8, height: 0.5)
    /// Layers handed to the renderer stay alive until the game ends: it may still hold a surface on one.
    @ObservationIgnored private var secondLayers: [CAMetalLayer] = []
    /// Read on the emulation thread: split the 3DS screens, and whether the TV shows the touch screen.
    @ObservationIgnored private var tvSplit = false
    @ObservationIgnored private var tvSplitSwapped = false
    @ObservationIgnored private var tvCrops: [Float] = []
    @ObservationIgnored fileprivate var usesHardwareRender = false
    @ObservationIgnored private var usesDirectPS2Metal = false
    /// Picture in Picture (GamePictureInPicture): the GPU draws this game's frames (Vulkan, Metal or OpenGL ES).
    var drawsOnGPU: Bool { usesHardwareRender || openGLHooks != nil }
    /// Picture in Picture can get this game's frames (not the PS2's direct Metal renderer, which presents on its own).
    var canFeedPictureInPicture: Bool { core != nil && !usesDirectPS2Metal }
    @ObservationIgnored private var ambientSerial: UInt64 = 0
    @ObservationIgnored private var ambientSource: ObjectIdentifier?

    /// Ambient glow, from the main thread: the newest tiny copy of the picture (BGRA, top row first) if it changed since
    /// the last call, and a request for the next one. Hardware cores scale it down on the GPU while presenting; software
    /// cores shrink the frame they last displayed.
    func ambientSample() -> (pixels: [UInt8], width: Int, height: Int)? {
        if usesHardwareRender {
            guard !usesDirectPS2Metal else { return nil }
            let width = Int(TEXEL_HW_AMBIENT_WIDTH), height = Int(TEXEL_HW_AMBIENT_HEIGHT)
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let serial = pixels.withUnsafeMutableBytes { texel_hw_copy_ambient($0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
            texel_hw_request_ambient()
            guard serial != 0, serial != ambientSerial else { return nil }
            ambientSerial = serial
            return (pixels, width, height)
        }
        guard let frame = presentedSoftwareFrame, ObjectIdentifier(frame) != ambientSource else { return nil }
        ambientSource = ObjectIdentifier(frame)
        let width = 64, height = 36
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (pixels, width, height) : nil
    }
    /// True while the running core takes touches on the game picture (a console with a touch screen).
    @ObservationIgnored private(set) var usesPointer = false
    /// An arcade light-gun game: touches on the picture aim and fire (`GameSurfaceView.aimsLightgun`).
    @ObservationIgnored private(set) var usesLightgun = false
    /// BlastEm reads the Sega pad from other libretro buttons than ClownMDEmu and Gearsystem, whose layout the app's pads,
    /// mappings and controllers use (`blastemButtons`).
    @ObservationIgnored fileprivate var blastemPad = false

    /// The app's Sega buttons (A on libretro Y, B on B, C on A, X on L, Y on X, Z on R; the Master System's 1 on B and 2
    /// on A) moved to where BlastEm reads them (libblastem.c: A on B, B on A, C on R, X on Y, Y on X, Z on L; 1 is its B and
    /// 2 its C). Everything else stays.
    static func blastemButtons(_ mask: UInt32) -> UInt32 {
        let moves: [(from: RetroPad, to: RetroPad)] = [(.y, .b), (.b, .a), (.a, .r), (.l, .y), (.x, .x), (.r, .l)]
        var result = mask
        for move in moves { result &= ~move.from.bit }
        for move in moves where mask & move.from.bit != 0 { result |= move.to.bit }
        return result
    }
    @ObservationIgnored private var hardwareFrameSize = CGSize.zero
    /// Set when the core asked for an OpenGL ES context. Its context lives on the emulation thread.
    @ObservationIgnored fileprivate var openGLHooks: OpenGLRenderContext.Hooks?
    /// Set for cores whose frames are not square-pixelled; see `LibretroCore.Kind.usesReportedAspect`.
    @ObservationIgnored fileprivate var usesReportedAspect = false
    /// Width over height as the core last reported it, or 0.
    @ObservationIgnored fileprivate var reportedAspect = 0.0
    /// Whether the core leaves turning its picture to the app, and how far: quarter turns counter-clockwise. The aspect
    /// it reports is already the turned one.
    @ObservationIgnored fileprivate var turnsPicture = false
    @ObservationIgnored fileprivate var quarterTurns = 0
    @ObservationIgnored private var openGLContext: OpenGLRenderContext?
    @ObservationIgnored private var openGLFrames = 0
    @ObservationIgnored private var threadFinished = DispatchSemaphore(value: 0)
    /// Work the main thread handed to the emulation thread (see `withCore`).
    @ObservationIgnored private var threadJobs: [() -> Void] = []
    @ObservationIgnored private let jobLock = NSLock()
    /// Set for cores that must be saved and loaded from the thread that runs them (Dolphin on one thread
    /// hands the work to "the CPU thread", which is this one, and waits for it).
    @ObservationIgnored private var runsCoreWorkOnThread = false

    @ObservationIgnored fileprivate var pixelFormat: RetroPixelFormat = .xrgb1555
    private(set) var displayedVitaFrame = false
    @ObservationIgnored private var vitaSystemAccess: VitaSystemFiles.Access?
    @ObservationIgnored private var core: LibretroCore?
    @ObservationIgnored private var gameID = UUID()
    @ObservationIgnored private var romData = Data()
    @ObservationIgnored private var thread: Thread?
    @ObservationIgnored private let coreLock = NSLock()
    @ObservationIgnored private var stopFlag = false
    @ObservationIgnored private var pauseFlag = false
    @ObservationIgnored private var speedFlag = 1
    @ObservationIgnored fileprivate var presentFrame = true
    @ObservationIgnored fileprivate var fps = 60.0
    /// The core can change its frame rate during play (SET_SYSTEM_AV_INFO) and the loop follows it. Flycast only, so the
    /// other cores' pacing stays exactly as it was.
    @ObservationIgnored fileprivate var followsCoreTiming = false
    /// The core's audio sample rate, for pacing by sound (`followsCoreTiming`).
    @ObservationIgnored private var audioRate = 0.0
    /// Sound latency (`SoundLatency`) for this game. Automatic leaves `GameAudio` and the frame pacing as they always were.
    @ObservationIgnored private var soundLatency = SoundLatency.automatic
    /// True with a latency other than Automatic: the run loop steers its pacing by the sound queue. Emulation thread.
    @ObservationIgnored private var pacesBySound = false
    @ObservationIgnored private var pixels = [UInt32]()
    @ObservationIgnored private var lastImage: CGImage?
    @ObservationIgnored private var snapshotSerial: UInt64 = 0
    /// Kestrel Lab diagnostics for a picture that stops while the game goes on (`checkPicture`). Emulation thread.
    @ObservationIgnored private var pictureWatch = PictureWatch()
    /// Software frames the main thread put on the display layers, counted against `pictureWatch.presented`.
    @ObservationIgnored private let shownFrames = OSAllocatedUnfairLock(initialState: 0)
    /// Watches the emulation and main threads from its own timer, so a stall is noted even when this thread is stuck.
    @ObservationIgnored private let watchdog = EmulationWatchdog()
    /// Software frames handed to the main thread and not yet put up. Past `presentBacklog`, frames aren't queued, so a
    /// main thread that stops answering doesn't pile up pictures until iOS ends the app for its memory.
    @ObservationIgnored private let pendingPresents = OSAllocatedUnfairLock(initialState: 0)
    private static let presentBacklog = 8
    /// Cheat codes the core was given when the game started or the cheats last changed, for the diagnostics.
    @ObservationIgnored private var cheatCodesOn = 0
    /// The game's title, for the cheat freeze hint's notes (`CheatFreezeWatch`).
    @ObservationIgnored private var cheatWatchTitle = ""
    // jobLock protects the registered request. Only the emulation thread arms or consumes nextTextFrame.
    @ObservationIgnored private var registeredTextFrame: ThreeDSTextFrameRequest?
    @ObservationIgnored private var nextTextFrame: ThreeDSTextFrameRequest?
    @ObservationIgnored private var pendingScreenshot: (done: DispatchSemaphore, pause: Bool)?
    @ObservationIgnored private var lastBatterySave = Data()
    /// melonDS DS only: where the usual DS core keeps this game's save, copied in before the game starts and back
    /// after every save (NintendoWFC.dsLegacySave).
    @ObservationIgnored private var dsLegacySave: URL?
    @ObservationIgnored private(set) var frameCount = 0
    /// Quick-rewind snapshots captured between frames when the player has access.
    @ObservationIgnored let history = RewindHistory()
    @ObservationIgnored private var historyEnabled = false
    func setRewindEnabled(_ enabled: Bool) {
        let on = enabled && !onlineLocked
        guard core != nil else {
            historyEnabled = on
            if !on { history.clear() }
            return
        }
        // Off the main thread, in order with the other requests (`offMain`).
        offMain {
            self.lockCore(caller: "setRewindEnabled")
            self.historyEnabled = on
            if !on { self.history.clear() }
            self.coreLock.unlock()
        }
    }
    @ObservationIgnored private var lastHistoryFrame = 0
    @ObservationIgnored private var rewindFrame = 0
    /// Frames between rewind captures. Kestrel Labs rewind on large-state consoles starts at half the rate and slows
    /// down further, or stops for the game, when capturing takes too long.
    @ObservationIgnored private var historyInterval = RewindHistory.interval
    @ObservationIgnored private var heavyRewind = false
    @ObservationIgnored private var slowCaptures = 0
    @ObservationIgnored private var rewindPlan = GameSystem.n64.rewindPlan
    /// RetroAchievements runs for this game (signed in and a supported console); only then does each frame check it.
    @ObservationIgnored private var achievementsActive = false
    /// Where the game is on the rewind timeline. Waits a quarter of a second at most for the core: past that, the newest
    /// quick-rewind capture's time, so opening quick rewind never freezes the app.
    var rewindTime: Double {
        withCore(within: 0.25) { Double(self.rewindFrame) / self.fps } ?? history.snapshot().last?.time ?? 0
    }

    // Run-ahead (see `RunAhead`). Read and changed on the emulation thread, or elsewhere under `coreLock`.
    /// The game's core and console can run ahead (set when the game starts).
    @ObservationIgnored private var runAheadAllowed = false
    /// Frames the player chose, 0 for off.
    @ObservationIgnored private var runAheadChoice = 0
    /// Frames run ahead now: the choice, or fewer once it proved too slow. 0 skips all run-ahead work.
    @ObservationIgnored private var runAheadFrames = 0
    /// Rises with each frame that took too long and falls with each that didn't.
    @ObservationIgnored private var runAheadSlowFrames = 0
    /// Frames in a row the core couldn't save or had no state to save.
    @ObservationIgnored private var runAheadFailures = 0
    @ObservationIgnored private var runAheadState = Data()
    /// True during a run-ahead frame; the callbacks then follow the two flags below.
    @ObservationIgnored fileprivate var runAheadActive = false
    @ObservationIgnored fileprivate var mutesAudio = false
    @ObservationIgnored fileprivate var holdsInput = false

    // MARK: Online play with a friend (Netplay)

    /// The match's engine; nil whenever no match is on, which is all the emulation loop checks.
    @ObservationIgnored private var netplay: NetplayEngine?
    /// The match this game was started for (main thread).
    @ObservationIgnored private(set) var netplayMatch: NetplayMatch?
    /// Both players' inputs for the frame the core is running (emulation thread).
    @ObservationIgnored fileprivate var netplayInputs = (NetInput(), NetInput())
    /// The guest plays with the host's saves: nothing it saves during the match is kept.
    @ObservationIgnored private var netplayGuest = false
    /// A room with Kestrel Lab for Windows (`PCNetplay`): the room this game started in (main thread), its session while
    /// it runs (emulation thread; nil once it ends), every port's inputs for the frame, and the states it has loaded.
    @ObservationIgnored private var pcAttachment: PCNetplay.Attachment?
    @ObservationIgnored private var pcNetplay: PCNetplaySession?
    @ObservationIgnored fileprivate var pcInputs = [NetInput](repeating: NetInput(), count: PCNetplaySession.maxPlayers)
    @ObservationIgnored private var pcLoads = 0
    /// The file this game was started from: a GameCube room's host finds its memory card saves by its disc header.
    @ObservationIgnored private var pcGameFile: URL?
    /// Joined a PC's room: playing the host's game, whose automatic saves aren't kept here. Main thread.
    var joinedPCRoom: Bool { pcAttachment.map { !$0.isHost } ?? false }
    /// The game plays in a room with a PC or Android right now (host or joiner). No save state is taken on one device
    /// alone meanwhile: on some cores (mupen64plus-next) taking or loading one runs a hidden frame, which would leave
    /// this game a frame ahead of the others.
    var playsInPCRoom: Bool { pcNetplay != nil }

    /// A message for the player when run-ahead stepped back or stopped. The player shows it and clears it.
    private(set) var runAheadNotice: String?

    func clearRunAheadNotice() { runAheadNotice = nil }

    /// The player's choice for this game, from the main thread. Applies from the next frame.
    /// Game settings can change the sound latency while the game runs; an unchanged choice touches nothing.
    func setSoundLatency(_ choice: SoundLatency) {
        guard core != nil else { soundLatency = choice; return }
        offMain { self.withCore {
            guard choice != self.soundLatency else { return }
            self.soundLatency = choice
            self.audio.setLatency(milliseconds: choice.milliseconds, sampleRate: self.audioRate)
            self.pacesBySound = choice != .automatic
        } }
    }

    func setRunAhead(_ choice: RunAhead) {
        guard core != nil else { runAheadChoice = choice.rawValue; return }
        offMain { self.withCore {
            // Unchanged (Game settings closed without touching it): keep any step back already made.
            guard choice.rawValue != self.runAheadChoice else { return }
            self.runAheadChoice = choice.rawValue
            self.runAheadFrames = self.runAheadAllowed ? choice.rawValue : 0
            self.runAheadSlowFrames = 0
            self.runAheadFailures = 0
            if self.runAheadFrames == 0 { self.runAheadState = Data() }
        } }
    }

    // MARK: Lifecycle

    @ObservationIgnored fileprivate var gameSystemDirectory: CoreSaveDirectory?
    @ObservationIgnored fileprivate var gameSaveDirectory: CoreSaveDirectory?
    /// The system directory for cores that keep their own folder in System (`Computers.systemFolder(for:)`).
    @ObservationIgnored fileprivate var coreSystemDirectory: CoreSaveDirectory?
    /// The keyboard and mouse of a home computer core; nil for consoles.
    @ObservationIgnored private(set) var computer: ComputerInput?
    var translatedLines: [GameTextLine] = []
    private(set) var gamePreferences = GamePreferences()
    /// LCD grid, CRT or scanlines over the picture; the screen views draw it (software frames) or the hardware
    /// presenter does (PSP). Game settings can change it while the game runs.
    private(set) var screenEffect = ScreenEffect.none
    @ObservationIgnored private(set) var screenEffectParameters = SIMD4<Float>.zero

    /// Set when the game has run below full speed for a while with an effect on; the player offers to turn it off.
    private(set) var screenEffectSlowdown = false
    @ObservationIgnored private var effectSpeedWatch = ScreenEffectSpeedWatch()
    @ObservationIgnored private var keepsEffectWhenSlow = false

    func setScreenEffect(_ effect: ScreenEffect, for system: GameSystem, keepWhenSlow: Bool = false) {
        let effect = ScreenEffect.supports(system) ? effect : .none
        screenEffectParameters = effect.parameters(for: system)
        keepsEffectWhenSlow = keepWhenSlow
        if screenEffect != effect {
            screenEffect = effect
            effectSpeedWatch = ScreenEffectSpeedWatch()
        }
        if screenEffectSlowdown { screenEffectSlowdown = false }
        if system == .psp { texel_hw_set_screen_effect(effect.hardwareCode, screenEffectParameters.x, screenEffectParameters.y) }
    }

    /// The player kept the effect after the slowdown notice (or let it pass): no more notices this session.
    func dismissScreenEffectSlowdown() {
        screenEffectSlowdown = false
        keepsEffectWhenSlow = true
    }

    /// Once a second, on the main thread.
    private func watchEffectSpeed(_ measured: Double) {
        let counting = screenEffect != .none && !keepsEffectWhenSlow && !screenEffectSlowdown && phase == .running && speed == 1
        if effectSpeedWatch.record(framesPerSecond: measured, fullSpeed: fps, counting: counting) {
            NSLog("texel-effect: %@ on, game at %.1f of %.1f fps; offering to turn it off", screenEffect.rawValue, measured, fps)
            screenEffectSlowdown = true
        }
    }
    var dsTopScreenOnTV = false

    /// TV mode for the 3DS: the TV shows one screen, the phone the other (the touch screen unless `swapped`).
    /// Off, both screens go back to the one picture.
    func setThreeDSTVSplit(_ on: Bool, swapped: Bool) {
        tvSplitSwapped = swapped
        tvSplit = on
        if on, secondHardwareLayer == nil {
            let layer = SecondaryMetalLayer()
            layer.isOpaque = true
            layer.framebufferOnly = true
            layer.pixelFormat = .bgra8Unorm
            layer.drawableSize = CGSize(width: 640, height: 480)
            secondLayers.append(layer)
            secondHardwareLayer = layer
            texel_hw_set_second_layer(Unmanaged.passUnretained(layer).toOpaque())
        } else if !on, secondHardwareLayer != nil {
            texel_hw_set_second_layer(nil)
            texel_hw_set_crops(nil, nil)
            secondHardwareLayer = nil
        }
    }

    /// Emulation thread: crops each output to its 3DS screen, from where the core drew them this frame.
    private func updateTVCrops() {
        guard let getRects = core?.threeDSGetScreenRects else { return }
        var values = [Float](repeating: 0, count: 8)
        let count = values.withUnsafeMutableBufferPointer { getRects($0.baseAddress, UInt32($0.count)) }
        guard count == 2 else { return }
        let top = Array(values[0..<4]), touch = Array(values[4..<8])
        let crops = tvSplitSwapped ? touch + top : top + touch
        guard crops != tvCrops else { return }
        tvCrops = crops
        crops.withUnsafeBufferPointer { all in texel_hw_set_crops(all.baseAddress, all.baseAddress! + 4) }
        let rect = CGRect(x: CGFloat(touch[0]), y: CGFloat(touch[1]), width: CGFloat(touch[2]), height: CGFloat(touch[3]))
        DispatchQueue.main.async { [weak self] in
            if let self, self.tvTouchRect != rect { self.tvTouchRect = rect }
        }
    }

    func start(game: Game, fileURL: URL) {
        start(game: game, fileURL: fileURL, discNumbers: [])
    }

    func start(game: Game, fileURL: URL, discNumbers: [Int]) {
        guard phase == .idle else { return }
        playlistDiscNumbers = discNumbers
        presentedSoftwareFrame = nil
        lastImage = nil
        snapshotSerial = 0
        dsScreensSideBySide = false
        #if DEBUG
        // Screenshot mode: a reel of prepared pictures plays in place of a game, for any console.
        let stillPicture = ScreenshotMode.isOn && fileURL.pathExtension == StillCore.fileExtension
        #else
        let stillPicture = false
        #endif
        // Consoles with more than one core use the one chosen in Game settings or Settings › Emulator cores (CoreChoice).
        var chosenEngine = LibretroCore.Kind.forGame(game, file: fileURL)
        // A DS game with Nintendo Wi-Fi on plays on melonDS DS, the DS core with Wi-Fi (NintendoWFC).
        if game.system == .nds && NintendoWFC.usesDSCore(game: game.id) { chosenEngine = LibretroCore.Kind.melondsDS }
        // A room with a PC or Android plays on the core every app shares, for this session only; the game keeps its own
        // (fastest) core otherwise.
        var roomLibrary: String?
        if NetplayLobby.shared.match(for: game.id) == nil, PCNetplay.shared.attachment(for: game.id) != nil,
           let shared = PCNetplay.crossPlayCores[game.system] {
            chosenEngine = shared
            roomLibrary = PCNetplay.roomLibraries[game.system]
        }
        // Quake II's mission packs are builds of their own, picked in Game settings (ExtrasBatch.swift).
        let engine: LibretroCore.Kind? = game.system == .quake2 ? LibretroCore.Kind.quake2Pack(GamePreferences.read(game.id).computerModel) : chosenEngine
        guard let kind = stillPicture ? LibretroCore.Kind.mgba : engine else {
            phase = .failed(String(format: "The %@ core isn't in this build yet.".localized, game.system.name))
            return
        }
        do {
            #if DEBUG
            let core = try stillPicture ? LibretroCore(stillPictureAs: kind) : LibretroCore(kind: kind, library: roomLibrary)
            #else
            let core = try LibretroCore(kind: kind, library: roomLibrary)
            #endif
            blastemPad = kind == .blastem
            // Cores that open the file themselves get only its path.
            romData = kind.needsFullPath ? Data() : try Data(contentsOf: fileURL, options: .mappedIfSafe)
            gameID = game.id
            heavyRewind = game.system.adaptiveRewind
            history.configure(heavy: heavyRewind, long: game.system.longQuickRewind)
            rewindPlan = game.system.rewindPlan
            historyInterval = heavyRewind ? rewindPlan.start : RewindHistory.interval
            slowCaptures = 0
            lastHistoryFrame = 0
            rewindFrame = 0
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            gameSystemDirectory = kind == .armsx2 ? try CoreSaveDirectory(GameMemoryCards.preparePS2(for: game.id, support: support)) : nil
            if kind == .flycast {
                gameSaveDirectory = try CoreSaveDirectory(support.appendingPathComponent("MemoryCards/Dreamcast/" + game.id.uuidString))
            } else if kind == .beetleSaturn || kind == .yabause {
                // The Saturn cores name their own save files after the game file (Yabause's backup RAM, Beetle's cartridge
                // memory and clock), so each game gets its own folder.
                gameSaveDirectory = try CoreSaveDirectory(support.appendingPathComponent("MemoryCards/Saturn/" + game.id.uuidString))
            } else if kind == .clownmdemu && game.system == .segaCD {
                // clownmdemu keeps the Mega CD's backup RAM as its own .brm files in the save directory, so each game
                // gets its own folder, as on the Saturn. Genesis cartridges keep using the app's battery saves.
                gameSaveDirectory = try CoreSaveDirectory(support.appendingPathComponent("MemoryCards/SegaCD/" + game.id.uuidString))
            } else if kind == .ngp || kind == .handy {
                // Beetle NeoPop writes the cartridge's flash memory (.flash) and Handy the cartridge's EEPROM (.eeprom) to
                // the save directory under the game's name, so each game gets its own folder.
                let folder = kind == .ngp ? "NeoGeoPocket/" : "Lynx/"
                gameSaveDirectory = try CoreSaveDirectory(support.appendingPathComponent("MemoryCards/" + folder + game.id.uuidString))
            } else if kind == .geolith {
                // Geolith writes the MVS backup RAM (.nv), the cartridge RAM (.srm), the memory card (.mcr) and the Neo Geo
                // CD's backup RAM (.brm) to the save directory under the game's name when the game closes, so each game
                // gets its own folder, as on the Saturn.
                gameSaveDirectory = try CoreSaveDirectory(support.appendingPathComponent("MemoryCards/NeoGeo/" + game.id.uuidString))
                PadSpec.neoGeoCoin = !NeoGeo.isDisc(fileURL) && NeoGeo.runsAsArcade
            } else if kind == .pokemini {
                // PokeMini writes the console's EEPROM (.eep) to the save directory under the game's name when the game
                // closes, so each game gets its own folder.
                gameSaveDirectory = try CoreSaveDirectory(support.appendingPathComponent("MemoryCards/PokemonMini/" + game.id.uuidString))
            } else if LibretroCore.Kind.thirdBatchSaveFolder.contains(kind) {
                // The third batch's engines that write their own files to the save directory under the game's name
                // (Vircon32's memory card, fake-08's cart data, Uzebox EEPROM...): each game gets its own folder.
                gameSaveDirectory = try CoreSaveDirectory(support.appendingPathComponent("MemoryCards/More/" + game.id.uuidString))
            } else if let folder = Computers.saveFolder(for: kind, game: game.id) {
                // Home computers: saves, disk writes and the cores' own files (Computers).
                gameSaveDirectory = try CoreSaveDirectory(folder)
            } else if let folder = Engines.saveFolder(for: kind, game: game.id) {
                // Game engines: each game's own saves (Engines).
                gameSaveDirectory = try CoreSaveDirectory(folder)
            } else { gameSaveDirectory = nil }
            if kind == .blueMSX { Computers.prepareBlueMSX() }
            // The machine the player chose for this game, on computers that offer one (Computers.modelChoices).
            let computerPreferences = GamePreferences.read(game.id)
            if kind.isSecondComputer { Computers.prepareSecondSet(kind, model: computerPreferences.computerModel) }
            if kind.isEngine { Engines.prepare(for: kind, saveFolder: Engines.saveFolder(for: kind, game: game.id)) }
            coreSystemDirectory = try (Computers.systemFolder(for: kind) ?? Engines.systemFolder(for: kind)).map { try CoreSaveDirectory($0) }
            if let problem = Computers.loadProblem(for: kind, system: game.system, file: fileURL, model: computerPreferences.computerModel)
                ?? Engines.loadProblem(for: kind, file: fileURL) {
                throw LibretroError.guest(problem)
            }
            // The file the core opens: a computer that writes to its disks plays the game's own copy of them (Computers.launchFile).
            // A NAOMI or Atomiswave game opens from a folder beside its parent, BIOS and GD-ROM disc images (NaomiSets).
            // A Quake folder without its id1 level is opened through one (Engines.launchURL).
            let launchURL = kind == .flycast && [.naomi, .atomiswave].contains(game.system)
                ? NaomiSets.stage(fileURL, gamesFolder: fileURL.deletingLastPathComponent().deletingLastPathComponent())
                : kind.isComputer ? Computers.launchFile(for: kind, file: fileURL, game: game.id) : Engines.launchURL(for: kind, file: fileURL)
            // ScummVM takes typed keys and the mouse's right button (a two-finger tap) as a computer does.
            computer = kind.isComputer || kind == .scummvm ? ComputerInput() : nil
            computer?.typesForAppleII = kind == .applewin
            if kind == .mame {
                // MAME finds a clone's parent set, BIOS and device ROMs by name in its ROM folders, while each library game
                // has a folder of its own: link the library's arcade sets where the core looks (ArcadeSets).
                ArcadeSets.linkLibrary(gamesFolder: fileURL.deletingLastPathComponent().deletingLastPathComponent())
                // The on-screen buttons follow the game: as many as it has, lettered A to D on the Neo Geo.
                let name = fileURL.deletingPathExtension().lastPathComponent
                PadSpec.arcadeButtons = ArcadeSets.set(named: name)?.buttons ?? 6
                PadSpec.arcadeNeoGeo = ArcadeSets.runsOnNeoGeo(name)
            }
            dsLegacySave = kind == .melondsDS ? NintendoWFC.dsLegacySave(launchURL: launchURL) : nil
            activeSession = self
            pictureWatch = PictureWatch()
            shownFrames.withLock { $0 = 0 }
            KestrelLog.beginSession("\(game.system.name) on \(kind.rawValue): \(game.displayTitle)")
            gamePreferences = GamePreferences.read(game.id)
            effectSpeedWatch = ScreenEffectSpeedWatch()
            setScreenEffect(gamePreferences.screenEffect(for: game.system), for: game.system,
                            keepWhenSlow: gamePreferences.keepsScreenEffectWhenSlow == true)
            dsTopScreenOnTV = (game.system == .nds || game.system == .n3ds) && gamePreferences.dsTopScreenOnTV != false
            // Texture folders are links into Files › Texture Packs; make sure they are in place before the core looks.
            if gamePreferences.hdTextures == true, TexturePacks.supports(game.system) { TexturePacks.linkFolders() }
            let online = OnlinePlay.Launch(system: game.system, kind: kind, game: game.id)
            let match = NetplayLobby.shared.match(for: game.id)
            // A room with a PC, when this is its game (never together with a Game Center match).
            let pcRoom = match == nil ? PCNetplay.shared.attachment(for: game.id) : nil
            let pcJoiner = pcRoom.map { !$0.isHost } ?? false
            netplayMatch = match
            netplay = nil
            pcAttachment = pcRoom
            pcNetplay = nil
            netplayGuest = match.map { !$0.isHost } ?? pcJoiner
            onlineLocked = online.isOn || match != nil || pcRoom != nil
            speedFlag = onlineLocked ? 1 : max(1, speed)
            // The player turned rewind on before the game started; online it stays off.
            if onlineLocked { historyEnabled = false; history.clear() }
            var overrides = kind.optionDefaults(for: game.system, file: fileURL)
                .merging(gamePreferences.launchOptions(for: game.system, kind: kind)) { _, chosen in chosen }
                .merging(TexturePacks.coreOptions(for: game, file: fileURL, enabled: gamePreferences.hdTextures == true)) { _, pack in pack }
                .merging(online.coreOptions) { _, network in network }
            if let match {
                // A match plays with the host's options, except how the picture looks on each phone.
                overrides = overrides.filter { Netplay.isLocalOption($0.key) }
                    .merging(match.settings.options.filter { !Netplay.isLocalOption($0.key) }) { _, host in host }
                    .merging(Netplay.forcedOptions(for: kind)) { _, forced in forced }
            }
            // Joining a PC's room: exactly the host's core options, and the core's own defaults for the rest, as the PC
            // runs them (it sends every option it sets).
            if let pcRoom, pcJoiner { overrides = pcRoom.hostOptions }
            if pcRoom != nil, let forced = PCNetplay.roomOptions[game.system] { overrides.merge(forced) { _, room in room } }
            // Online GameCube and Wii: new shaders are built in the background and what needs them is skipped for those
            // frames, instead of the game stopping while they compile. Only the picture differs: rooms keep EFB access and
            // bounding box off, so nothing drawn gets back into the game. Each device's own (isLocalOption).
            if (pcRoom != nil || match != nil), kind == .dolphin { overrides["dolphin_shader_compilation_mode"] = "3" }
            // A large console's match (kestrel-android docs/online-cores.md, section 4): what every device sets, so the start
            // depends on neither this device's clock nor chance. Dolphin reads the clock from the environment below.
            if let start = pcRoom?.matchStart {
                overrides["kestrel_seed"] = "1"
                if kind == .dolphin { overrides["dolphin_netplay_rtc"] = String(start.clock) }
                // MAME's save folder is the match's: it reads the host's NVRAM from <folder>/mame/nvram/<set> and writes
                // there, so the player's own isn't touched (a host gets the match's back when the game closes).
                if kind == .mame { gameSaveDirectory = try CoreSaveDirectory(start.folder) }
            }
            // Joining a room the small way (the host's state is loaded): a core that keeps its saves as files of its own
            // (Beetle Saturn's backup RAM, the Sega CD's) plays from an empty folder, so the guest's own saves are never
            // opened or written (online-cores.md, section 5).
            if pcJoiner, pcRoom?.matchStart == nil, gameSaveDirectory != nil {
                let guest = FileManager.default.temporaryDirectory.appending(path: "RoomGuestSaves", directoryHint: .isDirectory)
                try? FileManager.default.removeItem(at: guest)
                gameSaveDirectory = try CoreSaveDirectory(guest)
            }
            LibretroHost.prepare(for: kind, overrides: overrides, netplay: match != nil || pcJoiner, exactOptions: pcJoiner)
            // Controller rumble: the core is offered the rumble interface only when it is on for this game.
            ControllerRumble.shared.begin(on: ControllerRumble.isOn(for: gamePreferences))
            online.apply(kind: kind)
            Self.setNetplayEnvironment(match, pcMatch: pcRoom?.matchStart, kind: kind)
            pcGameFile = fileURL
            // Engines that take the game language from the environment (the Vita's) read it when the game loads.
            if let language = GameLanguage.environment(for: game.system, language: gamePreferences.language(for: game.system)) {
                setenv(language.name, language.value, 1)
            }
            if kind == .armsx2 {
                // The game's own settings file: ARMSX2 has no core option for HD texture replacement.
                TexturePacks.setPS2Replacements(gamePreferences.hdTextures == true,
                                                settings: GameMemoryCards.ps2Root(for: game.id, support: support))
            }
            if game.system == .wii { LibretroHost.options.setSwing(input.sticksSwing) }
            if kind == .azahar { LibretroHost.options.setThreeDSLayout(threeDSLayout) }
            if game.system == .lynx {
                lynxRotation = LynxRotation.saved(for: game)
                LibretroHost.options.setLynxRotation(lynxRotation)
            }
            usesHardwareRender = false
            openGLHooks = nil
            threadFinished = DispatchSemaphore(value: 0)
            threadExited = false
            input.system = game.system
            usesReportedAspect = kind.usesReportedAspect || stillPicture
            followsCoreTiming = kind == .flycast
            turnsPicture = kind == .flycast
            quarterTurns = 0
            usesPointer = kind.usesPointer
            usesLightgun = (kind == .mame && ArcadeSets.set(for: fileURL)?.usesLightgun == true)
                || (kind == .flycast && NaomiSets.usesLightgun(fileURL))
            runsCoreWorkOnThread = kind == .dolphin
            input.pointerCalibration = kind.pointerCalibration
            input.stickDrivesPointer = kind == .dolphin && game.system == .wii && wiiController != .classic
            reportedAspect = 0
            #if os(iOS) && !targetEnvironment(simulator)
            let environment = ProcessInfo.processInfo.environment
            let directMetal = kind == .armsx2 && core.setPS2MetalLayer != nil
                && core.pausePS2Metal != nil && core.capturePS2Metal != nil
                && environment["TEXEL_DIRECT_METAL"] != "0"
                && (KestrelLabs.ps2MetalEverywhere || GameIdentifier.serial(primary: fileURL, extras: [], system: .ps2) == "SCUS97399")
                && Self.canLoadPS2MetalShaders()
            #else
            let directMetal = false
            #endif
            let layer = kind.usesHardwareRender ? LibretroHost.makeLayer(directPS2: directMetal) : nil
            if directMetal, let layer {
                core.setPS2MetalLayer?(Unmanaged.passUnretained(layer).toOpaque())
            }

            core.setEnvironment(environmentCallback)
            // Mesen's setters install callbacks on objects constructed by retro_init.
            let initializesFirst = kind == .mesen || kind == .mesens
            if initializesFirst { core.initialize() }
            core.setVideoRefresh(videoCallback)
            core.setAudioSample(audioSampleCallback)
            core.setAudioSampleBatch(audioBatchCallback)
            core.setInputPoll(inputPollCallback)
            core.setInputState(inputStateCallback)
            if !initializesFirst { core.initialize() }
            // Flycast reads its Maple accessories before loading the disc. Other cores
            // connect theirs afterward. An unassigned session uses the current pad in port 1.
            seats = Self.fourControllerSeats(seats.isEmpty ? [GCController.current] : seats)
            if kind == .flycast {
                for index in 0..<4 { connectPort(index, core: core) }
            }

            if kind == .vita {
                displayedVitaFrame = false
                let license = VitaContent.at(fileURL).flatMap { VitaLicenseStore().resolve(for: $0, launchFile: fileURL) }
                // Without a license the game is told it is the full version (SKU flag 3), not a trial.
                core.setVitaSKUFlag?(license?.skuFlag ?? 3)
                vitaSystemAccess = ProcessInfo.processInfo.environment["TEXEL_VITA_SYSTEM_FILES"] == "none"
                    ? nil : VitaSystemFiles().accessForPlay()
                #if DEBUG
                NSLog("texel-vita system services: %@", vitaSystemAccess == nil ? "built-in" : "personal firmware")
                #endif
                if let path = vitaSystemAccess?.root.path {
                    path.withCString { core.setVitaSystemRoot?($0) }
                } else {
                    core.setVitaSystemRoot?(nil)
                }
            }
            let loaded = launchURL.path.withCString { path in
                romData.withUnsafeBytes { bytes -> Bool in
                    var info = RetroGameInfo(path: path, data: kind.needsFullPath ? nil : bytes.baseAddress, size: bytes.count, meta: nil)
                    return withUnsafePointer(to: &info) { core.loadGame(UnsafeRawPointer($0)) }
                }
            }
            guard loaded else {
                let detail = kind == .vita ? core.bootError?().map { String(cString: $0) }
                    : kind == .azahar ? (core.azaharLoadError.flatMap(ThreeDSLoadProblem.fromCore)
                        ?? ThreeDSLoadProblem.explain(LibretroHost.lastCoreMessage, fileName: fileURL.lastPathComponent))
                    : kind == .mame ? ArcadeSets.loadProblem(for: fileURL)
                    : kind == .geolith ? NeoGeo.loadProblem(for: fileURL)
                    : nil
                core.deinitialize()
                core.setPS2MetalLayer?(nil)
                activeSession = nil
                if let detail { throw LibretroError.guest(detail) }
                throw LibretroError.loadFailed
            }
            // Some cores start with no controller plugged in.
            if game.system == .vita { input.bindVitaTouchpad(VitaRearTouchpad(controller: seats[0])) }
            playerCount = game.system.controllerPortCount
            additionalInputs = (1..<playerCount).map { _ in
                let player = GameInput()
                player.system = game.system
                player.sticksSwing = input.sticksSwing
                player.stickDrivesPointer = input.stickDrivesPointer
                player.wiiController = input.wiiController
                player.pointerCalibration = input.pointerCalibration
                return player
            }
            activeSecondaryPorts = (1..<playerCount).filter { seats[$0] != nil }
            if kind != .flycast {
                for index in 0..<playerCount { connectPort(index, core: core) }
            }
            // A computer's keyboard on a port of its own (Fuse, 81), plugged in after the load, which 81 resets.
            for keyboard in Computers.keyboardPorts(kind) { core.setControllerPortDevice?(keyboard.port, keyboard.device) }
            if directMetal, let layer {
                hardwareLayer = layer
                frameSize = layer.drawableSize
                usesHardwareRender = true
                usesDirectPS2Metal = true
                NSLog("texel-native displaying direct Metal layer")
            } else if texel_hw_requested() {
                // The core asked for a GPU context while loading. Build it now, on the layer the screen view will host.
                // Game settings › Enhancements › Sharper upscaling: MetalFX spatial upscaling of the core's picture.
                // Unset, it follows the performance profile (on in Performance).
                texel_hw_set_upscaler(gamePreferences.usesMetalFX(for: game.system) ? 1 : 0)
                #if DEBUG
                // Test hook: `-metalFX 1` upscales hardware-rendered frames with MetalFX spatial (0 turns it off).
                if UserDefaults.standard.object(forKey: "metalFX") != nil {
                    texel_hw_set_upscaler(Int32(UserDefaults.standard.integer(forKey: "metalFX")))
                }
                #endif
                let size = layer?.drawableSize ?? .zero
                guard let layer, texel_hw_context_create(Unmanaged.passUnretained(layer).toOpaque(), UInt32(size.width), UInt32(size.height)) else {
                    let reason = String(cString: texel_hw_last_error())
                    core.unloadGame()
                    texel_hw_context_destroy()
                    core.deinitialize()
                    activeSession = nil
                    throw LibretroError.hardwareContext(reason)
                }
                // Azahar opens the game when the renderer comes up (context_reset), after retro_load_game returned
                // true; a failure there would otherwise leave a black screen.
                if let reason = core.azaharLoadError.flatMap(ThreeDSLoadProblem.fromCore) {
                    texel_hw_notify_context_destroy()
                    core.unloadGame()
                    texel_hw_context_destroy()
                    core.deinitialize()
                    activeSession = nil
                    throw LibretroError.guest(reason)
                }
                usesHardwareRender = true
                hardwareLayer = layer
            }

            var av = RetroSystemAVInfo()
            withUnsafeMutablePointer(to: &av) { core.getSystemAVInfo(UnsafeMutableRawPointer($0)) }
            fps = av.fps > 1 ? av.fps : 60
            if usesReportedAspect, reportedAspect <= 0 { reportedAspect = Double(av.aspectRatio) }
            frameSize = displaySize(width: Int(av.baseWidth), height: Int(av.baseHeight))
            runAheadAllowed = !stillPicture && game.system.supportsRunAhead && kind.supportsRunAhead
                && !usesHardwareRender && openGLHooks == nil && match == nil && pcRoom == nil
            runAheadChoice = gamePreferences.runAhead(for: game.system).rawValue
            runAheadFrames = runAheadAllowed ? runAheadChoice : 0
            runAheadSlowFrames = 0
            runAheadFailures = 0
            runAheadState = Data()
            self.core = core
            // Achievements count frames the engine may play twice, so they stay off in a match.
            achievementsActive = match == nil && pcRoom == nil && RetroAchievements.shared.gameLoaded(game, path: fileURL, core: core)
            discCount = Int(LibretroHost.discs?.get_num_images?() ?? 0)
            discNumber = numberOnDisc(at: LibretroHost.discs?.get_image_index?() ?? 0)
            cheatCodesOn = 0
            var cheatsAtStart: [GameCheat] = []
            if game.system.cheatDirectory != nil, !onlineLocked {
                let saved = GameCheat.saved(for: game.id)
                cheatCodesOn = Self.installCheats(saved, system: game.system, core: core)
                cheatsAtStart = saved.filter(\.enabled)
            }
            // The guest starts from the host's saves (in the host's first state, or sent with the start).
            if let start = pcRoom?.matchStart {
                // A large console's match: everyone's save memory is the host's, as it sent it.
                if let battery = start.battery { netplayLoadBattery(battery) }
            } else if !netplayGuest { restoreBatterySave() }
            if let match {
                let engine = NetplayEngine(match: match, host: self, send: { NetplayLobby.shared.send($0) },
                                           sendBlob: { NetplayLobby.shared.sendEngineBlob($0, $1) })
                netplay = engine
                core.setInputPoll(netplayInputPollCallback)
                core.setInputState(netplayInputStateCallback)
                NetplayLobby.shared.attach(engine)
            }
            if let pcRoom {
                pcNetplay = pcRoom.session
                pcLoads = 0
                pcInputs = [NetInput](repeating: NetInput(), count: PCNetplaySession.maxPlayers)
                core.setInputPoll(netplayInputPollCallback)
                core.setInputState(pcNetplayInputStateCallback)
                // A pad in every port, whoever sits here, as on the PC (which leaves the cores' own default): a port left
                // empty on one side would make the two games read the controllers differently.
                let device = kind.controllerDevice(for: game.system) ?? RetroDevice.joypad
                for port in 0..<max(1, playerCount) { core.setControllerPortDevice?(UInt32(port), device) }
                if let start = pcRoom.matchStart {
                    // Started again for a large console's match: ready before frame 0 (the host's go follows).
                    pcRoom.session.matchRestarted(start.generation)
                } else if pcRoom.isHost {
                    // Every option's value as this game runs it, for whoever joins.
                    var effective: [String: String] = [:]
                    for option in LibretroHost.options.options {
                        if let value = LibretroHost.options.value(for: option.key) { effective[option.key] = value }
                    }
                    pcRoom.session.attachHost(options: effective, fps: fps)
                } else {
                    pcRoom.session.accept()
                }
                PCNetplay.shared.gameStarted(game.id)
            }
            soundLatency = gamePreferences.soundLatency()
            audio.setLatency(milliseconds: soundLatency.milliseconds, sampleRate: av.sampleRate)
            pacesBySound = soundLatency != .automatic
            audio.start(sampleRate: av.sampleRate)
            audioRate = av.sampleRate

            stopFlag = false
            pauseFlag = false
            phase = .running
            // With cheats on, a long stall (and a game that never closes) is remembered for the game's page.
            cheatWatchTitle = game.displayTitle
            CheatFreezeWatch.started(game: game.id, title: cheatWatchTitle, cheats: cheatsAtStart)
            let watchedGame = game.id
            watchdog.start(describe: { [weak self] in
                guard let self else { return (time: "?", context: "") }
                return (time: self.diagnosticTime, context: self.watchdogContext)
            }, stalled: { stall in
                let kind: CheatFreezeWatch.Kind = stall == .mainThread ? .notAnswering : .stalled
                CheatFreezeWatch.stalled(game: watchedGame, kind: kind)
            })
            let thread = Thread { [weak self] in self?.runLoop() }
            thread.name = "texel.emulation"
            thread.qualityOfService = .userInteractive
            self.thread = thread
            thread.start()
        } catch {
            vitaSystemAccess = nil
            phase = .failed(error.localizedDescription)
            // A room with a PC that this game was opening for: the other side hears it didn't start.
            if pcAttachment != nil {
                pcAttachment = nil
                PCNetplay.shared.gameFailed(game.id)
            }
        }
    }

    #if os(iOS) && !targetEnvironment(simulator)
    private static func canLoadPS2MetalShaders() -> Bool {
        guard let frameworks = Bundle.main.privateFrameworksURL,
              let bundle = Bundle(url: frameworks.appendingPathComponent("armsx2_libretro.framework")),
              let shaders = bundle.url(forResource: "Metal23", withExtension: "metallib"),
              let device = MTLCreateSystemDefaultDevice() else { return false }
        return (try? device.makeLibrary(URL: shaders)) != nil
    }
    #endif

    /// The core work (the Vita's touch, the last PSP or 3DS picture, the disc number, the PS2 renderer, the battery save)
    /// runs off the main thread (`offMain`), so opening the menu never waits for a frame to end. A plain pause still
    /// stops the loop at once; it is set again in the queue so a `resume` queued before it can't undo it.
    func pause() {
        guard phase == .running else { return }
        retireTextFrame()
        let vita = input.system == .vita, vulkan = capturesVulkanOnDemand
        let ps2 = usesDirectPS2Metal ? core : nil
        let discIndex = discCount > 1 ? LibretroHost.discs?.get_image_index : nil
        if !vita && !vulkan { pauseFlag = true }
        // Leaving the app pauses too: the background task keeps it running until the battery save is written.
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "Pause") {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        offMain {
            if vita {
                self.withCore {
                    self.pauseFlag = true
                    self.input.setVitaTouchPaused(true)
                }
            } else if vulkan {
                _ = self.vulkanScreenshot(pausing: true)
            } else { self.pauseFlag = true }
            if let discIndex {
                let index = self.withCore { discIndex() }
                DispatchQueue.main.async { self.discNumber = self.numberOnDisc(at: index) }
            }
            if let ps2 { _ = self.withCore { ps2.pausePS2Metal?(true) } }
            self.persistBatterySaveIfChanged()
            DispatchQueue.main.async {
                if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
                task = .invalid
            }
        }
        if phoneMotion { WiiPhoneMotion.shared.configure(enabled: true, paused: true) }
        ControllerRumble.shared.setPaused(true)
        if let handheldMotion { HandheldMotion.shared.configure(enabled: handheldMotion, paused: true) }
        phase = .paused
        audio.flush()
        flushCoreNVRAM()
    }

    /// MAME writes a game's NVRAM (CPS3 flash, settings, high scores) only when the game closes, and an app the system
    /// ends in the background never closes it. Pausing, which leaving the app also does, writes the files that changed
    /// (Tools/patches/mame-nvram-flush.patch). Off the main thread: a CPS3 game has tens of megabytes of flash to compare.
    /// The background task keeps the app running until the files are written.
    private func flushCoreNVRAM() {
        guard let core, let flush = core.flushNVRAM else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "Arcade NVRAM") {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            if let self {
                self.lockCore(caller: "flushCoreNVRAM")
                if !self.stopFlag, self.core === core { _ = flush() }
                self.coreLock.unlock()
            }
            DispatchQueue.main.async {
                if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
                task = .invalid
            }
        }
    }

    func resume() {
        if phoneMotion { WiiPhoneMotion.shared.configure(enabled: true) }
        if let handheldMotion { HandheldMotion.shared.configure(enabled: handheldMotion) }
        guard phase == .paused else { return }
        let vita = input.system == .vita
        let ps2 = usesDirectPS2Metal ? core : nil
        // Queued after the pause and anything asked for while paused (a save state, a load, a rewind), so those still
        // see the paused game, and the main thread doesn't wait for them.
        offMain {
            if vita { self.input.setVitaTouchPaused(false) }
            if let ps2 { _ = self.withCore { ps2.pausePS2Metal?(false) } }
            self.pauseFlag = false
        }
        ControllerRumble.shared.setPaused(false)
        phase = .running
    }

    /// Stops the game, writes the battery save and unloads the core.
    /// A game that couldn't be made ready to start (a Neo Geo set that didn't convert), shown like a core that failed.
    func failBeforeStart(_ message: String) {
        guard phase == .idle else { return }
        phase = .failed(message)
    }

    func stop() {
        stopCount += 1
        retireTextFrame()
        if phoneMotion { WiiPhoneMotion.shared.configure(enabled: false) }
        if handheldMotion != nil {
            handheldMotion = nil
            HandheldMotion.shared.use(controller: nil)
            HandheldMotion.shared.configure(enabled: false, running: false)
        }
        guard let core else { return }
        // Kestrel Lab diagnostics: a "closing" with no "closed" after it means closing waited for a core that never
        // finished its frame; neither means the app ended without the game being closed.
        KestrelLog.write("\(diagnosticTime): closing the game")
        // Requests still queued off the main thread (a save state made just before closing, the battery save from the
        // pause) finish first, with the core still loaded. Stop has always waited for the core.
        coreRequests.sync {}
        ControllerRumble.shared.end()
        stopFlag = true
        if openGLHooks != nil {
            // The core's teardown makes OpenGL calls, so the emulation thread, which owns the context, does it.
            threadFinished.wait()
            openGLHooks = nil
        } else {
            lockCore(caller: "stop")
            persistBatterySave()
            // PPSSPP deletes its graphics context in retro_unload_game. Let it release its
            // Vulkan resources while the frontend device and the core callback are still valid.
            // Azahar's unload shuts its System down but leaves the game marked loaded, so a context_destroy after it
            // releases the renderer of a System already gone and crashes: it goes first, as in RetroArch.
            if usesHardwareRender && (input.system == .psp || input.system == .n3ds) { texel_hw_notify_context_destroy() }
            if achievementsActive { RetroAchievements.shared.gameStopped(); achievementsActive = false }
            core.unloadGame()
            core.setPS2MetalLayer?(nil)
            usesDirectPS2Metal = false
            if secondHardwareLayer != nil || tvSplit {
                texel_hw_set_second_layer(nil)
                texel_hw_set_crops(nil, nil)
                secondHardwareLayer = nil
                tvSplit = false
            }
            if usesHardwareRender {
                texel_hw_context_destroy()
                usesHardwareRender = false
                hardwareLayer = nil
            }
            secondLayers.removeAll()
            core.deinitialize()
            runAheadFrames = 0
            runAheadState = Data()
            coreLock.unlock()
        }
        audio.stop()
        input.releaseAll()
        computer?.releaseAll()
        self.core = nil
        vitaSystemAccess = nil
        if netplayMatch != nil {
            // After the core closed, so the GameCube memory card's files are written.
            netplayMatch = nil
            NetplayLobby.shared.gameStopped(gameID)
        }
        if pcAttachment != nil {
            // The session's own end (dispose) lets the emulation thread go on alone if it still runs a frame.
            pcAttachment = nil
            PCNetplay.shared.gameStopped(gameID)
        }
        if activeSession === self { activeSession = nil }
        watchdog.stop()
        CheatFreezeWatch.ended(game: gameID)
        KestrelLog.write("game closed")
        phase = .idle
    }

    // MARK: Emulation thread

    private func runLoop() {
        var next = CACurrentMediaTime()
        var windowStart = next
        var windowFrames = 0
        var lastAchievementIdle = next
        var windowVblanks = core?.vblankCount?() ?? 0
        var bootFailure: String?
        if let hooks = openGLHooks {
            openGLContext = OpenGLRenderContext()
            if openGLContext == nil { bootFailure = LibretroError.hardwareContext("OpenGL ES 3 isn't available.").localizedDescription }
            else { hooks.contextReset?() }
        }
        defer {
            if let hooks = openGLHooks, let core {
                threadExited = true
                runThreadJobs()
                if achievementsActive { RetroAchievements.shared.gameStopped(); achievementsActive = false }
                core.unloadGame()
                core.deinitialize()
                hooks.contextDestroy?()
                openGLContext?.tearDown()
                openGLContext = nil
                if let bootFailure {
                    // Nothing is running: report it the way a failed load is reported.
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.audio.stop()
                        self.openGLHooks = nil
                        self.core = nil
                        if activeSession === self { activeSession = nil }
                        self.phase = .failed(bootFailure)
                    }
                }
                threadFinished.signal()
            } else if input.system == .vita, let bootFailure, let failedCore = core {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.core === failedCore, !self.stopFlag else { return }
                    self.stop()
                    self.phase = .failed(bootFailure)
                }
            } else if runsCoreWorkOnThread {
                // Anything still queued runs now; later requests run on the caller's thread.
                jobLock.lock()
                threadExited = true
                jobLock.unlock()
                runThreadJobs()
            }
        }
        while !stopFlag, bootFailure == nil {
            // Objects the frameworks autorelease on this thread (frames, input, Metal) are let go every frame; the thread's
            // own pool would otherwise keep them until the game closes.
            let carryOn = autoreleasepool { () -> Bool in
                watchdog.mark(.queuedWork, newLoop: true)
                runThreadJobs()
                if pauseFlag {
                    watchdog.mark(.paused)
                    Thread.sleep(forTimeInterval: 0.01)
                    next = CACurrentMediaTime()
                    // Keeps RetroAchievements' connection alive while the game is paused.
                    if achievementsActive, next - lastAchievementIdle >= 1 { lastAchievementIdle = next; kra_idle() }
                    return true
                }
                let steps = speedFlag
                let audioBefore = audio.totalFrames
                watchdog.mark(.waitingForCore)
                // Another thread (the main thread's pause, save state, rewind, cheats) is waiting for the core: step
                // aside until it has it. NSLock isn't fair, and with no sleep between frames (fast-forward, or a game
                // running behind) this thread took the lock back at once and the other could wait without end. One
                // read of the count a frame when no one waits.
                if coreWaiters.withLock({ $0 }) > 0 { giveWayToCoreWaiters() }
                coreLock.lock()
                watchdog.mark(.core)
                if !stopFlag, let core {
                    if let engine = netplay {
                        // A match: the engine decides what runs (nothing, one frame, or a rollback and one frame).
                        pollPlayers()
                        if case .ended = engine.step(localInput: NetInput(input)) { leaveNetplay(core) }
                    } else if let room = pcNetplay {
                        // A room with a PC: the session decides whether the next frame can run yet.
                        pollPlayers()
                        pcNetplayTick(core, room)
                    } else if runAheadFrames > 0 && steps == 1 {
                        // Not while fast-forwarding; pausing and rewinding stop the loop before this.
                        runAheadFrame(core)
                    } else {
                        for step in 0..<steps {
                            presentFrame = step == steps - 1
                            core.run()
                            if achievementsActive {
                                watchdog.mark(.achievements)
                                kra_do_frame()
                                watchdog.mark(.core)
                            }
                        }
                    }
                    if let message = core.bootError?() {
                        bootFailure = String(cString: message)
                        NSLog("texel-emu boot failed: %@", bootFailure ?? "")
                    }
                }
                rewindFrame += steps
                if !stopFlag, historyEnabled, !history.isUnavailable, rewindFrame - lastHistoryFrame >= historyInterval {
                    lastHistoryFrame = rewindFrame
                    watchdog.mark(.rewind)
                    recordHistory()
                }
                coreLock.unlock()
                watchdog.mark(.betweenFrames)
                if bootFailure != nil { return false }
                frameCount += steps
                windowFrames += steps

                let now = CACurrentMediaTime()
                if now - windowStart >= 1 {
                    var measured = Double(windowFrames) / (now - windowStart)
                    if let vblanks = core?.vblankCount?() {
                        // This core emulates on its own thread: its speed is the vertical blanks it got through.
                        measured = Double(vblanks &- windowVblanks) / (now - windowStart)
                        #if DEBUG
                        NSLog("texel-ps2 emulatedFPS=%.1f speed=%.0f%% drawnFrames=%d", measured, measured / fps * 100, openGLFrames)
                        #endif
                        windowVblanks = vblanks
                        openGLFrames = 0
                    }
                    windowStart = now
                    windowFrames = 0
                    if usesHardwareRender && !usesDirectPS2Metal && !capturesVulkanOnDemand { refreshHardwareSnapshot() }
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-snapshot") {
                        if capturesVulkanOnDemand { refreshHardwareSnapshot() }
                        writeDebugSnapshot()
                    }
                    #endif
                    #if DEBUG
                    NSLog("texel-emu frames=%d fps=%.1f audioFrames=%d speed=%d", frameCount, measured, audio.totalFrames, steps)
                    #endif
                    DispatchQueue.main.async { [weak self] in
                        self?.measuredFPS = measured
                        self?.watchEffectSpeed(measured)
                    }
                    if frameCount % 600 < steps * 60 { persistBatterySaveIfChanged() }
                    checkPicture(audioFrames: audio.totalFrames)
                }

                // Flycast runs the Dreamcast on its own thread and a run returns with the next picture the game drew: in a
                // game drawn at 30 frames a second (Crazy Taxi) one run is two of the console's frames, so pacing by runs
                // played it at double speed. Its sound says how much console time passed, as RetroArch's audio sync uses it.
                let produced = followsCoreTiming && steps == 1 && netplay == nil ? audio.totalFrames - audioBefore : 0
                if produced > 0, audioRate > 0 {
                    next += min(Double(produced) / audioRate, 0.2)
                } else {
                    next += 1 / fps
                }
                // Sound latency other than Automatic: a nudge of at most half a percent toward the queue's target.
                if pacesBySound && steps == 1 && netplay == nil { next += audio.pacingAdjustment(frameTime: 1 / fps) }
                let wait = next - CACurrentMediaTime()
                if wait > 0 {
                    watchdog.mark(.sleeping)
                    Thread.sleep(forTimeInterval: wait)
                } else if wait < -0.25 {
                    next = CACurrentMediaTime()
                }
                return true
            }
            if !carryOn { break }
        }
        watchdog.mark(.stopped)
    }

    /// One shown frame with run-ahead, as RetroArch's single-instance mode: the real frame moves the game on with its
    /// sound but isn't shown; its state is saved; the game runs `runAheadFrames` more frames on the same buttons with no
    /// sound, showing only the last; then the saved state comes back. Emulation thread, holding `coreLock`.
    private func runAheadFrame(_ core: LibretroCore) {
        let start = CACurrentMediaTime()
        let size = core.serializeSize()
        guard size > 0 else {
            // No state to save (yet): an ordinary frame.
            presentFrame = true
            core.run()
            if achievementsActive { kra_do_frame() }
            runAheadFailed()
            return
        }
        if runAheadState.count < size { runAheadState = Data(count: size) }
        runAheadActive = true
        defer {
            runAheadActive = false
            mutesAudio = false
            holdsInput = false
            presentFrame = true
        }
        presentFrame = false
        core.run()
        if achievementsActive { kra_do_frame() }
        let saved = runAheadState.withUnsafeMutableBytes { core.serialize($0.baseAddress, size) }
        guard saved else {
            runAheadFailed()
            return
        }
        runAheadFailures = 0
        mutesAudio = true
        holdsInput = true
        let ahead = runAheadFrames
        for frame in 1...ahead {
            presentFrame = frame == ahead
            core.run()
        }
        mutesAudio = false
        holdsInput = false
        presentFrame = true
        let restored = runAheadState.withUnsafeBytes { core.unserialize($0.baseAddress, size) }
        guard restored else {
            // The game carries on from the frame shown; run-ahead stops so it can't happen again.
            stopRunAhead(String(localized: "Run-ahead is off: this game couldn't go back a frame"))
            return
        }
        // The first two seconds load the game and warm up; they don't count.
        guard frameCount >= 120 else { return }
        if CACurrentMediaTime() - start > 1 / max(fps, 1) {
            runAheadSlowFrames += 1
        } else if runAheadSlowFrames > 0 {
            runAheadSlowFrames -= 1
        }
        // Too slow for several frames: one frame fewer, then off for this game.
        guard runAheadSlowFrames >= 6 else { return }
        runAheadSlowFrames = 0
        if runAheadFrames > 1 {
            runAheadFrames -= 1
            NSLog("kestrel run-ahead: down to %d frame, too slow", runAheadFrames)
            postRunAheadNotice(String(localized: "Run-ahead set to 1 frame: 2 frames slowed the game down"))
        } else {
            stopRunAhead(String(localized: "Run-ahead is off for this game: it slowed the game down"))
        }
    }

    /// The core had no state or couldn't save it: an occasional miss is skipped, a run of them turns run-ahead off.
    private func runAheadFailed() {
        runAheadFailures += 1
        if runAheadFailures >= 30 {
            stopRunAhead(String(localized: "Run-ahead is off: this game can't use it"))
        }
    }

    private func stopRunAhead(_ message: String) {
        NSLog("kestrel run-ahead: off for this game (%@)", message)
        KestrelLog.once("runahead.off", "\(diagnosticTime): run-ahead turned off: \(message)")
        runAheadFrames = 0
        runAheadSlowFrames = 0
        runAheadFailures = 0
        runAheadState = Data()
        postRunAheadNotice(message)
    }

    private func postRunAheadNotice(_ message: String) {
        DispatchQueue.main.async { [weak self] in self?.runAheadNotice = message }
    }

    /// Reads back the frame an OpenGL ES core drew and shows it the way a software core's frame is shown.
    fileprivate func receiveOpenGLFrame(width: Int, height: Int) {
        openGLFrames += 1
        guard presentFrame, width > 0, height > 0, let openGLContext else { return }
        openGLContext.readFrame(width: width, height: height) { base, width, height in
            if pixels.count != width * height { pixels = [UInt32](repeating: 0, count: width * height) }
            if quarterTurns == 1 || quarterTurns == 3 {
                let counterClockwise = quarterTurns == 1
                let source = base.assumingMemoryBound(to: UInt32.self)
                pixels.withUnsafeMutableBufferPointer {
                    Self.turn(source, width: width, height: height, counterClockwise: counterClockwise, into: $0.baseAddress!)
                }
                present(width: height, height: width, rgba: true)
                return
            }
            let pitch = width * 4
            // RGBA rows, bottom row first: flip to top row first.
            pixels.withUnsafeMutableBytes { target in
                for y in 0..<height {
                    memcpy(target.baseAddress! + y * pitch, base + (height - 1 - y) * pitch, pitch)
                }
            }
            present(width: width, height: height, rgba: true)
        }
    }

    /// Turns a picture whose rows come bottom first a quarter turn, into rows that come top first: `height` pixels wide
    /// and `width` tall. In small squares, so that neither picture is walked across its rows from end to end.
    private static func turn(_ source: UnsafePointer<UInt32>, width: Int, height: Int, counterClockwise: Bool,
                             into target: UnsafeMutablePointer<UInt32>) {
        let side = 32
        for top in stride(from: 0, to: width, by: side) {
            for left in stride(from: 0, to: height, by: side) {
                for y in top..<min(top + side, width) {
                    let row = target + y * height
                    for x in left..<min(left + side, height) {
                        row[x] = counterClockwise ? source[(height - 1 - x) * width + width - 1 - y] : source[x * width + y]
                    }
                }
            }
        }
    }

    /// Converts the core's frame to BGRA and hands it to the display layer.
    fileprivate func receiveFrame(_ data: UnsafeRawPointer, width: Int, height: Int, pitch: Int) {
        guard presentFrame, width > 0, height > 0 else { return }
        if pixelFormat != .xrgb8888 && pixels.count != width * height { pixels = [UInt32](repeating: 0, count: width * height) }
        switch pixelFormat {
        case .rgb565:
            for y in 0..<height {
                let row = data.advanced(by: y * pitch).assumingMemoryBound(to: UInt16.self)
                for x in 0..<width {
                    let p = UInt32(row[x])
                    let r = (p >> 11) & 0x1F, g = (p >> 5) & 0x3F, b = p & 0x1F
                    pixels[y * width + x] = 0xFF00_0000 | ((r << 3 | r >> 2) << 16) | ((g << 2 | g >> 4) << 8) | (b << 3 | b >> 2)
                }
            }
        case .xrgb1555:
            for y in 0..<height {
                let row = data.advanced(by: y * pitch).assumingMemoryBound(to: UInt16.self)
                for x in 0..<width {
                    let p = UInt32(row[x])
                    let r = (p >> 10) & 0x1F, g = (p >> 5) & 0x1F, b = p & 0x1F
                    pixels[y * width + x] = 0xFF00_0000 | ((r << 3 | r >> 2) << 16) | ((g << 3 | g >> 2) << 8) | (b << 3 | b >> 2)
                }
            }
        case .xrgb8888:
            // Core Graphics skips the X channel. Own the pixels before returning them to libretro.
            let (rowBytes, overflow) = width.multipliedReportingOverflow(by: 4)
            guard !overflow, pitch >= rowBytes, height <= Int.max / pitch else { return }
            let byteCount = rowBytes * height
            let frame: Data
            if pitch == rowBytes {
                frame = Data(bytes: data, count: byteCount)
            } else {
                var packed = Data(count: byteCount)
                packed.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
                    guard let destination = buffer.baseAddress else { return }
                    for y in 0..<height {
                        destination.advanced(by: y * rowBytes).copyMemory(from: data.advanced(by: y * pitch), byteCount: rowBytes)
                    }
                }
                frame = packed
            }
            present(width: width, height: height, frame: frame)
            return
        }
        present(width: width, height: height)
    }

    private static func hardwareSnapshot(after previous: UInt64) -> (image: CGImage, serial: UInt64)? {
        var width: UInt32 = 0, height: UInt32 = 0
        let serial = texel_hw_copy_capture(nil, 0, &width, &height)
        guard serial != 0, serial != previous, width > 0, height > 0 else { return nil }
        var data = Data(count: Int(width) * Int(height) * 4)
        let copied = data.withUnsafeMutableBytes {
            texel_hw_copy_capture($0.bindMemory(to: UInt8.self).baseAddress, $0.count, &width, &height)
        }
        guard copied != 0, let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(width: Int(width), height: Int(height), bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: Int(width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return (image, copied)
    }

    /// Existing hardware rewind/thumbnail consumers retain their last presentation.
    private func refreshHardwareSnapshot() {
        if let captured = Self.hardwareSnapshot(after: snapshotSerial) {
            lastImage = captured.image
            snapshotSerial = captured.serial
        }
        texel_hw_request_capture()
    }

    private var capturesVulkanOnDemand: Bool {
        usesHardwareRender && (input.system == .psp || input.system == .n3ds)
    }

    /// Save and pause callers need the final naturally presented frame. A hidden surface may no longer
    /// present, so the previous snapshot remains available when no new drawable arrives in time.
    private func vulkanScreenshot(pausing: Bool) -> CGImage? {
        let done = DispatchSemaphore(value: 0)
        let requested = withCore {
            guard !self.pauseFlag else { return false }
            self.pendingScreenshot = (done, pausing)
            texel_hw_request_capture()
            return true
        }
        if requested { _ = done.wait(timeout: .now() + .milliseconds(100)) }
        return withCore {
            if self.pendingScreenshot?.done === done { self.pendingScreenshot = nil }
            if pausing { self.pauseFlag = true }
            if let captured = Self.hardwareSnapshot(after: self.snapshotSerial) {
                self.lastImage = captured.image
                self.snapshotSerial = captured.serial
            }
            return self.lastImage
        }
    }

    /// The native rectangles are owned by the core that supplied this same video callback.
    private func completeTextFrame(_ request: ThreeDSTextFrameRequest, image: CGImage?) {
        guard let image, request.isOpen else { request.finish(); return }
        guard let getRects = core?.threeDSGetScreenRects else {
            request.finish((image, request.fallback))
            return
        }
        var values = [Float](repeating: 0, count: 8)
        let count = values.withUnsafeMutableBufferPointer { getRects($0.baseAddress, UInt32($0.count)) }
        guard (1...2).contains(count) else { request.finish((image, request.fallback)); return }
        let panels = (0..<Int(count)).map { index in
            let i = 4 * index
            return CGRect(x: CGFloat(values[i]), y: CGFloat(values[i + 1]),
                          width: CGFloat(values[i + 2]), height: CGFloat(values[i + 3]))
        }
        request.finish((image, .panels(panels)))
    }

    private func retireTextFrame() {
        guard input.system == .n3ds else { return }
        let previous = jobLock.withLock {
            let previous = registeredTextFrame
            registeredTextFrame = nil
            return previous
        }
        previous?.finish()
    }

    /// Register a single capture at the next emulation boundary without acquiring the core lock
    /// on the UI thread. Cancellation and retirement also resolve requests when a surface is hidden.
    @MainActor private func threeDSTextFrame() async throws -> CapturedGameText? {
        try Task.checkCancellation()
        guard activeSession === self, phase == .running else { return nil }
        let request = ThreeDSTextFrameRequest(fallback: translationScreens)
        let currentGame = gameID
        let previous = jobLock.withLock {
            let previous = registeredTextFrame
            registeredTextFrame = request
            threadJobs.append { [weak self] in
                guard let self, self.gameID == currentGame, request.isOpen else { request.finish(); return }
                self.nextTextFrame = request
            }
            return previous
        }
        previous?.finish()
        let timeout = Task {
            try await Task.sleep(for: .milliseconds(350))
            request.finish()
        }
        defer {
            timeout.cancel()
            jobLock.withLock { if registeredTextFrame === request { registeredTextFrame = nil } }
        }
        let frame = await withTaskCancellationHandler {
            await request.result.stream.first { _ in true }
        } onCancel: {
            request.finish()
        }
        try Task.checkCancellation()
        guard activeSession === self, gameID == currentGame, phase == .running,
              jobLock.withLock({ registeredTextFrame === request }) else { return nil }
        return frame
    }

    @MainActor func translationCapture() async throws -> (image: CGImage, screens: GameTextScreens)? {
        if input.system == .n3ds { return try await threeDSTextFrame() }
        guard let image = try await translationFrame() else { return nil }
        return (image, translationScreens)
    }

    /// GPU readback is requested only by a consumer that needs a new presentation.
    @MainActor func translationFrame() async throws -> CGImage? {
        if input.system == .n3ds { return try await threeDSTextFrame()?.image }
        if input.system == .n64 {
            // GLideN64's displayed frame has already been read and flipped by receiveOpenGLFrame.
            guard activeSession === self, phase == .running else { return nil }
            return presentedSoftwareFrame
        }
        guard input.system == .psp else { return presentedSoftwareFrame }
        guard activeSession === self, phase == .running, usesHardwareRender else { return nil }
        var width: UInt32 = 0, height: UInt32 = 0
        let id = gameID
        let previous = texel_hw_copy_capture(nil, 0, &width, &height)
        texel_hw_request_capture()
        let deadline = ContinuousClock.now + .milliseconds(350)
        repeat {
            try await Task.sleep(for: .milliseconds(16))
            guard activeSession === self, gameID == id, phase == .running else { return nil }
            if let captured = Self.hardwareSnapshot(after: previous) { return captured.image }
        } while ContinuousClock.now < deadline
        return nil
    }

    #if DEBUG
    /// Test hook: `-snapshot` keeps Documents/snapshot.png up to date with the game picture.
    private func writeDebugSnapshot() {
        let image = usesDirectPS2Metal ? currentImage : lastImage
        guard let image, let data = UIImage(cgImage: image).pngData() else { return }
        let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("snapshot.png")
        try? data.write(to: file, options: .atomic)
    }
    #endif

    /// Wraps `pixels` (BGRA, top row first) in an image and puts it on the display layer.
    private func present(width: Int, height: Int, rgba: Bool = false, frame: Data? = nil) {
        let bytes = frame ?? pixels.withUnsafeBufferPointer { Data(buffer: $0) }
        guard let provider = CGDataProvider(data: bytes as CFData),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo(rawValue: rgba ? CGImageAlphaInfo.noneSkipLast.rawValue : CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else {
            KestrelLog.once("present.image", "frame \(frameCount): couldn't make a picture from a \(width)x\(height) frame (\(bytes.count) bytes)")
            return
        }
        if let request = nextTextFrame {
            nextTextFrame = nil
            completeTextFrame(request, image: image)
        }
        lastImage = image
        pictureWatch.presented += 1
        pictureWatch.signature = Self.pictureSignature(bytes)
        let size = displaySize(width: width, height: height)
        if GamePictureInPicture.shared.wantsFrame() {
            GamePictureInPicture.shared.offer(bytes, width: width, height: height, rgba: rgba, displayWidth: size.width)
        }
        let queued = pendingPresents.withLock { (count: inout Int) -> Bool in
            guard count < Self.presentBacklog else { return false }
            count += 1
            return true
        }
        guard queued else {
            KestrelLog.once("present.backlog", "\(diagnosticTime): the main thread is \(Self.presentBacklog) frames behind; newer frames are skipped until it catches up · \(diagnosticContext)")
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingPresents.withLock { $0 -= 1 }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if self.input.system == .vita && !self.displayedVitaFrame { self.displayedVitaFrame = true }
            if self.input.system == .nds, self.dsScreensSideBySide != (width > height) {
                self.dsScreensSideBySide = width > height
            }
            self.presentedSoftwareFrame = image
            // Playing in Picture in Picture from the background: the app's own layers aren't seen (and a screen effect
            // would be GPU work iOS refuses there).
            if !GamePictureInPicture.appHidden {
                GameSurfaceView.show(image, on: self.displayLayer)
                GameSurfaceView.show(image, on: self.secondaryDisplayLayer)
                GameSurfaceView.show(image, on: self.tvDisplayLayer)
                // Diagnostics: counted only when the phone's own game view is in a window to be seen.
                if (self.displayLayer?.delegate as? UIView)?.window != nil { self.shownFrames.withLock { $0 &+= 1 } }
            }
            CATransaction.commit()
            if self.frameSize != size { self.frameSize = size }
        }
    }

    /// A hardware-rendered core finished a frame: put its image on the Metal layer.
    /// The size to lay the picture out at: the frame's own, or its height at the core's reported aspect.
    private func displaySize(width: Int, height: Int) -> CGSize {
        if let ratio = gamePreferences.aspect.ratio { return CGSize(width: (CGFloat(height) * ratio).rounded(), height: CGFloat(height)) }
        guard usesReportedAspect, reportedAspect > 0 else { return CGSize(width: width, height: height) }
        return CGSize(width: (Double(height) * reportedAspect).rounded(), height: Double(height))
    }

    fileprivate func receiveHardwareFrame(isNew: Bool, width: Int, height: Int) {
        guard presentFrame, isNew, width > 0, height > 0 else { return }
        let textRequest = nextTextFrame
        var previous: UInt64 = 0
        if let textRequest {
            nextTextFrame = nil
            if textRequest.isOpen {
                var width: UInt32 = 0, height: UInt32 = 0
                previous = texel_hw_copy_capture(nil, 0, &width, &height)
                texel_hw_request_capture()
            }
        }
        if tvSplit { updateTVCrops() } else if !tvCrops.isEmpty {
            tvCrops = []
            texel_hw_set_crops(nil, nil)
        }
        // Picture in Picture for a GPU-drawn game (Kestrel Labs): a copy of the shown picture, read back while presenting.
        let pictureInPicture = GamePictureInPicture.shared.wantsFrame(hardware: true)
        if pictureInPicture { texel_hw_request_capture() }
        texel_hw_present()
        if pictureInPicture {
            GamePictureInPicture.shared.offerHardwareCapture { self.displaySize(width: $0, height: $1).width }
        }
        if let textRequest, textRequest.isOpen {
            completeTextFrame(textRequest, image: Self.hardwareSnapshot(after: previous)?.image)
        }
        if let request = pendingScreenshot {
            pendingScreenshot = nil
            if request.pause { pauseFlag = true }
            request.done.signal()
        }
        let size = displaySize(width: width, height: height)
        guard size != hardwareFrameSize else { return }
        hardwareFrameSize = size
        DispatchQueue.main.async { [weak self] in self?.frameSize = size }
    }

    /// Runs the jobs `withCore` queued. Emulation thread only.
    private func runThreadJobs() {
        jobLock.lock()
        let jobs = threadJobs
        threadJobs = []
        jobLock.unlock()
        jobs.forEach { $0() }
    }

    @ObservationIgnored private var threadExited = false

    /// Calls into the core while it is not running a frame. An OpenGL ES core is only ever touched from the
    /// emulation thread, which owns its context, so the work is passed over and waited for.
    /// `caller` names the caller in the diagnostics (`noteCoreWait`).
    private func withCore<T>(caller: String = #function, _ work: @escaping () -> T) -> T {
        guard openGLHooks != nil || runsCoreWorkOnThread else {
            lockCore(caller: caller)
            defer { coreLock.unlock() }
            return work()
        }
        let start = CACurrentMediaTime()
        var result: T?
        let done = DispatchSemaphore(value: 0)
        jobLock.lock()
        let exited = threadExited
        if !exited { threadJobs.append { result = work(); done.signal() } }
        jobLock.unlock()
        if exited { return work() }
        done.wait()
        noteCoreWait(since: start, caller: caller)
        return result!
    }

    /// `withCore` for a quick read from the main thread that must not freeze it: gives up after `timeout` seconds and
    /// returns nil. On a timeout the work doesn't run (a lock-based core), or runs later and its result is dropped.
    private func withCore<T>(within timeout: TimeInterval, caller: String = #function, _ work: @escaping () -> T) -> T? {
        guard openGLHooks != nil || runsCoreWorkOnThread else {
            guard lockCore(caller: caller, before: Date(timeIntervalSinceNow: timeout)) else { return nil }
            defer { coreLock.unlock() }
            return work()
        }
        let start = CACurrentMediaTime()
        var result: T?
        let done = DispatchSemaphore(value: 0)
        jobLock.lock()
        let exited = threadExited
        if !exited { threadJobs.append { result = work(); done.signal() } }
        jobLock.unlock()
        if exited { return work() }
        guard done.wait(timeout: .now() + timeout) == .success else {
            KestrelLog.once("core.timeout.\(caller)", "\(diagnosticTime): gave up waiting for the core after \(Int(timeout * 1000)) ms (caller: \(caller))")
            return nil
        }
        noteCoreWait(since: start, caller: caller)
        return result
    }

    // MARK: Main-thread requests, run off the main thread

    /// Requests from the main thread that reach into the core (pause and resume, settings, cheats, save states,
    /// screenshots) run here, one at a time and in the order they were made. `withCore` then waits on this queue's
    /// thread, not the main thread, so a core that is busy or stuck in a frame no longer freezes the screen and touches.
    /// `stop` waits for everything queued before it closes the game, so a save made just before closing is written.
    @ObservationIgnored private let coreRequests = DispatchQueue(label: "texel.emulation.requests", qos: .userInitiated)

    /// Runs `work` on `coreRequests`, without waiting for it.
    private func offMain(_ work: @escaping () -> Void) {
        coreRequests.async(execute: work)
    }

    /// Runs `work` on `coreRequests`, then `done` on the main thread with its result.
    private func offMain<T>(_ work: @escaping () -> T, then done: @escaping (T) -> Void) {
        coreRequests.async {
            let result = work()
            DispatchQueue.main.async { done(result) }
        }
    }

    /// Threads waiting in `lockCore` for `coreLock` that don't have it yet. The run loop reads it once a frame and steps
    /// aside while it isn't zero (`giveWayToCoreWaiters`).
    @ObservationIgnored private let coreWaiters = OSAllocatedUnfairLock(initialState: 0)

    /// Takes `coreLock` from outside the run loop's frame (the main thread, the NVRAM flush, the battery save), counted
    /// in `coreWaiters` so the run loop lets it in before its next frame. The caller unlocks `coreLock` as before.
    private func lockCore(caller: String) {
        let start = CACurrentMediaTime()
        coreWaiters.withLock { $0 += 1 }
        coreLock.lock()
        coreWaiters.withLock { $0 -= 1 }
        noteCoreWait(since: start, caller: caller)
    }

    /// `lockCore` that gives up at `deadline`. True when the caller holds `coreLock` (and unlocks it as before).
    private func lockCore(caller: String, before deadline: Date) -> Bool {
        let start = CACurrentMediaTime()
        coreWaiters.withLock { $0 += 1 }
        let locked = coreLock.lock(before: deadline)
        coreWaiters.withLock { $0 -= 1 }
        noteCoreWait(since: start, caller: caller)
        if !locked {
            KestrelLog.once("core.timeout.\(caller)", "\(diagnosticTime): gave up waiting for the core after \(Int((CACurrentMediaTime() - start) * 1000)) ms (caller: \(caller))")
        }
        return locked
    }

    /// Emulation thread, not holding `coreLock`: waits until every thread counted in `coreWaiters` has had the lock, so
    /// a waiter gets it within one pass of the loop. Gives up after a second (a waiter its system won't schedule), so the
    /// game never stops for it; the next frame gives way again.
    private func giveWayToCoreWaiters() {
        let giveUp = CACurrentMediaTime() + 1
        while !stopFlag, coreWaiters.withLock({ $0 }) > 0, CACurrentMediaTime() < giveUp {
            Thread.sleep(forTimeInterval: 0.0005)
        }
    }

    /// Kestrel Lab diagnostics: the main thread waited over half a second for the core (the screen and touches were
    /// frozen meanwhile). Once per caller per game session.
    private func noteCoreWait(since start: CFTimeInterval, caller: String) {
        let waited = CACurrentMediaTime() - start
        guard waited > 0.5, Thread.isMainThread else { return }
        let milliseconds = Int(waited * 1000)
        KestrelLog.once("core.wait.\(caller)", "\(diagnosticTime): main thread waited \(milliseconds) ms for the core (caller: \(caller)) · speed \(speedFlag)x · \(watchdog.lastSecondSummary)")
    }

    // MARK: Kestrel Lab diagnostics

    /// Once a second on the emulation thread, outside `coreLock`: notes in kestrel-log.txt (`KestrelLog`) when the game
    /// runs on but its picture doesn't: the core sends no frames, its frames stop changing, or the frames it sends never
    /// reach the screen. Also notes each GiB the app's memory grows past. Each note at most once per game session.
    private func checkPicture(audioFrames: Int) {
        var watch = pictureWatch
        defer { pictureWatch = watch }
        let ran = frameCount - watch.checkedFrames
        let presented = watch.presented - watch.checkedPresented
        let sound = audioFrames - watch.checkedAudio
        let shown = shownFrames.withLock { $0 }
        let reachedScreen = shown &- watch.checkedShown
        watch.checkedFrames = frameCount
        watch.checkedPresented = watch.presented
        watch.checkedAudio = audioFrames
        watch.checkedShown = shown

        let footprint = MemoryInfo.footprint
        if watch.startFootprint == 0 { watch.startFootprint = footprint }
        let gib = Int(footprint >> 30)
        if gib > watch.memoryStep {
            watch.memoryStep = gib
            KestrelLog.once("memory.\(gib)", "\(diagnosticTime): memory passed \(gib) GiB (\(footprint >> 20) MiB; \(watch.startFootprint >> 20) MiB when the game started)")
        }

        // Cores drawn by the GPU present on their own layer, not through `present`.
        guard !usesHardwareRender, !usesDirectPS2Metal, ran > 0 else { return }
        watch.silentSeconds = presented == 0 ? watch.silentSeconds + 1 : 0
        if watch.silentSeconds == 5 {
            KestrelLog.once("picture.none", "\(diagnosticTime): the core ran \(ran) frames in the last second but has sent no picture for 5 s (sound \(sound) frames/s, last frame shown \(presentFrame ? "yes" : "no"), pixels \(pixelFormat)) · \(diagnosticContext)")
        }
        guard presented > 0 else { return }
        watch.unshownSeconds = reachedScreen == 0 ? watch.unshownSeconds + 1 : 0
        if watch.unshownSeconds == 3 {
            KestrelLog.once("picture.unshown", "\(diagnosticTime): \(presented) frames a second are made but none reached the screen for 3 s (app hidden for Picture in Picture \(GamePictureInPicture.appHidden ? "yes" : "no"), game view \(displayLayer == nil ? "gone" : "present")); expected while playing in Picture in Picture · \(diagnosticContext)")
        }
        if watch.signature == watch.lastSignature {
            watch.sameSeconds += 1
            if watch.sameSeconds == 20 {
                KestrelLog.once("picture.same", "\(diagnosticTime): the game's picture hasn't changed for 20 s while the game runs (\(presented) frames/s sent, sound \(sound) frames/s); if the sound plays on, the game itself has stopped (a crash inside the console) · \(diagnosticContext)")
            }
        } else {
            if watch.sameSeconds >= 20 {
                KestrelLog.once("picture.moving", "\(diagnosticTime): the picture is changing again after \(watch.sameSeconds) s")
            }
            watch.sameSeconds = 0
            watch.lastSignature = watch.signature
        }
    }

    /// Minutes and seconds of play by the game's own clock, and the frame number.
    private var diagnosticTime: String {
        let seconds = Int(Double(frameCount) / max(fps, 1))
        return String(format: "%ld:%02ld (frame %ld)", seconds / 60, seconds % 60, frameCount)
    }

    /// The settings that change what runs each frame.
    private var diagnosticContext: String {
        let settings: String = "run-ahead \(runAheadFrames) · speed \(speedFlag)x · rewind \(historyEnabled ? "on" : "off") · cheats \(cheatCodesOn)"
        let extras: String = " · achievements \(achievementsActive ? "on" : "off") · online \(netplay != nil ? "yes" : "no")"
        let machine: String = " · PiP auto \(GamePictureInPicture.automatic ? "on" : "off") · memory \(MemoryInfo.footprint >> 20) MiB"
        let thread: String = " · " + watchdog.lastSecondSummary
        return settings + extras + machine + thread
    }

    /// The settings for the watchdog's notes. Read from the watchdog's queue, so only plain values (no objects).
    private var watchdogContext: String {
        let settings: String = "run-ahead \(runAheadFrames) · speed \(speedFlag)x · rewind \(historyEnabled ? "on" : "off") · cheats \(cheatCodesOn)"
        let extras: String = " · achievements \(achievementsActive ? "on" : "off") · online \(onlineLocked ? "yes" : "no")"
        let machine: String = " · PiP auto \(GamePictureInPicture.automatic ? "on" : "off") · memory \(MemoryInfo.footprint >> 20) MiB"
        let thread: String = " · " + watchdog.lastSecondSummary
        return settings + extras + machine + thread
    }

    /// A cheap fingerprint of a frame: up to about 4,000 of its pixels, spread over the whole picture.
    private static func pictureSignature(_ bytes: Data) -> UInt64 {
        bytes.withUnsafeBytes { raw -> UInt64 in
            let count = raw.count / 4
            guard count > 0 else { return 0 }
            let step = max(1, count / 4096) | 1
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            var index = 0
            while index < count {
                hash = (hash ^ UInt64(raw.loadUnaligned(fromByteOffset: index * 4, as: UInt32.self))) &* 0x100_0000_01b3
                index += step
            }
            return hash
        }
    }

    // MARK: Save states

    /// Adds the current moment to the quick-rewind history. Emulation thread only, between frames.
    private func recordHistory() {
        let start = heavyRewind ? CACurrentMediaTime() : 0
        guard let core, let state = serializedState(core) else { return }
        if usesHardwareRender { refreshHardwareSnapshot() }
        history.append(state, image: lastImage, frame: rewindFrame, fps: fps)
        guard heavyRewind else { return }
        // A capture costing more than its budget (half a frame on most consoles) shows as a hitch: capture half as
        // often, down to the console's slowest rate, and give up on rewind for this game if it is still slow then.
        let budget = rewindPlan.budget / max(fps, 1)
        if CACurrentMediaTime() - start > budget {
            slowCaptures += 1
            if slowCaptures >= 3 {
                slowCaptures = 0
                if historyInterval >= rewindPlan.most {
                    history.markTooSlow()
                    NSLog("kestrel rewind: turned off for this game, capture too slow")
                    KestrelLog.once("rewind.slow", "\(diagnosticTime): rewind turned off for this game, capturing was too slow")
                } else {
                    historyInterval *= 2
                }
            }
        } else if slowCaptures > 0 {
            slowCaptures -= 1
        }
    }

    private func numberOnDisc(at index: UInt32) -> Int {
        let slot = Int(index)
        guard playlistDiscNumbers.count == discCount, playlistDiscNumbers.indices.contains(slot) else { return slot + 1 }
        return playlistDiscNumbers[slot]
    }

    /// The core changes media with its virtual tray open. Preserve the old disc on failure. Off the main thread
    /// (`offMain`); `done` gets whether it changed, on the main thread, with `discNumber` already updated.
    func switchDisc(_ done: @escaping (Bool) -> Void) {
        guard discCount > 1, let discs = LibretroHost.discs,
              let eject = discs.set_eject_state, let select = discs.set_image_index,
              let current = discs.get_image_index, let count = discs.get_num_images else { done(false); return }
        offMain({ () -> UInt32? in self.withCore { () -> UInt32? in
            let previous = current(), total = count()
            guard total > 1, eject(true) else { return nil }
            let next = (previous + 1) % total
            guard select(next), eject(false) else {
                _ = select(previous)
                _ = eject(false)
                return nil
            }
            self.history.clear()
            return next
        } }, then: { index in
            guard let index else { done(false); return }
            self.discNumber = self.numberOnDisc(at: index)
            done(true)
        })
    }

    func restart() {
        // Resetting one side of a match would split the two games apart.
        guard let core, netplayMatch == nil, pcAttachment == nil else { return }
        offMain {
            self.withCore {
                self.history.clear()
                core.reset()
            }
        }
    }

    /// Read from the Cheats screen on the main thread: waits a quarter of a second at most for the core (nil past that).
    var threeDSCheatTitleID: UInt64? {
        guard let read = core?.threeDSGetTitleID, let value = withCore(within: 0.25, { read() }) else { return nil }
        return value == 0 ? nil : value
    }

    /// As `threeDSCheatTitleID`: a quarter of a second at most.
    var dolphinCheatDisc: DolphinCheats.Disc? {
        guard let read = core?.dolphinGetDiscID else { return nil }
        let disc = withCore(within: 0.25) { () -> DolphinCheats.Disc? in
            var id = [CChar](repeating: 0, count: 7)
            var revision: UInt16 = 0
            guard read(&id, &revision) else { return nil }
            return DolphinCheats.Disc(id: String(cString: id), revision: revision)
        }
        return disc ?? nil
    }

    /// The codes go to the core off the main thread (`offMain`), in order with the other requests.
    func applyCheats(_ cheats: [GameCheat]) {
        guard let core, !onlineLocked, input.system.cheatDirectory != nil else { return }
        let system = input.system
        offMain { self.withCore { self.cheatCodesOn = Self.installCheats(cheats, system: system, core: core) } }
        CheatFreezeWatch.changed(game: gameID, title: cheatWatchTitle, cheats: cheats.filter(\.enabled))
    }

    /// Returns how many of `cheats` are on.
    @discardableResult
    private static func installCheats(_ cheats: [GameCheat], system: GameSystem, core: LibretroCore) -> Int {
        let enabled = cheats.filter(\.enabled).count
        if system.usesDolphinCheats {
            let words = cheats.filter(\.enabled).compactMap { DolphinCheats.words($0.code) }.flatMap { $0 }
            _ = words.withUnsafeBufferPointer { core.dolphinSetDirectCheats?($0.baseAddress, $0.count / 2) }
            return enabled
        }
        if system == .psp {
            let words = cheats.filter(\.enabled).compactMap { PSPCheats.words($0.code) }.flatMap { $0 }
            _ = words.withUnsafeBufferPointer { core.pspSetDirectCheats?($0.baseAddress, $0.count / 2) }
            return enabled
        }
        if system == .dreamcast {
            DreamcastMemoryCheat.install(cheats, in: core)
            return enabled
        }
        core.cheatReset()
        var index: UInt32 = 0
        for cheat in cheats where cheat.enabled {
            guard let code = system.cheatCode(cheat.code) else { continue }
            let singles = [.nes, .snes, .genesis].contains(system) ? code.components(separatedBy: "+") : [code]
            for line in singles {
                line.withCString { core.cheatSet(index, true, $0) }
                index += 1
            }
        }
        return enabled
    }

    /// The most recent frame, for the main thread: at once when it's the last frame shown, otherwise (the PSP's and 3DS's
    /// Vulkan picture, the PS2's renderer, which need the core) off the main thread (`offMain`). `done` runs on the
    /// main thread, straight away in the first case.
    func captureImage(_ done: @escaping (CGImage?) -> Void) {
        guard capturesVulkanOnDemand || (usesDirectPS2Metal && core?.capturePS2Metal != nil) else { return done(lastImage) }
        offMain({ () -> CGImage? in self.currentImage }, then: done)
    }

    /// The most recent frame, for save thumbnails. Can wait for the core: off the main thread (`captureImage`), or in
    /// the debug test hooks.
    var currentImage: CGImage? {
        if capturesVulkanOnDemand { return vulkanScreenshot(pausing: false) }
        guard usesDirectPS2Metal, let capture = core?.capturePS2Metal else { return lastImage }
        return withCore {
            var data = Data(count: 320 * 240 * 4)
            var width: UInt32 = 0, height: UInt32 = 0
            let ok = data.withUnsafeMutableBytes { capture($0.baseAddress, $0.count, &width, &height) }
            guard ok, width > 0, height > 0, width <= 320, height <= 240,
                  let provider = CGDataProvider(data: data as CFData) else { return nil }
            return CGImage(width: Int(width), height: Int(height), bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: Int(width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    // ARMSX2 serializes an eight-byte little-endian ZIP length followed by the archive.
    // A manual save already contains its own screenshot of the suspended machine.
    private func ps2StateThumbnail(_ state: Data) -> CGImage? {
        let header = MemoryLayout<UInt64>.size
        guard state.count > header else { return nil }
        let length = state.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self).littleEndian }
        guard length > 0, length <= UInt64(state.count - header),
              let archive = try? Archive(data: state.subdata(in: header..<(header + Int(length))), accessMode: .read),
              let entry = archive["Screenshot.png"], entry.type == .file, entry.uncompressedSize <= 4_194_304 else { return nil }
        var png = Data()
        do {
            try archive.extract(entry) { png.append($0) }
        } catch { return nil }
        return UIImage(data: png)?.cgImage
    }

    /// The whole machine state as the core serialises it.
    func saveState() -> Data? {
        guard let core else { return nil }
        return withCore { self.serializedState(core) }
    }

    /// Called between frames with exclusive access to the core.
    private func serializedState(_ core: LibretroCore) -> Data? {
        let size = core.serializeSize()
        guard size > 0 else { return nil }
        var state = Data(count: size)
        guard state.withUnsafeMutableBytes({ core.serialize($0.baseAddress, size) }) else { return nil }
        if let length = core.stateSize?(), length > 0, length <= UInt64(state.count) {
            return state.prefix(Int(length))
        }
        return core.kind.compactState(state)
    }

    @discardableResult
    func loadState(_ state: Data) -> Bool {
        restore(state, at: nil)
    }

    func rewind(to entry: RewindHistory.Entry) -> Bool {
        guard let state = entry.restoreData() else { return false }
        return restore(state, at: entry.frame)
    }

    private func restore(_ state: Data, at frame: Int?) -> Bool {
        guard let core, !onlineLocked else { return false }
        return withCore {
            guard state.withUnsafeBytes({ core.unserialize($0.baseAddress, $0.count) }) else { return false }
            if core.kind == .mesens { self.reconnectMesenSPorts(core) }
            self.audio.flush()
            if let frame { self.history.keep(through: frame) } else { self.history.clear() }
            self.rewindFrame = frame ?? 0
            self.lastHistoryFrame = self.rewindFrame
            return true
        }
    }

    /// `rewind(to:)` off the main thread (`offMain`); `done` gets whether it loaded, on the main thread.
    func rewind(to entry: RewindHistory.Entry, then done: @escaping (Bool) -> Void) {
        offMain({ () -> Bool in self.rewind(to: entry) }, then: done)
    }

    /// Mesen-S keeps which controller is in each port inside its states, and loading one (a save, a rewind) puts those
    /// back, while its libretro side still holds what it was last told and ignores being told the same again. A state
    /// from before a second controller was plugged in would leave that player without one. The connected ports are
    /// unplugged and plugged in again, so they match the seats; Mesen-S makes the change at the end of the next frame.
    /// Holding `coreLock` (inside `restore`). Player 1, which Mesen-S always has, is left alone.
    private func reconnectMesenSPorts(_ core: LibretroCore) {
        guard let setDevice = core.setControllerPortDevice, playerCount > 1 else { return }
        for index in 1..<playerCount where index < seats.count && seats[index] != nil {
            setDevice(UInt32(index), 0)
            connectPort(index, core: core)
        }
    }

    @discardableResult
    func saveSlot(_ index: Int, kind: SaveSlot.Kind = .manual) -> SaveSlot? {
        guard !playsInPCRoom, let state = saveState() else { return nil }
        let image = usesDirectPS2Metal ? (ps2StateThumbnail(state) ?? currentImage) : currentImage
        return SaveStateStore.write(state, thumbnail: image, gameID: gameID, kind: kind, index: index)
    }

    @discardableResult
    func loadSlot(_ slot: SaveSlot) -> Bool {
        guard let state = SaveStateStore.read(slot) else { return false }
        return loadState(state)
    }

    /// Saves into the next free slot of `kind` (one past the highest), off the main thread (`offMain`) and in order
    /// with the other requests, so a save asked for while paused saves the paused game even if the menu closes first.
    /// `done` gets the slot, or nil if it couldn't save, on the main thread.
    func saveNextSlot(kind: SaveSlot.Kind = .manual, then done: @escaping (SaveSlot?) -> Void = { _ in }) {
        guard core != nil else { return done(nil) }
        let gameID = gameID
        offMain({ () -> SaveSlot? in
            let next = (SaveStateStore.slots(for: gameID, kind: kind).map(\.index).max() ?? 0).addingReportingOverflow(1)
            guard !next.overflow else { return nil }
            return self.saveSlot(next.partialValue, kind: kind)
        }, then: done)
    }

    /// `loadSlot` off the main thread (`offMain`); `done` gets whether it loaded, on the main thread.
    func loadSlot(_ slot: SaveSlot, then done: @escaping (Bool) -> Void) {
        offMain({ () -> Bool in self.loadSlot(slot) }, then: done)
    }

    func slots(kind: SaveSlot.Kind = .manual) -> [SaveSlot] {
        SaveStateStore.slots(for: gameID, kind: kind)
    }

    // MARK: Battery saves

    private func batteryData() -> Data? {
        guard let core else { return nil }
        let size = core.getMemorySize(0)
        guard size > 0, let pointer = core.getMemoryData(0) else { return nil }
        return Data(bytes: pointer, count: size)
    }

    private func restoreBatterySave() {
        // A DS game on melonDS DS continues from the save the usual DS core wrote.
        if let legacy = dsLegacySave, let data = try? Data(contentsOf: legacy), !data.isEmpty {
            try? data.write(to: SaveStateStore.batterySaveURL(for: gameID), options: .atomic)
        }
        guard let core, let saved = try? Data(contentsOf: SaveStateStore.batterySaveURL(for: gameID)) else { return }
        let size = core.getMemorySize(0)
        guard size > 0, let pointer = core.getMemoryData(0) else { return }
        saved.copyBytes(to: pointer.assumingMemoryBound(to: UInt8.self), count: min(size, saved.count))
        lastBatterySave = saved
    }

    private func persistBatterySave() {
        guard !netplayGuest, let data = batteryData(), data != lastBatterySave else { return }
        // A cartridge that was never written is all 0xFF or all zero; nothing worth keeping.
        guard data.contains(where: { $0 != 0xFF }) && data.contains(where: { $0 != 0 }) else { return }
        try? data.write(to: SaveStateStore.batterySaveURL(for: gameID), options: .atomic)
        // ...and the usual DS core finds it again offline.
        if let legacy = dsLegacySave { try? data.write(to: legacy, options: .atomic) }
        lastBatterySave = data
    }

    private func persistBatterySaveIfChanged() {
        lockCore(caller: "persistBatterySaveIfChanged")
        persistBatterySave()
        coreLock.unlock()
    }
}

/// The Lynx picture's turn: Handy's handy_rot values, in the order the in-game menu steps through them. Automatic
/// follows the cartridge header; the others are for games whose header doesn't say (homebrew, raw .o and .lyx files).
enum LynxRotation {
    static let automatic = "Auto"
    static let values = [automatic, "None", "270", "180", "90"]

    static func title(_ value: String) -> String {
        switch value {
        case "None": "Off".localized
        case "270": "Clockwise".localized
        case "180": "Upside down".localized
        case "90": "Anticlockwise".localized
        default: "Automatic".localized
        }
    }

    static func next(after value: String) -> String {
        values[((values.firstIndex(of: value) ?? 0) + 1) % values.count]
    }

    private static func key(for game: Game) -> String { "lynx.rotation.\(game.id.uuidString)" }

    static func saved(for game: Game) -> String {
        UserDefaults.standard.string(forKey: key(for: game)).flatMap { values.contains($0) ? $0 : nil } ?? automatic
    }

    static func save(_ value: String, for game: Game) {
        if value == automatic { UserDefaults.standard.removeObject(forKey: key(for: game)) } else { UserDefaults.standard.set(value, forKey: key(for: game)) }
    }
}

// MARK: Online play with a friend

extension EmulatorSession: NetplayHost {
    func netplayRun(_ inputs: (NetInput, NetInput), present: Bool, muted: Bool) {
        guard let core else { return }
        netplayInputs = inputs
        presentFrame = present
        mutesAudio = muted
        core.run()
        presentFrame = true
        mutesAudio = false
    }

    func netplaySaveState() -> Data? {
        guard let core else { return nil }
        let size = core.serializeSize()
        guard size > 0 else { return nil }
        var state = Data(count: size)
        let saved = state.withUnsafeMutableBytes { core.serialize($0.baseAddress, size) }
        return saved ? state : nil
    }

    func netplayLoadState(_ state: Data) -> Bool {
        guard let core else { return false }
        return state.withUnsafeBytes { core.unserialize($0.baseAddress, $0.count) }
    }

    func netplayWithMemory<T>(_ body: (UnsafeRawBufferPointer) -> T) -> T? {
        guard let core else { return nil }
        let size = core.getMemorySize(2)
        guard size > 0, let pointer = core.getMemoryData(2) else { return nil }
        return body(UnsafeRawBufferPointer(start: UnsafeRawPointer(pointer), count: size))
    }

    func netplayBatteryData() -> Data? { batteryData() }

    func netplayLoadBattery(_ data: Data) {
        guard let core else { return }
        let size = core.getMemorySize(0)
        guard size > 0, let pointer = core.getMemoryData(0) else { return }
        data.copyBytes(to: pointer.assumingMemoryBound(to: UInt8.self), count: min(size, data.count))
    }

    /// The match ended (the friend left, or a desync): the game carries on here, on this phone's controls alone.
    /// Emulation thread, holding the core lock.
    fileprivate func leaveNetplay(_ core: LibretroCore) {
        netplay = nil
        netplayInputs = (NetInput(), NetInput())
        core.setInputPoll(inputPollCallback)
        core.setInputState(inputStateCallback)
    }

    /// Dolphin reads these as it boots (Tools/patches/dolphin-0010): the match's shared clock and memory card folder.
    /// Set or cleared on every launch, so a match never leaks into the next game.
    /// A room's large-console match (`pcMatch`) sets the same two: the host's clock and slot A's folder of the match.
    fileprivate static func setNetplayEnvironment(_ match: NetplayMatch?, pcMatch: PCNetplay.MatchStart?, kind: LibretroCore.Kind) {
        if let match, kind == .dolphin {
            setenv("KESTREL_NETPLAY_RTC", String(max(1, match.settings.clock)), 1)
            if let folder = match.saveFolder { setenv("KESTREL_NETPLAY_GCI_A", folder.path, 1) } else { unsetenv("KESTREL_NETPLAY_GCI_A") }
        } else if let pcMatch, kind == .dolphin {
            setenv("KESTREL_NETPLAY_RTC", String(max(1, pcMatch.clock)), 1)
            setenv("KESTREL_NETPLAY_GCI_A", pcMatch.folder.path, 1)
        } else if let pcMatch, kind == .mame {
            // MAME reads the clock (Tools/patches/mame-0003): the machine's date and time, in universal time on every device.
            setenv("KESTREL_NETPLAY_RTC", String(max(1, pcMatch.clock)), 1)
            unsetenv("KESTREL_NETPLAY_GCI_A")
        } else {
            unsetenv("KESTREL_NETPLAY_RTC")
            unsetenv("KESTREL_NETPLAY_GCI_A")
        }
    }
}

// MARK: Online play with a PC

extension EmulatorSession: PCNetplayHost {
    /// A PlayStation room's state carries the memory card, which PCSX ReARMed's states leave out: the core's state, the
    /// card as it is, then the card's length as a little-endian UInt32 (kestrel-android docs/online-cores.md, section 5).
    private var pcSendsCard: Bool { input.system == .ps1 }

    func pcNetplayWithoutInput<T>(_ body: () -> T) -> T {
        let held = pcInputs
        pcInputs = [NetInput](repeating: NetInput(), count: PCNetplaySession.maxPlayers)
        defer { pcInputs = held }
        return body()
    }

    func pcNetplaySerialize() -> Data? {
        guard var state = netplaySaveState() else { return nil }
        if pcSendsCard, let core {
            let size = core.getMemorySize(0)
            if size > 0, let card = core.getMemoryData(0) { state.append(Data(bytes: card, count: size)) }
            var length = UInt32(max(0, size)).littleEndian
            state.append(Data(bytes: &length, count: 4))
        }
        return state
    }

    /// Splits the card off a PlayStation room's state and puts it in the core's save memory; nil when the length doesn't
    /// fit or isn't the core's own card size, and the state is then refused. A guest's card is never written to disk
    /// (its battery saves are off).
    private func pcTakeCard(_ state: Data) -> Data? {
        guard pcSendsCard else { return state }
        guard let core, state.count >= 4 else { return nil }
        let bytes = [UInt8](state.suffix(4))
        let length = Int(UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24)
        guard length <= state.count - 4, length == core.getMemorySize(0) else { return nil }
        let cardStart = state.startIndex + state.count - 4 - length
        if length > 0 {
            guard let pointer = core.getMemoryData(0) else { return nil }
            state[cardStart..<(cardStart + length)].copyBytes(to: pointer.assumingMemoryBound(to: UInt8.self), count: length)
        }
        return state[state.startIndex..<cardStart]
    }

    func pcNetplayMemory() -> UnsafeRawBufferPointer {
        guard let core, let pointer = core.getMemoryData(2) else { return UnsafeRawBufferPointer(start: nil, count: 0) }
        return UnsafeRawBufferPointer(start: UnsafeRawPointer(pointer), count: max(0, core.getMemorySize(2)))
    }

    func pcNetplayUnserialize(_ room: Data) -> Bool {
        guard let state = pcTakeCard(room) else { return false }
        // The first state the room's game takes: loaded, one frame run, loaded again, as the PC does (its
        // EmulatorSession's INetplayGame.Unserialize), so the little a core keeps out of its states (sound timing)
        // comes from the room's game and not from a game that has only just started.
        if pcLoads == 0 {
            pcLoads = 1
            if let core, netplayLoadState(state) {
                pcInputs = [NetInput](repeating: NetInput(), count: PCNetplaySession.maxPlayers)
                presentFrame = false
                mutesAudio = true
                core.run()
                presentFrame = true
                mutesAudio = false
                // The frame may have touched the card: the room's goes back before the second load.
                _ = pcTakeCard(room)
            }
        }
        return netplayLoadState(state)
    }

    func pcNetplayLocalInput() -> NetInput { NetInput(input) }

    /// The saves a large console's match starts from: the core's save memory as "battery" when it has any, and on the
    /// GameCube slot A's .gci files of this game (the ones the Game Center match sends too, NetplaySaves). An arcade game:
    /// MAME's NVRAM files for the set as it last wrote them, by file name (its folder for a set is flat); MAME has no
    /// battery.
    func pcNetplaySavePackage() -> [(name: String, data: Data)] {
        var files: [(name: String, data: Data)] = []
        if let battery = batteryData(), !battery.isEmpty { files.append(("battery", battery)) }
        if input.system == .gamecube, let file = pcGameFile {
            files += NetplaySaves.hostGameCubeSaves(file: file)
        }
        if input.system == .arcade, let file = pcGameFile {
            let folder = URL(fileURLWithPath: gameSaveDirectory.map { String(cString: $0.path) } ?? String(cString: systemDirectory), isDirectory: true)
                .appendingPathComponent(ArcadeSets.nvramPath(of: file), isDirectory: true)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for name in names.sorted() where !name.hasPrefix(".") {
                guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { continue }
                files.append((name, data))
            }
        }
        return files
    }

    var pcNetplayFps: Double { fps }

    /// One pass of the emulation loop in a room: a frame when every player's buttons for it are here, and one more when
    /// this game has fallen behind the others. Emulation thread, holding the core lock.
    fileprivate func pcNetplayTick(_ core: LibretroCore, _ room: PCNetplaySession) {
        for run in 0..<2 {
            if room.isClosed {
                leavePCNetplay(core)
                return
            }
            guard room.beforeFrame(self) else { return }
            // It may have ended just now (a state that didn't load): the game goes on alone from the next pass.
            if room.isClosed {
                leavePCNetplay(core)
                return
            }
            pcInputs = room.frameInputs()
            presentFrame = true
            core.run()
            room.afterFrame()
            if run == 0 && !room.isBehind { return }
        }
    }

    /// The room ended (or the player left it): the game carries on here, on this phone's controls alone.
    fileprivate func leavePCNetplay(_ core: LibretroCore) {
        pcNetplay = nil
        pcInputs = [NetInput](repeating: NetInput(), count: PCNetplaySession.maxPlayers)
        core.setInputPoll(inputPollCallback)
        core.setInputState(inputStateCallback)
    }
}

/// What `EmulatorSession.checkPicture` compares from one second to the next. Emulation thread.
private struct PictureWatch {
    /// Software frames handed to the display, and a fingerprint of the newest.
    var presented = 0
    var signature: UInt64 = 0
    var lastSignature: UInt64 = 0
    var checkedFrames = 0
    var checkedPresented = 0
    var checkedAudio = 0
    var checkedShown = 0
    /// Seconds in a row with frames run but none sent, sent but none on screen, and with the same picture.
    var silentSeconds = 0
    var unshownSeconds = 0
    var sameSeconds = 0
    var startFootprint: UInt64 = 0
    var memoryStep = 0
}
