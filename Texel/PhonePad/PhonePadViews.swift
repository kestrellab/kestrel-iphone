import AVFoundation
import SwiftUI
import VisionKit

/// Settings › Phone controllers. Use this phone as a controller for Kestrel Lab on a PC or on a friend's phone (pick
/// it on the network, or scan its QR code, or type its address, then enter the code it shows), or let other phones
/// join this one as players 2 to 4.
struct PhonePadSetupView: View {
    private var client: PhonePadClient { PhonePadClient.shared }
    private var host: PhonePadHost { PhonePadHost.shared }
    @State private var codeFor: PhonePadClient.PC?
    @State private var code = ""
    @State private var showScanner = false
    @State private var showAddress = false
    @State private var address = ""
    @State private var addressCode = ""
    @State private var showPad = false
    @State private var cameraOff = false

    var body: some View {
        Form {
            Section {
                Label {
                    Text("Play on a PC or another phone with this phone as the controller. On the PC, turn on Phones as controllers in Kestrel Lab's settings; on another iPhone, turn on Let other phones join on this same page. Then pick it here and type the code it shows.")
                } icon: {
                    Image(systemName: "gamecontroller")
                }
                .font(.callout)
            }
            Section {
                if client.pcs.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Looking for Kestrel Lab on your network…").foregroundStyle(.secondary)
                    }
                }
                ForEach(client.pcs) { pc in
                    Button {
                        code = ""
                        codeFor = pc
                    } label: {
                        Label(pc.name, systemImage: pc.isPhone ? "iphone" : "display")
                    }
                }
            } header: {
                Text("Use this phone as a controller")
            }
            Section {
                if DataScannerViewController.isSupported {
                    Button { scan() } label: { Label("Scan its QR code", systemImage: "qrcode.viewfinder") }
                }
                Button { showAddress = true } label: { Label("Type its address", systemImage: "keyboard") }
            } footer: {
                Text("Both need to be on the same Wi-Fi. While connected, the phone works as one more controller with its own player number.")
            }
            if case let .failed(reason) = client.state {
                Section {
                    Label(reason, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            hostSection
        }
        .navigationTitle("Phone controllers")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { client.startBrowsing() }
        .onDisappear { client.stopBrowsing() }
        .alert("Enter the code", isPresented: Binding(get: { codeFor != nil }, set: { if !$0 { codeFor = nil } })) {
            TextField("6-digit code", text: $code).keyboardType(.numberPad)
            Button("Connect") {
                if let pc = codeFor { client.connect(to: pc, code: code.filter(\.isNumber)) }
                codeFor = nil
            }
            Button("Cancel", role: .cancel) { codeFor = nil }
        } message: {
            Text("Type the 6-digit code shown on \(codeFor?.name ?? "the other device").")
        }
        .alert("Address", isPresented: $showAddress) {
            TextField("192.168.1.20", text: $address).keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
            TextField("6-digit code", text: $addressCode).keyboardType(.numberPad)
            Button("Connect") { client.connect(address: address, code: addressCode.filter(\.isNumber)) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The address and code shown with the QR code.")
        }
        .sheet(isPresented: $showScanner) {
            QRScanner { text in
                showScanner = false
                client.connect(address: text)
            }
            .ignoresSafeArea()
        }
        .onChange(of: client.state) { _, state in
            if state == .connecting || state == .connected { showPad = true }
        }
        .fullScreenCover(isPresented: $showPad) { Group { PhonePadView() }.texelEnvironment() }
        .alert("Camera access is off", isPresented: $cameraOff) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Turn on the camera for Kestrel Lab in the Settings app, or type the address instead.")
        }
    }

    /// The scanner starts only once the camera is allowed, so that is asked first.
    private func scan() {
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) { showScanner = true } else { cameraOff = true }
        }
    }
}

