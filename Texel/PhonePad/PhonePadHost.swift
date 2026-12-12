import Foundation
import GameController
import Network
import UIKit

/// The buttons and sticks of each phone that joined as a controller, by player port, for the emulation thread.
/// Written on the main thread, read once a frame by `EmulatorSession.pollPlayers`.
final class RemotePads: @unchecked Sendable {
    static let shared = RemotePads()

    struct Pad {
        /// Libretro joypad bits (`RetroPad.bit`).
        var bits: UInt32 = 0
        /// Left x, left y, right x, right y, -1...1, y positive down.
        var sticks = SIMD4<Float>(repeating: 0)
        /// Where the phone points (Wii), 0...1 across the picture from its top left; nil while it isn't aiming.
        var aim: SIMD2<Float>?
        /// The phone's motion in its own axes: rotation in radians a second, acceleration with gravity in g.
        var gyro: SIMD3<Float>?
        var accel = SIMD3<Float>(repeating: 0)
    }

    private let lock = NSLock()
    private var pads: [Int: Pad] = [:]

    func set(_ port: Int, _ pad: Pad?) { lock.withLock { pads[port] = pad } }
    /// Changes part of a port's pad (buttons, aim or motion), if a phone plays on it.
    func update(_ port: Int, _ change: (inout Pad) -> Void) {
        lock.withLock {
            guard var pad = pads[port] else { return }
            change(&pad)
            pads[port] = pad
        }
    }
    func pad(_ port: Int) -> Pad? { lock.withLock { pads[port] } }
    func removeAll() { lock.withLock { pads.removeAll() } }
}

/// Settings › Phone controllers › Let other phones join: this phone takes other phones as controllers, the way
/// Kestrel Lab on a PC does (same protocol, `PhonePadClient` on the other phone). A friend without a controller
/// joins with their phone and plays as player 2, 3 or 4 on the console's own touch controls.
///
/// The phone advertises `_kestrelpad._tcp` under its name, takes WebSocket connections, and checks the 6-digit
/// code shown on this phone. Each joined phone gets the first player port no real controller holds.
@MainActor @Observable
final class PhonePadHost {
    static let shared = PhonePadHost()

    struct Guest: Identifiable {
        let id = UUID()
        var name: String
        /// The player port (0-based) it plays on in the game running now; nil in the menus or with no free port.
        var port: Int?
        fileprivate let connection: NWConnection
        fileprivate var lastHeard = Date()
    }

    private(set) var isOn = false
    private(set) var code = ""
    private(set) var guests: [Guest] = []
    /// Bumped when a phone joins or leaves, so the game screen gives out ports again.
    private(set) var revision = 0
    private(set) var problem: String?

    /// The console being played here and how many ports it has; nil in the menus.
    private var system: GameSystem?
    private var freePorts: [Int] = []

    private var listener: NWListener?
    private var watchdog: Timer?

    private init() {}

    var name: String { UIDevice.current.name }

