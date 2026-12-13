import Foundation
import GameController
import Observation

/// What a controller press means on Texel's own screens (not inside a running game).
enum PadCommand {
    case up, down, left, right
    case confirm, back, menu, favorite, secondary, previousTab, nextTab
}

/// Tracks the connected controller and turns its input into navigation commands.
/// Screens push a handler while they are on top. Menu normally opens the global panel.
@Observable
final class ControllerManager {
    private(set) var portRevision = 0
    private(set) var navigationControllerID: ObjectIdentifier?
    @ObservationIgnored private(set) var playerControllers = [GCController?](repeating: nil, count: 4)

    var navigationUsesSecondarySeat: Bool {
        guard let boundGamepad else { return false }
        return playerControllers.dropFirst().contains { $0?.extendedGamepad === boundGamepad }
    }

    func gameControllers(touchPlayerOne: Bool) -> [GCController?] {
        guard touchPlayerOne else { return playerControllers }
        return [nil] + playerControllers.dropLast()
    }

    /// One connected controller and the player it plays as, for the controller badges.
    struct Seat: Identifiable {
        let player: Int
        let id: ObjectIdentifier
        let name: String
        /// 0...1, nil where the controller doesn't report it.
        let battery: Float?
        let charging: Bool
    }

    /// The connected controllers in player order. Battery is read when this is read.
    var seats: [Seat] {
        _ = portRevision
        return playerControllers.enumerated().compactMap { player, pad in
            guard let pad else { return nil }
            let level = pad.battery.map(\.batteryLevel).flatMap { $0 >= 0 ? $0 : nil }
            return Seat(player: player + 1, id: ObjectIdentifier(pad),
                        name: pad.vendorName ?? "Controller".localized, battery: level,
                        charging: pad.battery?.batteryState == .charging)
        }
    }

    /// Makes the controller `id` Player 1: it trades seats with the current Player 1, and it drives the menus from now on.
    func makePlayerOne(_ id: ObjectIdentifier) {
        guard let from = playerControllers.firstIndex(where: { $0.map(ObjectIdentifier.init) == id }), from != 0 else { return }
        var seats = playerControllers
        seats.swapAt(0, from)
        assign(seats)
        refresh()
    }

    /// Hands Player 1 to the next connected controller (the pause menu's Player 1 row): everyone moves up one
    /// player and Player 1 goes last, so pressing it again keeps going around all of them.
    func passPlayerOne() {
        let connected = playerControllers.compactMap { $0 }
        guard connected.count > 1 else { return }
        let rotated = Array(connected.dropFirst()) + [connected[0]]
        assign(rotated.map { Optional($0) } + Array(repeating: nil, count: playerControllers.count - rotated.count))
        refresh()
    }

    private func assign(_ seats: [GCController?]) {
        playerControllers = seats
        for (seat, pad) in seats.enumerated() {
            pad?.playerIndex = GCControllerPlayerIndex(rawValue: seat) ?? .indexUnset
        }
        portRevision &+= 1
    }

    /// Keep seats stable when another player presses a button or a middle seat disconnects.
    func refreshPlayers(_ connected: [GCController]) {
        let pads = connected.filter { $0.extendedGamepad != nil }
        var seats = playerControllers.map { seat in seat.flatMap { pad in pads.contains(pad) ? pad : nil } }
        for pad in pads where !seats.contains(where: { $0 === pad }) {
            guard let seat = seats.firstIndex(where: { $0 == nil }) else { break }
            seats[seat] = pad
        }
        guard !zip(seats, playerControllers).allSatisfy({ $0 === $1 }) else { return }
        assign(seats)
    }

    private(set) var isConnected = false
    private(set) var hasBothTriggers = false
    private(set) var confirmSymbol = "a.circle"
    private(set) var backSymbol = "b.circle"
    private(set) var shoulderSymbols: (left: String, right: String)?
    /// The controller's own glyphs for Y (favorite) and Menu, for button hints.
    private(set) var favoriteSymbol = "y.circle"
    private(set) var menuSymbol = "line.3.horizontal.circle"
    private(set) var name = ""
    private(set) var battery: Float?

