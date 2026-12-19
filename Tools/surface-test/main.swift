// Which view gets a game's frames when the player's layout changes: the app's rule (PictureSurfaceView) next to the old one,
// where the last view updated won. The layouts change as PlayerView's do. Run by Tools/test_picture_surface.sh.
import SwiftUI
import UIKit

@Observable final class Model {
    let claims: Bool
    @ObservationIgnored var computer: Int?
    @ObservationIgnored weak var layer: CALayer?
    @ObservationIgnored weak var keyboardView: UIView?
    @ObservationIgnored weak var padView: UIView?
    @ObservationIgnored var order: [String] = []
    var phase = 0
    var keyboard = true
    var size = CGSize(width: 240, height: 160)
    init(claims: Bool) { self.claims = claims }

    func start() {
        computer = 1
        phase = 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.size = CGSize(width: 560, height: 384) }
    }
    /// The frames reach the view that is showing.
    var reaches: Bool {
        let wanted = keyboard ? keyboardView : padView
        return wanted?.window != nil && layer != nil && layer === wanted?.layer
    }
}

struct Surface: UIViewRepresentable {
    let model: Model
    let name: String
    let size: CGSize
    func makeUIView(context: Context) -> PictureSurfaceView { PictureSurfaceView() }
    func updateUIView(_ view: PictureSurfaceView, context: Context) {
        model.order.append(name)
        if name == "keyboard" { model.keyboardView = view } else { model.padView = view }
        guard model.claims else { model.layer = view.layer; return }
        let claim = { [weak view, weak model] in
            guard let view, let model, view.takesOver(from: model.layer, as: .main) else { return }
            model.layer = view.layer
        }
        view.cameOnScreen = claim
        claim()
    }
}

struct Area<Picture: View>: View {
    let name: String
    @ViewBuilder let picture: (CGSize) -> Picture
    var body: some View { VStack { picture(CGSize(width: 200, height: 150)); Text(name) } }
}

struct Player: View {
    @State var model: Model
    var body: some View {
        ZStack {
            Color.black
            GeometryReader { _ in
                ZStack {
                    if model.keyboard, model.computer != nil {
                        Area(name: "keyboard") { picture($0, "keyboard") }
                    } else {
                        Area(name: "pad") { picture($0, "pad") }
                    }
                    Text("\(model.phase)")
                }
            }
        }
        .onAppear { model.start() }
    }
    func picture(_ space: CGSize, _ name: String) -> some View {
        Surface(model: model, name: name, size: model.size).frame(width: space.width, height: model.size.height / 4)
    }
}

final class App: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool { true }
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = Scene.self
        return configuration
    }
}

final class Scene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        let window = UIWindow(windowScene: scene as! UIWindowScene)
        window.rootViewController = UIViewController()
        window.makeKeyAndVisible()
        self.window = window
        Task { @MainActor in await run(window.rootViewController!) }
    }

    @MainActor func run(_ root: UIViewController) async {
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        var failed = 0
        for claims in [false, true] {
            for animated in [false, true] {
                let model = Model(claims: claims)
                let cover = UIHostingController(rootView: Player(model: model))
                cover.modalPresentationStyle = .fullScreen
                root.present(cover, animated: animated)
                func report(_ step: String) {
                    print("\(claims ? "new" : "old") rule, \(animated ? "animated" : "plain"), \(step): \(model.reaches ? "shows" : "BLACK") (updates \(model.order.joined(separator: " ")))")
                    if claims, !model.reaches { failed += 1 }
                    model.order = []
                }
                await wait(1.2)
                report("opens on the keyboard")
                for step in ["to the pad", "to the keyboard", "to the pad again"] {
                    withAnimation(.easeOut(duration: 0.2)) { model.keyboard.toggle() }
                    await wait(0.1)
                    model.size.height += 8 // Something changes while the old view fades.
                    await wait(0.6)
                    report(step)
                }
                cover.dismiss(animated: false)
                await wait(0.3)
            }
        }
        print(failed == 0 ? "SURFACE TEST PASSED" : "SURFACE TEST FAILED \(failed)")
        fflush(stdout)
        exit(failed == 0 ? 0 : 1)
    }
}

setvbuf(stdout, nil, _IOLBF, 0)
UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(App.self))