    /// A random id this install advertises, so its own browser can leave it out (phone names are often all
    /// "iPhone").
    nonisolated static let deviceID: String = {
        let key = "phonePad.deviceID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()

    // MARK: On and off

    func setOn(_ on: Bool) {
        on ? start() : stop()
    }

    private func start() {
        guard listener == nil else { return }
        code = String(format: "%06d", Int.random(in: 0...999_999))
        problem = nil
        let parameters = NWParameters.tcp
        let websocket = NWProtocolWebSocket.Options()
        websocket.autoReplyPing = true
        parameters.defaultProtocolStack.applicationProtocols.insert(websocket, at: 0)
        // Phones next to each other connect directly, with no Wi-Fi network around (Apple's peer-to-peer Wi-Fi).
        parameters.includePeerToPeer = true
        do {
            // The PC's port when it's free; any port otherwise (Bonjour tells the other phone which).
            let preferred = try? NWListener(using: parameters, on: 47820)
            let listener = try preferred ?? NWListener(using: parameters)
            listener.service = NWListener.Service(name: name, type: "_kestrelpad._tcp",
                                                  txtRecord: NWTXTRecord(["v": "1", "id": Self.deviceID]))
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed = state {
                    Task { @MainActor in
                        self?.stop()
                        self?.problem = "Couldn't open this phone to other phones. Check Local Network access for Kestrel Lab in Settings › Privacy."
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
            isOn = true
            watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                Task { @MainActor in PhonePadHost.shared.dropSilent() }
            }
            stand = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { _ in
                Task { @MainActor in PhonePadHost.shared.updateStandIns() }
            }
        } catch {
            problem = "Couldn't open this phone to other phones."
        }
    }

    private func stop() {
        for guest in guests { send(#"{"t":"bye"}"#, to: guest.connection); guest.connection.cancel() }
        guests = []
        listener?.cancel()
        listener = nil
        watchdog?.invalidate()
        watchdog = nil
        stand?.invalidate()
        stand = nil
        standIns.removeAll()
        isOn = false
        RemotePads.shared.removeAll()
        revision += 1
    }

    func remove(_ guest: Guest) {
        send(#"{"t":"bye"}"#, to: guest.connection)
        drop(guest.id)
    }

    // MARK: Players

    /// The game screen, whenever its controllers change or a phone joins or leaves: which ports no real controller
    /// holds. Phones take them in the order they joined. Returns the ports given to phones.
    @discardableResult
    func assign(system: GameSystem?, freePorts: [Int]) -> [Int] {
        self.system = system
        self.freePorts = freePorts
        RemotePads.shared.removeAll()
        var taken: [Int] = []
        for index in guests.indices {
            let port = index < freePorts.count ? freePorts[index] : nil
            guests[index].port = port
            if let port {
                taken.append(port)
                RemotePads.shared.set(port, RemotePads.Pad())
            }
            welcome(guests[index])
        }
        for port in standIns.keys where !taken.contains(port) { standIns[port] = nil }
        return taken
    }

    /// The game ended: back to the menus.
    func leaveGame() {
        assign(system: nil, freePorts: [])
    }

    // MARK: Connections

    private func accept(_ connection: NWConnection) {
        guard isOn else { connection.cancel(); return }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                Task { @MainActor in self?.connectionEnded(connection) }
            default:
                break
            }
        }
        connection.start(queue: .main)
        receive(on: connection, joined: nil)
    }

    private func receive(on connection: NWConnection, joined: UUID?) {
        connection.receiveMessage { [weak self] data, _, _, error in
            Task { @MainActor in
                guard let self else { return }
                if error != nil { self.connectionEnded(connection); return }
                var id = joined
                if let data, let text = String(data: data, encoding: .utf8) {
                    id = self.handle(text, from: connection, joined: joined)
                }
                if connection.state == .ready || connection.state == .preparing {
                    self.receive(on: connection, joined: id)
                }
            }
        }
    }

    /// Returns the guest the connection now belongs to.
    private func handle(_ text: String, from connection: NWConnection, joined: UUID?) -> UUID? {
        guard let data = text.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kind = message["t"] as? String else { return joined }
        if let joined, let index = guests.firstIndex(where: { $0.id == joined }) {
            guests[index].lastHeard = Date()
            switch kind {
            case "pad":
                if let port = guests[index].port {
                    let next = Self.pad(from: message)
                    RemotePads.shared.update(port) { $0.bits = next.bits; $0.sticks = next.sticks }
                }
            case "aim":
                if let port = guests[index].port {
                    let x = (message["x"] as? Double).map(Float.init), y = (message["y"] as? Double).map(Float.init)
                    RemotePads.shared.update(port) { $0.aim = x.flatMap { x in y.map { SIMD2(x, $0) } } }
                }
            case "motion":
                if let port = guests[index].port, let g = message["g"] as? [Double], let a = message["a"] as? [Double],
                   g.count == 3, a.count == 3 {
                    let radians = Float.pi / 180
                    RemotePads.shared.update(port) {
                        $0.gyro = SIMD3(Float(g[0]), Float(g[1]), Float(g[2])) * radians
                        $0.accel = SIMD3(Float(a[0]), Float(a[1]), Float(a[2]))
                    }
                }
            case "bye":
                drop(joined)
                return nil
            default:
                break
            }
            return joined
        }
        guard kind == "hello" else { return nil }
        if (message["k"] as? String) != code {
            send(#"{"t":"denied","why":"code"}"#, to: connection)
            connection.cancel()
            return nil
        }
        // Up to three phones: the players after this phone's own.
        if guests.count >= 3 {
            send(#"{"t":"denied","why":"full"}"#, to: connection)
            connection.cancel()
            return nil
        }
        let guest = Guest(name: (message["name"] as? String) ?? "Phone", port: nil, connection: connection)
        guests.append(guest)
        revision += 1
        // The game screen hands out ports on the revision change; in the menus, welcome now.
        if system == nil { welcome(guest) }
        return guest.id
    }

    /// The other phone's positional buttons (SDL order) back to libretro's: bottom face B, right A, left Y, top X.
    private static let fromPositional: [(Int, RetroPad)] = [
        (0, .b), (1, .a), (2, .y), (3, .x), (4, .select), (6, .start), (7, .l3), (8, .r3),
        (9, .l), (10, .r), (11, .up), (12, .down), (13, .left), (14, .right),
    ]

    private static func pad(from message: [String: Any]) -> RemotePads.Pad {
        let buttons = (message["b"] as? Int) ?? 0
        var bits: UInt32 = 0
        for (position, pad) in fromPositional where buttons & (1 << position) != 0 { bits |= pad.bit }
        if ((message["lt"] as? Int) ?? 0) > 16000 { bits |= RetroPad.l2.bit }
        if ((message["rt"] as? Int) ?? 0) > 16000 { bits |= RetroPad.r2.bit }
        func axis(_ key: String) -> Float { Float((message[key] as? Int) ?? 0) / 32767 }
        return RemotePads.Pad(bits: bits, sticks: SIMD4(axis("lx"), axis("ly"), axis("rx"), axis("ry")))
    }

    private func welcome(_ guest: Guest) {
        let player = guest.port.map { "\($0 + 1)" } ?? "0"
        let console = guest.port != nil ? system.map { "\"\($0.rawValue)\"" } ?? "null" : "null"
        send(#"{"t":"welcome","player":\#(player),"system":\#(console)}"#, to: guest.connection)
    }

    private func send(_ text: String, to connection: NWConnection) {
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "pad", metadata: [metadata])
        connection.send(content: Data(text.utf8), contentContext: context, isComplete: true, completion: .idempotent)
    }

    private func connectionEnded(_ connection: NWConnection) {
        if let guest = guests.first(where: { $0.connection === connection }) { drop(guest.id) }
    }

    private func drop(_ id: UUID) {
        guard let index = guests.firstIndex(where: { $0.id == id }) else { return }
        let guest = guests.remove(at: index)
        if let port = guest.port { RemotePads.shared.set(port, nil) }
        guest.connection.cancel()
        revision += 1
    }

    // MARK: Stand-in controllers (Wii U)

    /// Cemu takes Apple game controllers, not button bits: a joined phone plays a Wii U game through a software
    /// controller (`GCController.withExtendedGamepad`) whose buttons are set from the phone 60 times a second.
    private var standIns: [Int: GCController] = [:]
    private var stand: Timer?

    /// The stand-in controller for a port a phone plays on.
    func standIn(port: Int) -> GCController {
        if let controller = standIns[port] { return controller }
        let controller = GCController.withExtendedGamepad()
        standIns[port] = controller
        return controller
    }

    private func updateStandIns() {
        for (port, controller) in standIns {
            guard let gamepad = controller.extendedGamepad else { continue }
            let pad = RemotePads.shared.pad(port) ?? RemotePads.Pad()
            func press(_ button: GCControllerButtonInput?, _ key: RetroPad) {
                let value: Float = pad.bits & key.bit != 0 ? 1 : 0
                if button?.value != value { button?.setValue(value) }
            }
            // Positions as on a real controller: libretro B is the bottom face button (GameController's A).
            press(gamepad.buttonA, .b)
            press(gamepad.buttonB, .a)
            press(gamepad.buttonX, .y)
            press(gamepad.buttonY, .x)
            press(gamepad.leftShoulder, .l)
            press(gamepad.rightShoulder, .r)
            press(gamepad.leftTrigger, .l2)
            press(gamepad.rightTrigger, .r2)
            press(gamepad.buttonMenu, .start)
            press(gamepad.buttonOptions, .select)
            press(gamepad.leftThumbstickButton, .l3)
            press(gamepad.rightThumbstickButton, .r3)
            let dx: Float = (pad.bits & RetroPad.right.bit != 0 ? 1 : 0) - (pad.bits & RetroPad.left.bit != 0 ? 1 : 0)
            let dy: Float = (pad.bits & RetroPad.up.bit != 0 ? 1 : 0) - (pad.bits & RetroPad.down.bit != 0 ? 1 : 0)
            gamepad.dpad.setValueForXAxis(dx, yAxis: dy)
            // GameController's sticks are y up.
            gamepad.leftThumbstick.setValueForXAxis(pad.sticks[0], yAxis: -pad.sticks[1])
            gamepad.rightThumbstick.setValueForXAxis(pad.sticks[2], yAxis: -pad.sticks[3])
        }
    }

    /// A phone silent for 3 seconds has gone (its keep-alive comes every 200 ms).
    private func dropSilent() {
        let now = Date()
        for guest in guests where now.timeIntervalSince(guest.lastHeard) > 3 { drop(guest.id) }
    }
}
