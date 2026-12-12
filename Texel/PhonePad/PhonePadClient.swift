import CoreHaptics
import CoreMotion
import Foundation
import Network
import UIKit

/// The phone as a controller for Kestrel Lab on a PC (Settings › Use as a PC controller).
///
/// Protocol v1, shared with the PC app:
/// - The PC advertises `_kestrelpad._tcp` over Bonjour (instance name = the PC's name) and serves a WebSocket at
///   `ws://<pc>:47820/pad`. Its QR code holds `http://<ip>:47820/?k=<6-digit code>`.
/// - Phone → PC: `hello` with the code, then `pad` on every change and at least every 250 ms (the PC drops a phone
///   after 3 s of silence), and `motion` up to 60 times a second when turned on.
/// - PC → phone: `welcome` (player number and the console in play, sent again when either changes), `denied`
///   (why: code, full or off), `rumble` and `bye`.
/// - Buttons go by position, in SDL GameController bit order: A is the bottom face button, B right, X left, Y top,
///   whatever the console calls them on screen.
@MainActor @Observable
final class PhonePadClient {
    static let shared = PhonePadClient()

    struct PC: Identifiable, Hashable {
        var id: String { name }
        let name: String
        let endpoint: NWEndpoint
        /// Another phone (it advertises an id): reached directly, with or without a Wi-Fi network.
        var isPhone = false
    }

    enum State: Equatable {
        case idle
        case connecting
        case connected
        case failed(String)
    }

    enum Bit: Int {
        case a = 0, b, x, y, back, guide, start, l3, r3, lb, rb, up, down, left, right
    }

    private(set) var pcs: [PC] = []
    private(set) var state: State = .idle
    private(set) var pcName = ""
    private(set) var player = 0
    /// The console the PC is playing (a `GameSystem` raw value), nil in its menus.
    private(set) var system: GameSystem?
    var sendsMotion = false { didSet { updateMotion() } }
    /// Wii games: the phone points like a Wii Remote and its motion goes along, whatever the Motion switch says.
    private var playsWii: Bool { system == .wii }
    private var lastAim: SIMD2<Float>?
    private var aiming = false

    private var buttons: UInt32 = 0
    private var sticks = (lx: 0, ly: 0, rx: 0, ry: 0)
    private var triggers = (lt: 0, rt: 0)

    /// While the PC plays a game, the phone shows that console's own touch controls (the same skin and layout as when
    /// the game plays on the phone). They press buttons on this, as they would for a game here; 60 times a second
    /// it is read and sent on, mapped by position.
    let touchInput = GameInput()
    private var touchTimer: Timer?
    private var touchButtons: UInt32 = 0

    private var browser: NWBrowser?
    private var task: URLSessionWebSocketTask?
    /// The connection to another phone (Network framework, so it can go over peer-to-peer Wi-Fi).
    private var link: NWConnection?
    private let session = URLSession(configuration: .ephemeral)
    /// Connects to the same device again with the same code. A lost connection (its app went to the background, the
    /// Wi-Fi dropped for a moment) is tried again for two minutes, without asking for anything.
    private var again: (() -> Void)?
    private var retryUntil: Date?
    /// Counts connections, so a retry that was cancelled or overtaken is told from the one that counts.
    private var attempt = 0
    private var keepAlive: Timer?
    private let motion = CMMotionManager()
    private var haptics: CHHapticEngine?
    private var rumblePlayer: CHHapticPatternPlayer?

    private init() {}

    // MARK: Finding PCs