extension PhonePadSetupView {
    /// Let other phones join: this phone shows a code, and a friend's phone joins as the next free player.
    @ViewBuilder
    var hostSection: some View {
        Section {
            Toggle(isOn: Binding(get: { host.isOn }, set: { host.setOn($0) })) {
                Label("Let other phones join", systemImage: "person.2")
            }
            .accessibilityIdentifier("phonePad.host")
            if host.isOn {
                VStack(spacing: 6) {
                    Text("Code").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(host.code.chunked)
                        .font(Theme.mono(34, weight: .heavy))
                        .tracking(4)
                        .foregroundStyle(Theme.brand)
                        .textSelection(.enabled)
                    Text("On the other phone: Settings › Phone controllers, pick \(host.name), type this code.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                ForEach(host.guests) { guest in
                    HStack {
                        Label(guest.name, systemImage: "iphone")
                        Spacer()
                        Text(guest.port.map { "Player \($0 + 1)" } ?? "Waiting for a game")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Button(role: .destructive) { host.remove(guest) } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(guest.name)")
                    }
                }
            }
            if let problem = host.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        } header: {
            Text("Let other phones join this phone")
        } footer: {
            Text("A friend without a controller can play with their phone: it shows the game's touch controls and plays as the next free player, after any controllers. Up to three phones; it stays on until you turn it off. Switch games take controllers only.")
        }
    }
}

private extension String {
    /// "123456" as "123 456".
    var chunked: String { count == 6 ? String(prefix(3)) + " " + String(suffix(3)) : self }
}

/// The camera, reading the first QR code it sees.
private struct QRScanner: UIViewControllerRepresentable {
    let found: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        // It can only start once it is on screen.
        let coordinator = context.coordinator
        Task { @MainActor [weak scanner] in
            for _ in 0..<30 {
                guard let scanner, !coordinator.done, !scanner.isScanning else { return }
                try? scanner.startScanning()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(found: found) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        fileprivate var done = false
        init(found: @escaping (String) -> Void) { self.found = found }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case let .barcode(code) in items {
                guard !done, let text = code.payloadStringValue, text.contains("k=") else { continue }
                done = true
                scanner.stopScanning()
                found(text)
            }
        }
    }
}

// MARK: - The controller

/// The phone as a controller: two sticks, a D-pad, four face buttons labelled for the console the PC is playing,
/// shoulders, triggers, Select, Start and the Kestrel button (the PC's pause menu). Made for the phone held sideways.
struct PhonePadView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SkinStore.self) private var skins
    @Environment(TouchLayoutStore.self) private var touchLayouts
    private var client: PhonePadClient { PhonePadClient.shared }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                AuroraBackground(intensity: 0.55)
                if let system = client.system, client.state == .connected {
                    consoleControls(system, size: geo.size)
                } else if geo.size.width < geo.size.height {
                    turnSideways
                } else {
                    pad(geo.size)
                }
                if client.state == .connecting { connecting }
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onChange(of: client.state) { _, state in
            if case .failed = state { dismiss() }
            if state == .idle { dismiss() }
        }
    }

    /// The PC is playing a game: the same touch controls that console gets when its game plays on this phone (the
    /// chosen skin, overlay and button layout), with a card about the PC where the game picture would be.
    private func consoleControls(_ system: GameSystem, size: CGSize) -> some View {
        let overlay = skins.display(for: system) == .overlay
        return BuiltInPlayArea(size: size, system: system, style: skins.builtIn(for: system), input: client.touchInput,
                               showsPad: true, overlayOpacity: overlay ? skins.opacity(for: system) : nil,
                               layout: touchLayouts.layout(for: system, overlay: overlay),
                               menu: { client.tapGuide() }) { screen in
            pcScreen(system).frame(width: screen.width, height: screen.height)
        }
        .id(system)
    }

    /// Where the game picture would be: which PC, which player, the console, Motion and Disconnect.
    private func pcScreen(_ system: GameSystem) -> some View {
        VStack(spacing: 10) {
            TexelMark().frame(width: 40, height: 40)
            Text("Playing on \(client.pcName)").font(Theme.display(17)).lineLimit(1)
            Text(system.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            header
            if system == .wii {
                Button {
                    client.recenterAim()
                } label: {
                    Label("Point at the middle, then tap to recenter", systemImage: "scope")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(Theme.v)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.25))
    }

    private var connecting: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large).tint(.white)
            Text("Connecting to \(client.pcName)…").font(Theme.display(17))
            Button("Cancel") { client.disconnect() }.buttonStyle(.bordered)
        }
        .padding(28)
        .glassCard(cornerRadius: 24)
    }

    private var turnSideways: some View {
        VStack(spacing: 14) {
            Image(systemName: "rectangle.landscape.rotate").font(.system(size: 54, weight: .light))
            Text("Turn your phone sideways").font(Theme.display(20))
            Button("Disconnect", role: .destructive) { client.disconnect() }.buttonStyle(.bordered)
        }
    }

    private func pad(_ size: CGSize) -> some View {
        let unit = min(size.height / 5.2, size.width / 11)
        return ZStack {
            // Shoulders and triggers along the top corners.
            VStack {
                HStack(alignment: .top) {
                    VStack(spacing: 8) {
                        PadTrigger(label: "ZL", right: false, width: unit * 1.7)
                        PadKey(label: .text("L"), bit: .lb, size: CGSize(width: unit * 1.7, height: unit * 0.7), capsule: true)
                    }
                    Spacer()
                    header
                    Spacer()
                    VStack(spacing: 8) {
                        PadTrigger(label: "ZR", right: true, width: unit * 1.7)
                        PadKey(label: .text("R"), bit: .rb, size: CGSize(width: unit * 1.7, height: unit * 0.7), capsule: true)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)

            // Left: stick above the D-pad. Right: face buttons above the stick. Middle: Select, Kestrel, Start.
            HStack(alignment: .center) {
                VStack(spacing: unit * 0.35) {
                    PadStick(right: false, radius: unit * 0.95)
                    PadDirections(size: unit * 2.1)
                }
                Spacer()
                VStack(spacing: unit * 0.5) {
                    HStack(spacing: unit * 0.5) {
                        PadKey(label: .symbol("minus"), bit: .back, size: CGSize(width: unit * 0.75, height: unit * 0.75))
                        Button { client.set(.guide, true); DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { client.set(.guide, false) } } label: {
                            TexelMark().frame(width: unit * 0.8, height: unit * 0.8)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Pause menu")
                        PadKey(label: .symbol("plus"), bit: .start, size: CGSize(width: unit * 0.75, height: unit * 0.75))
                    }
                    HStack(spacing: unit * 0.4) {
                        PadKey(label: .text("L3"), bit: .l3, size: CGSize(width: unit * 0.7, height: unit * 0.7))
                        PadKey(label: .text("R3"), bit: .r3, size: CGSize(width: unit * 0.7, height: unit * 0.7))
                    }
                }
                .padding(.top, unit * 0.8)
                Spacer()
                VStack(spacing: unit * 0.35) {
                    PadFaceButtons(system: client.system, size: unit * 2.3)
                    PadStick(right: true, radius: unit * 0.95)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, unit * 0.9)
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if client.player > 0 {
                    Text("P\(client.player)")
                        .font(Theme.mono(13, weight: .heavy))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 7).frame(height: 22)
                        .background(Self.playerColor(client.player), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                Text(client.pcName).font(.subheadline.weight(.semibold)).lineLimit(1)
                Button { client.disconnect() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Disconnect")
            }
            Toggle(isOn: Binding(get: { client.sendsMotion }, set: { client.sendsMotion = $0 })) {
                Label("Motion", systemImage: "gyroscope").font(.caption.weight(.semibold))
            }
            .toggleStyle(.button)
            .buttonStyle(.bordered)
            .controlSize(.mini)
            if let system = client.system {
                Text(system.name).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }

    static func playerColor(_ player: Int) -> Color {
        [Color(hex: 0x4F8CFF), Color(hex: 0xFF5C5C), Color(hex: 0x3DDC84), Color(hex: 0xFFC43D)][max(0, player - 1) % 4]
    }
}

// MARK: - Pieces

private enum PadLabel {
    case text(String)
    case symbol(String)
}

/// One button: lights up and taps lightly under the finger. Each button tracks its own touch, so several can be
/// held at once.
private struct PadKey: View {
    let label: PadLabel
    let bit: PhonePadClient.Bit
    var size: CGSize
    var capsule = false
    var tint: Color? = nil
    @State private var down = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: capsule ? size.height / 2 : size.width / 2, style: .continuous)
        Group {
            switch label {
            case .text(let text): Text(text).font(.system(size: size.height * 0.36, weight: .heavy, design: .rounded))
            case .symbol(let name): Image(systemName: name).font(.system(size: size.height * 0.36, weight: .heavy))
            }
        }
        .foregroundStyle(tint ?? .white)
        .frame(width: size.width, height: size.height)
        .background {
            if down { shape.fill(Theme.brand) } else { shape.fill(.white.opacity(0.1)) }
        }
        .overlay { shape.strokeBorder(.white.opacity(down ? 0.5 : 0.18), lineWidth: 1) }
        .shadow(color: Theme.u.opacity(down ? 0.6 : 0), radius: 10)
        .scaleEffect(down ? 0.94 : 1)
        .contentShape(shape)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !down else { return }
                down = true
                PhonePadClient.shared.set(bit, true)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            .onEnded { _ in
                down = false
                PhonePadClient.shared.set(bit, false)
            })
        .animation(.easeOut(duration: 0.08), value: down)
    }
}

/// ZL and ZR: pressed is a fully pulled trigger.
private struct PadTrigger: View {
    let label: String
    let right: Bool
    let width: CGFloat
    @State private var down = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Text(label)
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .frame(width: width, height: 40)
            .background { if down { shape.fill(Theme.brand) } else { shape.fill(.white.opacity(0.1)) } }
            .overlay { shape.strokeBorder(.white.opacity(down ? 0.5 : 0.18), lineWidth: 1) }
            .contentShape(shape)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !down else { return }
                    down = true
                    PhonePadClient.shared.setTrigger(right: right, pressed: true)
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
                .onEnded { _ in
                    down = false
                    PhonePadClient.shared.setTrigger(right: right, pressed: false)
                })
    }
}

/// The four face buttons in a diamond, labelled the way the console in play labels them; they are sent by position
/// (bottom A, right B, left X, top Y).
private struct PadFaceButtons: View {
    let system: GameSystem?
    let size: CGFloat

    private enum Family { case nintendo, playstation, other }

    private var family: Family {
        switch system {
        case .nes, .snes, .n64, .gb, .gbc, .gba, .nds, .n3ds, .gamecube, .wii, .wiiu, .nintendoSwitch, .virtualBoy: .nintendo
        case .ps1, .ps2, .psp, .vita: .playstation
        default: .other
        }
    }

    /// Bottom, right, left, top.
    private var labels: [PadLabel] {
        switch family {
        case .nintendo: [.text("B"), .text("A"), .text("Y"), .text("X")]
        case .playstation: [.symbol("xmark"), .symbol("circle"), .symbol("square"), .symbol("triangle")]
        case .other: [.text("A"), .text("B"), .text("X"), .text("Y")]
        }
    }

    var body: some View {
        let key = CGSize(width: size * 0.38, height: size * 0.38)
        let reach = size * 0.31
        ZStack {
            PadKey(label: labels[0], bit: .a, size: key).offset(y: reach)
            PadKey(label: labels[1], bit: .b, size: key).offset(x: reach)
            PadKey(label: labels[2], bit: .x, size: key).offset(x: -reach)
            PadKey(label: labels[3], bit: .y, size: key).offset(y: -reach)
        }
        .frame(width: size, height: size)
    }
}

/// An eight-way D-pad: one touch, read by where the finger is from the middle.
private struct PadDirections: View {
    let size: CGFloat
    @State private var held: Set<PhonePadClient.Bit> = []

    var body: some View {
        let arm = size * 0.34
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.1)).frame(width: arm, height: size)
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.1)).frame(width: size, height: arm)
            ForEach([(PhonePadClient.Bit.up, "chevron.up", CGSize(width: 0, height: -size * 0.33)),
                     (.down, "chevron.down", CGSize(width: 0, height: size * 0.33)),
                     (.left, "chevron.left", CGSize(width: -size * 0.33, height: 0)),
                     (.right, "chevron.right", CGSize(width: size * 0.33, height: 0))], id: \.0) { bit, symbol, offset in
                Image(systemName: symbol)
                    .font(.system(size: size * 0.12, weight: .heavy))
                    .foregroundStyle(held.contains(bit) ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(.white.opacity(0.8)))
                    .offset(offset)
            }
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in update(value.location) }
            .onEnded { _ in update(nil) })
        .accessibilityLabel("Directions")
    }

    private func update(_ point: CGPoint?) {
        var next: Set<PhonePadClient.Bit> = []
        if let point {
            let dx = point.x - size / 2, dy = point.y - size / 2
            if hypot(dx, dy) > size * 0.1 {
                let angle = atan2(dy, dx) * 180 / .pi   // 0 is right, 90 down
                if angle > -67.5 && angle < 67.5 { next.insert(.right) }
                if angle > 112.5 || angle < -112.5 { next.insert(.left) }
                if angle > 22.5 && angle < 157.5 { next.insert(.down) }
                if angle < -22.5 && angle > -157.5 { next.insert(.up) }
            }
        }
        guard next != held else { return }
        if !next.subtracting(held).isEmpty { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        for bit in held.subtracting(next) { PhonePadClient.shared.set(bit, false) }
        for bit in next.subtracting(held) { PhonePadClient.shared.set(bit, true) }
        held = next
    }
}

/// A thumbstick: the knob follows the finger within its ring and springs back on release.
private struct PadStick: View {
    let right: Bool
    let radius: CGFloat
    @State private var knob: CGSize = .zero

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.07))
                .overlay { Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1) }
                .frame(width: radius * 2, height: radius * 2)
            Circle()
                .fill(knob == .zero ? AnyShapeStyle(.white.opacity(0.22)) : AnyShapeStyle(Theme.brand))
                .overlay { Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1) }
                .frame(width: radius * 0.95, height: radius * 0.95)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                .offset(knob)
        }
        .frame(width: radius * 2, height: radius * 2)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                var dx = value.location.x - radius, dy = value.location.y - radius
                let length = hypot(dx, dy)
                if length > radius { dx *= radius / length; dy *= radius / length }
                knob = CGSize(width: dx, height: dy)
                PhonePadClient.shared.setStick(right: right, x: dx / radius, y: dy / radius)
            }
            .onEnded { _ in
                withAnimation(.spring(response: 0.18, dampingFraction: 0.6)) { knob = .zero }
                PhonePadClient.shared.setStick(right: right, x: 0, y: 0)
            })
        .accessibilityLabel(right ? "Right stick" : "Left stick")
    }
}