    @ObservationIgnored var onMenu: () -> Void = {}
    /// Called for every command before it is routed, for interface sounds.
    @ObservationIgnored var onCommand: (PadCommand) -> Void = { _ in }
    /// Set while a game is running, so menu navigation commands don't fire underneath it.
    @ObservationIgnored var suppressNavigation = false
    /// Let native fields and system file pickers process keyboard events without app shortcuts.
    @ObservationIgnored var editingNativeInput = false
    /// When set, the player receives the Menu button's press and release itself (tap is Start, hold opens the menu).
    @ObservationIgnored var onRawMenu: ((Bool) -> Void)?
    /// While a home computer game plays, a hardware keyboard's keys (pressed and released) go here first; returning true
    /// keeps the key from the app's own shortcuts. Nil everywhere else.
    @ObservationIgnored var onRawKey: ((GCKeyCode, Bool) -> Bool)?
    /// While set, the next controller button pressed is reported here (Controller buttons: remapping by pressing a
    /// button) and no navigation commands are sent. Buttons already held when it is set are ignored until let go.
    @ObservationIgnored var onCaptureSource: ((PadSource) -> Void)? {
        didSet { captureIgnores = boundGamepad.map { pad in Set(PadSource.allCases.filter { $0.isPressed(on: pad) }) } ?? [] }
    }
    @ObservationIgnored private var captureIgnores: Set<PadSource> = []
    /// While set (Adjust picture), the triggers also send L and R (previous and next tab), as the shoulders do.
    @ObservationIgnored var triggersSendShoulders = false
    @ObservationIgnored var onRewindShortcut: (() -> Void)? {
        didSet { rewindHold?.cancel() }
    }
    @ObservationIgnored private weak var boundMicroPad: GCMicroGamepad?
    @ObservationIgnored private weak var boundGamepad: GCExtendedGamepad?
    @ObservationIgnored private var rewindHold: DispatchWorkItem?
    @ObservationIgnored private var handlers: [(id: String, capturesMenu: Bool, run: (PadCommand) -> Void)] = []
    @ObservationIgnored private var dpadDirection: PadCommand?
    @ObservationIgnored private var stickDirection: PadCommand?
    @ObservationIgnored private var heldDirection: PadCommand?
    @ObservationIgnored private var repeatTimer: Timer?
    /// Screens that give a long press of A its own action (the grid's game options), by handler id. While the top
    /// handler has one, A acts on release: a short press is Confirm, holding it runs the action instead.
    @ObservationIgnored private var confirmHolds: [String: () -> Void] = [:]
    @ObservationIgnored private var confirmHoldWork: DispatchWorkItem?