    func startBrowsing() {
        guard browser == nil else { return }
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_kestrelpad._tcp", domain: nil), using: parameters)
        let own = PhonePadHost.deviceID
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap { result -> PC? in
                guard case let .service(name, _, _, _) = result.endpoint else { return nil }
                // This phone itself, when it's open to other phones.
                var isPhone = false
                if case let .bonjour(txt) = result.metadata {
                    if txt["id"] == own { return nil }
                    isPhone = txt["id"] != nil
                }
                return PC(name: name, endpoint: result.endpoint, isPhone: isPhone)
            }
            Task { @MainActor in self?.pcs = found.sorted { $0.name < $1.name } }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stopBrowsing() {
        browser?.cancel()
        browser = nil
    }

    // MARK: Connecting

    /// A PC found on the network, with the code it shows.
    func connect(to pc: PC, code: String) {
        pcName = pc.name
        startOver()
        state = .connecting
        if pc.isPhone {
            openDirect(pc.endpoint, code: code)
            return
        }
        let mine = attempt
        Task {
            do {
                let url = try await Self.resolve(pc.endpoint)
                // Cancelled, or another device chosen, while the address was looked up.
                guard mine == attempt else { return }
                open(url, code: code)
            } catch {
                guard mine == attempt else { return }
                state = .failed("Couldn't reach \(pc.name). Check that both are on the same Wi-Fi.")
            }
        }
    }

    /// The PC's QR code (`http://<ip>:47820/?k=<code>`) or an address typed by hand.
    func connect(address: String, code: String? = nil) {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "http://" + text }
        guard let parsed = URLComponents(string: text), let host = parsed.host, !host.isEmpty else {
            state = .failed("That isn't an address.")
            return
        }
        let key = code ?? parsed.queryItems?.first { $0.name == "k" }?.value ?? ""
        guard key.count == 6 else {
            state = .failed("Enter the 6-digit code the other device shows.")
            return
        }
        var ws = URLComponents()
        ws.scheme = "ws"
        ws.host = host
        ws.port = parsed.port ?? 47820
        ws.path = "/pad"
        guard let url = ws.url else { return }
        pcName = host
        startOver()
        state = .connecting
        open(url, code: key)
    }

    func disconnect() {
        if state == .connected { send(#"{"t":"bye"}"#) }
        startOver()
        close()
        state = .idle
    }

    /// Forgets the last device: nothing connects to it again by itself.
    private func startOver() {
        attempt += 1
        again = nil
        retryUntil = nil
    }

    /// The connection ended by itself, or an attempt got no answer.
    private func ended(_ reason: String) {
        let dropped = state == .connected
        close()
        if dropped { retryUntil = Date().addingTimeInterval(120) }
        guard let again, let retryUntil, Date() < retryUntil else {
            startOver()
            state = .failed(reason)
            return
        }
        state = .connecting
        UIApplication.shared.isIdleTimerDisabled = true
        attempt += 1
        let mine = attempt
        Task {
            try? await Task.sleep(for: .seconds(dropped ? 0.5 : 2))
            if mine == attempt, state == .connecting { again() }
        }
    }

    private func open(_ url: URL, code: String) {
        close()
        again = { [weak self] in self?.open(url, code: code) }
        let task = session.webSocketTask(with: url)
        self.task = task
        task.resume()
        let name = UIDevice.current.name.replacingOccurrences(of: "\"", with: "'")
        send(#"{"t":"hello","k":"\#(code)","name":"\#(name)","app":"kestrel-ios","v":1}"#)
        receive(on: task)
        // No welcome in 8 seconds: the PC isn't answering.
        Task {
            try? await Task.sleep(for: .seconds(8))
            if self.task === task && state == .connecting {
                ended("\(pcName) didn't answer. Check that Phones as controllers is on there.")
            }
        }
    }

    /// Another phone: a WebSocket over the Network framework straight to its Bonjour service, so two phones with no
    /// Wi-Fi network between them still find each other.
    private func openDirect(_ endpoint: NWEndpoint, code: String) {
        close()
        again = { [weak self] in self?.openDirect(endpoint, code: code) }
        let parameters = NWParameters.tcp
        let websocket = NWProtocolWebSocket.Options()
        websocket.autoReplyPing = true
        parameters.defaultProtocolStack.applicationProtocols.insert(websocket, at: 0)
        parameters.includePeerToPeer = true
        let link = NWConnection(to: endpoint, using: parameters)
        self.link = link
        link.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, self.link === link else { return }
                switch state {
                case .ready:
                    let name = UIDevice.current.name.replacingOccurrences(of: "\"", with: "'")
                    self.send(#"{"t":"hello","k":"\#(code)","name":"\#(name)","app":"kestrel-ios","v":1}"#)
                    self.receive(on: link)
                case .failed, .cancelled:
                    self.lost()
                default:
                    break
                }
            }
        }
        link.start(queue: .main)
        Task {
            try? await Task.sleep(for: .seconds(8))
            if self.link === link && state == .connecting {
                ended("\(pcName) didn't answer. Check that Let other phones join is on there.")
            }
        }
    }

    private func receive(on link: NWConnection) {
        link.receiveMessage { [weak self] data, _, _, error in
            Task { @MainActor in
                guard let self, self.link === link else { return }
                if error != nil { self.lost(); return }
                if let data, let text = String(data: data, encoding: .utf8) { self.handle(text) }
                if self.link === link { self.receive(on: link) }
            }
        }
    }

    private func lost() {
        let wasConnected = state == .connected
        guard wasConnected || state == .connecting else { return }
        ended(wasConnected || retryUntil != nil ? "Lost the connection to \(pcName)." : "Couldn't connect to \(pcName).")
    }

    private func close() {
        link?.cancel()
        link = nil
        stopAiming()
        system = nil
        keepAlive?.invalidate()
        keepAlive = nil
        touchTimer?.invalidate()
        touchTimer = nil
        touchInput.touchBits = 0
        touchButtons = 0
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        motion.stopDeviceMotionUpdates()
        stopRumble()
        UIApplication.shared.isIdleTimerDisabled = false
        buttons = 0
        sticks = (0, 0, 0, 0)
        triggers = (0, 0)
    }

    private func receive(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.task === task else { return }
                switch result {
                case .success(let message):
                    if case let .string(text) = message { self.handle(text) }
                    if self.task === task { self.receive(on: task) }
                case .failure:
                    self.lost()
                }
            }
        }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kind = message["t"] as? String else { return }
        switch kind {
        case "welcome":
            player = message["player"] as? Int ?? player
            let next = (message["system"] as? String).flatMap(GameSystem.init(rawValue:))
            if next != system {
                system = next
                // A different console: nothing stays held from the last one's controls.
                touchInput.touchBits = 0
                touchInput.setTouchStick(0, x: 0, y: 0)
                touchInput.setTouchStick(1, x: 0, y: 0)
                if let next { touchInput.system = next }
                if next == .wii { startAiming() } else { stopAiming() }
                updateMotion()
                buttons = 0
                sticks = (0, 0, 0, 0)
                triggers = (0, 0)
                sendPad()
            }
            retryUntil = nil
            if state != .connected {
                state = .connected
                UIApplication.shared.isIdleTimerDisabled = true
                startKeepAlive()
                startTouchReading()
                updateMotion()
                sendPad()
            }
        case "denied":
            let why = message["why"] as? String
            // Back within seconds of a drop, this phone's own old place may still be taken.
            if why == "full", retryUntil != nil { lost(); return }
            startOver()
            close()
            let reason: String = switch why {
            case "code": "That code didn't match. Check the code and try again."
            case "full": "Four phones are already connected to \(pcName)."
            case "off": "Phones as controllers is off on \(pcName). Turn it on in Kestrel Lab's settings."
            default: "\(pcName) didn't accept the connection."
            }
            state = .failed(reason)
        case "rumble":
            rumble(strong: message["strong"] as? Double ?? 0, weak: message["weak"] as? Double ?? 0)
        case "bye":
            startOver()
            close()
            state = .failed("\(pcName) ended the connection.")
        default:
            break
        }
    }

    // MARK: Input

    /// The Kestrel button: a short press of Guide, which opens the PC's pause menu.
    func tapGuide() {
        set(.guide, true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self.set(.guide, false) }
    }