    init() {
        let center = NotificationCenter.default
        center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        center.addObserver(forName: .GCControllerDidBecomeCurrent, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        center.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { [weak self] _ in self?.bindKeyboard() }
        bindKeyboard()
        refresh()
    }

    // MARK: Handler stack

    func push(_ id: String, capturesMenu: Bool = false, _ run: @escaping (PadCommand) -> Void) {
        handlers.removeAll { $0.id == id }
        handlers.append((id, capturesMenu, run))
    }

    func pop(_ id: String) {
        handlers.removeAll { $0.id == id }
    }

    /// Gives holding A an action while the handler `id` is on top; nil removes it.
    func setConfirmHold(_ id: String, _ action: (() -> Void)?) {
        confirmHolds[id] = action
    }

    /// Entry point for controller buttons and for keyboard keys mapped to the same commands.
    func send(_ command: PadCommand) {
        if onCaptureSource != nil { return }
        if suppressNavigation && command != .menu { return }
        onCommand(command)
        if command == .menu, handlers.last?.capturesMenu != true {
            onMenu()
        } else {
            handlers.last?.run(command)
        }
    }

    // MARK: Controller wiring

    private func refresh() {
        refresh(connected: GCController.controllers())
    }

    func refresh(connected: [GCController]) {
        refreshPlayers(connected)
        // The remaining player can use the menus without changing their in-game port.
        let primary = playerControllers.compactMap { $0 }.first ?? connected.first(where: { $0.microGamepad != nil })
        if navigationControllerID != primary.map(ObjectIdentifier.init) {
            bind(controller: primary)
        }
    }

    func bind(controller pad: GCController?) {
        navigationControllerID = pad.map(ObjectIdentifier.init)
        rewindHold?.cancel()
        rewindHold = nil
        if let old = boundGamepad, old !== pad?.extendedGamepad {
            for button in [old.buttonA, old.buttonB, old.buttonX, old.buttonY, old.buttonMenu,
                           old.leftShoulder, old.rightShoulder, old.leftTrigger, old.rightTrigger] {
                button.pressedChangedHandler = nil
            }
            old.buttonOptions?.pressedChangedHandler = nil
            old.valueChangedHandler = nil
            old.dpad.valueChangedHandler = nil
            old.leftThumbstick.valueChangedHandler = nil
        }
        if let old = boundMicroPad, old !== pad?.microGamepad {
            old.dpad.valueChangedHandler = nil
            for button in [old.buttonA, old.buttonX, old.buttonMenu] { button.pressedChangedHandler = nil }
        }
        boundMicroPad = pad?.microGamepad
        boundGamepad = pad?.extendedGamepad
        shoulderSymbols = boundGamepad.map {
            ($0.leftShoulder.sfSymbolsName ?? "l1.button.roundedbottom.horizontal",
             $0.rightShoulder.sfSymbolsName ?? "r1.button.roundedbottom.horizontal")
        }
        let micro = pad?.microGamepad
        isConnected = pad != nil
        hasBothTriggers = pad?.physicalInputProfile.buttons[GCInputLeftTrigger] != nil
            && pad?.physicalInputProfile.buttons[GCInputRightTrigger] != nil
        name = pad?.vendorName ?? ""
        battery = pad?.battery.map(\.batteryLevel)
        confirmSymbol = (boundGamepad?.buttonA ?? micro?.buttonA)?.sfSymbolsName ?? "a.circle"
        favoriteSymbol = boundGamepad?.buttonY.sfSymbolsName ?? "y.circle"
        menuSymbol = (boundGamepad?.buttonMenu ?? micro?.buttonMenu)?.sfSymbolsName ?? "line.3.horizontal.circle"
        backSymbol = (boundGamepad?.buttonB ?? micro?.buttonX)?.sfSymbolsName
            ?? (boundGamepad == nil && micro != nil ? "x.circle" : "b.circle")
        dpadDirection = nil
        stickDirection = nil
        setHeld(nil)
        guard let gamepad = boundGamepad else {
            if let micro {
                bindDirections(micro.dpad)
                bindConfirm(micro.buttonA)
                bind(micro.buttonX, to: .back)
                bindMenu(micro.buttonMenu)
            }
            return
        }

        bindDirections(gamepad.dpad)
        gamepad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
            self?.stickDirection = Self.direction(x: x, y: y, threshold: 0.6)
            self?.directionChanged()
        }
        bindConfirm(gamepad.buttonA)
        bind(gamepad.buttonB, to: .back)
        bind(gamepad.buttonY, to: .favorite)
        bind(gamepad.buttonX, to: .secondary)
        bind(gamepad.leftShoulder, to: .previousTab)
        bind(gamepad.rightShoulder, to: .nextTab)
        bindMenu(gamepad.buttonMenu)
        gamepad.buttonOptions?.pressedChangedHandler = { [weak self] _, _, pressed in
            guard let self, self.onRawMenu == nil, pressed else { return }
            self.send(.menu)
        }
        let triggersChanged: GCControllerButtonValueChangedHandler = { [weak self, weak gamepad] button, _, pressed in
            guard let self, let gamepad, gamepad === self.boundGamepad else { return }
            if self.triggersSendShoulders, pressed { self.send(button === gamepad.leftTrigger ? .previousTab : .nextTab) }
            self.rewindHold?.cancel()
            self.rewindHold = nil
            guard self.onRewindShortcut != nil, gamepad.leftTrigger.isPressed, gamepad.rightTrigger.isPressed else { return }
            let hold = DispatchWorkItem { [weak self, weak gamepad] in
                guard let gamepad, gamepad.leftTrigger.isPressed, gamepad.rightTrigger.isPressed else { return }
                self?.onRewindShortcut?()
            }
            self.rewindHold = hold
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: hold)
        }
        gamepad.leftTrigger.pressedChangedHandler = triggersChanged
        gamepad.rightTrigger.pressedChangedHandler = triggersChanged
        // Remapping by pressing: only does anything while a screen waits for a press (`onCaptureSource`).
        gamepad.valueChangedHandler = { [weak self] pad, _ in
            guard let self, pad === self.boundGamepad, let capture = self.onCaptureSource else { return }
            let down = Set(PadSource.allCases.filter { $0.isPressed(on: pad) })
            self.captureIgnores.formIntersection(down)
            if let source = PadSource.allCases.first(where: { down.contains($0) && !self.captureIgnores.contains($0) }) {
                self.onCaptureSource = nil
                capture(source)
            }
        }
    }

    private func bindDirections(_ dpad: GCControllerDirectionPad) {
        dpad.valueChangedHandler = { [weak self] _, x, y in
            self?.dpadDirection = Self.direction(x: x, y: y, threshold: 0.5)
            self?.directionChanged()
        }
    }

    private func bindMenu(_ menu: GCControllerButtonInput) {
        menu.pressedChangedHandler = { [weak self] _, _, pressed in
            guard let self, self.onCaptureSource == nil else { return }
            if let raw = self.onRawMenu { raw(pressed) } else if pressed { self.send(.menu) }
        }
    }

    /// A hardware keyboard drives the same commands as a controller: arrows, Return, Escape, M, F and the bracket keys.
    private func bindKeyboard() {
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { [weak self] _, _, key, pressed in
            guard self?.editingNativeInput == false else { return }
            if let raw = self?.onRawKey, raw(key, pressed) { return }
            guard pressed else { return }
            let command: PadCommand? = switch key {
            case .upArrow: .up
            case .downArrow: .down
            case .leftArrow: .left
            case .rightArrow: .right
            case .returnOrEnter, .spacebar: .confirm
            case .escape: .back
            case .keyM: .menu
            case .keyF: .favorite
            case .openBracket: .previousTab
            case .closeBracket: .nextTab
            default: nil
            }
            if let command { self?.send(command) }
        }
    }

    private func bind(_ button: GCControllerButtonInput, to command: PadCommand) {
        button.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { self?.send(command) }
        }
    }

    /// A: Confirm on press, or, where the top screen gives holding A an action (`setConfirmHold`), Confirm on a short
    /// press's release and the action after half a second held.
    private func bindConfirm(_ button: GCControllerButtonInput) {
        button.pressedChangedHandler = { [weak self] _, _, pressed in
            self?.confirmChanged(pressed)
        }
    }

    private func confirmChanged(_ pressed: Bool) {
        let hold = handlers.last.flatMap { confirmHolds[$0.id] }
        guard let hold, !suppressNavigation else {
            confirmHoldWork?.cancel()
            confirmHoldWork = nil
            if pressed { send(.confirm) }
            return
        }
        if pressed {
            confirmHoldWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.confirmHoldWork = nil
                self.onCommand(.confirm)
                hold()
            }
            confirmHoldWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
        } else if let work = confirmHoldWork, !work.isCancelled {
            // Let go before the hold: an ordinary press.
            work.cancel()
            confirmHoldWork = nil
            send(.confirm)
        }
    }

    private static func direction(x: Float, y: Float, threshold: Float) -> PadCommand? {
        guard max(abs(x), abs(y)) >= threshold else { return nil }
        if abs(x) > abs(y) { return x > 0 ? .right : .left }
        return y > 0 ? .up : .down
    }

    private func directionChanged() {
        setHeld(dpadDirection ?? stickDirection)
    }

    /// Fires once on press, then repeats after a short hold so long lists scroll.
    private func setHeld(_ direction: PadCommand?) {
        guard direction != heldDirection else { return }
        heldDirection = direction
        repeatTimer?.invalidate()
        repeatTimer = nil
        guard let direction else { return }
        send(direction)
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { [weak self] _ in
            self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.11, repeats: true) { [weak self] _ in
                guard let self, let held = self.heldDirection else { return }
                self.send(held)
            }
        }
    }
}