    /// Libretro's joypad buttons from the console touch controls, to the PC's positional buttons: libretro B is the
    /// bottom face button, A the right, Y the left and X the top, as on an SNES.
    private static let touchMap: [(RetroPad, Bit)] = [
        (.b, .a), (.a, .b), (.y, .x), (.x, .y), (.select, .back), (.start, .start), (.l3, .l3), (.r3, .r3),
        (.l, .lb), (.r, .rb), (.up, .up), (.down, .down), (.left, .left), (.right, .right),
    ]

    private func startTouchReading() {
        touchTimer?.invalidate()
        touchTimer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { _ in
            Task { @MainActor in PhonePadClient.shared.readTouchControls() }
        }
    }

    private func readTouchControls() {
        guard state == .connected, system != nil else { return }
        if playsWii { sendAim() }
        let held = touchInput.touchBits
        var next: UInt32 = 0
        for (pad, bit) in Self.touchMap where held & pad.bit != 0 { next |= UInt32(1) << UInt32(bit.rawValue) }
        let stick = touchInput.touchStickValues
        let lt = held & RetroPad.l2.bit != 0 ? 32767 : 0, rt = held & RetroPad.r2.bit != 0 ? 32767 : 0
        let axes = (Self.axis(Double(stick[0])), Self.axis(Double(stick[1])), Self.axis(Double(stick[2])), Self.axis(Double(stick[3])))
        // The Kestrel button's Guide press is kept apart from the touch controls.
        let combined = next | (buttons & (UInt32(1) << UInt32(Bit.guide.rawValue)))
        let moved = axes.0 != sticks.lx || axes.1 != sticks.ly || axes.2 != sticks.rx || axes.3 != sticks.ry
        guard combined != buttons || moved || lt != triggers.lt || rt != triggers.rt else { return }
        touchButtons = next
        buttons = combined
        sticks = axes
        triggers = (lt, rt)
        sendPad()
    }

    func set(_ bit: Bit, _ down: Bool) {
        let mask = UInt32(1) << UInt32(bit.rawValue)
        let next = down ? buttons | mask : buttons & ~mask
        guard next != buttons else { return }
        buttons = next
        sendPad()
    }

    /// x and y from -1 to 1, y positive down.
    func setStick(right: Bool, x: Double, y: Double) {
        let sx = Self.axis(x), sy = Self.axis(y)
        if right {
            guard (sx, sy) != (sticks.rx, sticks.ry) else { return }
            sticks.rx = sx; sticks.ry = sy
        } else {
            guard (sx, sy) != (sticks.lx, sticks.ly) else { return }
            sticks.lx = sx; sticks.ly = sy
        }
        sendPad()
    }

    func setTrigger(right: Bool, pressed: Bool) {
        let value = pressed ? 32767 : 0
        if right { guard triggers.rt != value else { return }; triggers.rt = value }
        else { guard triggers.lt != value else { return }; triggers.lt = value }
        sendPad()
    }

    private static func axis(_ value: Double) -> Int {
        Int((max(-1, min(1, value)) * 32767).rounded())
    }

    private func sendPad() {
        guard state == .connected else { return }
        send(#"{"t":"pad","b":\#(buttons),"lx":\#(sticks.lx),"ly":\#(sticks.ly),"rx":\#(sticks.rx),"ry":\#(sticks.ry),"lt":\#(triggers.lt),"rt":\#(triggers.rt)}"#)
    }

    private func startKeepAlive() {
        keepAlive?.invalidate()
        keepAlive = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            Task { @MainActor in PhonePadClient.shared.sendPad() }
        }
    }

    private func send(_ text: String) {
        if let link {
            let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
            let context = NWConnection.ContentContext(identifier: "pad", metadata: [metadata])
            link.send(content: Data(text.utf8), contentContext: context, isComplete: true, completion: .idempotent)
            return
        }
        task?.send(.string(text)) { _ in }
    }

    // MARK: Pointing (Wii)

    /// Point the top of the phone at the middle of the screen and recenter; turning it moves the Wii pointer.
    /// Worked out here (the same aiming as a Wii game on this phone) and sent as a spot on the picture.
    private func startAiming() {
        WiiPhoneMotion.shared.configure(enabled: true)
        WiiPhoneMotion.shared.setAiming(true)
        aiming = true
        lastAim = nil
    }

    private func stopAiming() {
        guard aiming else { return }
        aiming = false
        WiiPhoneMotion.shared.setAiming(false)
        WiiPhoneMotion.shared.configure(enabled: false)
        lastAim = nil
    }

    func recenterAim() {
        WiiPhoneMotion.shared.recenter()
    }

    private func sendAim() {
        guard let aim = WiiPhoneMotion.shared.aim() else { return }
        let spot = SIMD2(aim.x, aim.y)
        if let lastAim, abs(lastAim.x - spot.x) < 0.001, abs(lastAim.y - spot.y) < 0.001 { return }
        lastAim = spot
        send(String(format: #"{"t":"aim","x":%.4f,"y":%.4f}"#, spot.x, spot.y))
    }

    // MARK: Motion (Wii)

    /// Gyro in degrees a second and acceleration (gravity included) in g, both in the phone's own axes: x across
    /// the screen, y up the screen, z out of the screen. The PC turns them into its controller's axes.
    private func updateMotion() {
        guard state == .connected, sendsMotion || playsWii, motion.isDeviceMotionAvailable else {
            motion.stopDeviceMotionUpdates()
            return
        }
        guard !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1 / 60
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let self, let data else { return }
            let r = data.rotationRate, g = data.gravity, u = data.userAcceleration
            let deg = 180 / Double.pi
            let gyro = [r.x * deg, r.y * deg, r.z * deg].map { String(format: "%.2f", $0) }.joined(separator: ",")
            let accel = [g.x + u.x, g.y + u.y, g.z + u.z].map { String(format: "%.3f", $0) }.joined(separator: ",")
            self.send(#"{"t":"motion","g":[\#(gyro)],"a":[\#(accel)]}"#)
        }
    }

    // MARK: Rumble

    private func rumble(strong: Double, weak: Double) {
        let intensity = Float(max(strong, weak * 0.6))
        stopRumble()
        guard intensity > 0.01, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            if haptics == nil {
                let engine = try CHHapticEngine()
                engine.resetHandler = { [weak engine] in try? engine?.start() }
                haptics = engine
            }
            try haptics?.start()
            // A long, steady buzz; the PC sends 0,0 to stop it. The weak motor feels sharper than the strong one.
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: strong >= weak ? 0.2 : 0.7),
            ], relativeTime: 0, duration: 30)
            let player = try haptics?.makePlayer(with: CHHapticPattern(events: [event], parameters: []))
            try player?.start(atTime: CHHapticTimeImmediate)
            rumblePlayer = player
        } catch {
            rumblePlayer = nil
        }
    }

    private func stopRumble() {
        try? rumblePlayer?.stop(atTime: CHHapticTimeImmediate)
        rumblePlayer = nil
    }

    // MARK: Resolving a Bonjour service to an address

    /// Bonjour gives a service name; the WebSocket needs an address. A short TCP connection to the service reveals
    /// it (IPv4, so the URL needs no zone index).
    private static func resolve(_ endpoint: NWEndpoint) async throws -> URL {
        let parameters = NWParameters.tcp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }
        let connection = NWConnection(to: endpoint, using: parameters)
        return try await withCheckedThrowingContinuation { continuation in
            var finished = false
            func finish(_ result: Result<URL, Error>) {
                guard !finished else { return }
                finished = true
                connection.cancel()
                continuation.resume(with: result)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case let .hostPort(host, port)? = connection.currentPath?.remoteEndpoint {
                        var name = "\(host)"
                        if let zone = name.firstIndex(of: "%") { name = String(name[..<zone]) }
                        if let url = URL(string: "ws://\(name):\(port.rawValue)/pad") { finish(.success(url)); return }
                    }
                    finish(.failure(URLError(.cannotFindHost)))
                case .failed(let error), .waiting(let error):
                    finish(.failure(error))
                default:
                    break
                }
            }
            connection.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { finish(.failure(URLError(.timedOut))) }
        }
    }
}
