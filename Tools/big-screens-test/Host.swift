import SwiftUI

/// Prints and shows where the screen's safe areas, camera and fold are.
@main struct Host: App { var body: some Scene { WindowGroup { Measure() } } }

struct Measure: View {
    @State private var hinge = "none"
    var body: some View {
        GeometryReader { geo in
            let text = report(geo)
            ZStack {
                Color.indigo.ignoresSafeArea()
                Color.teal
                Text(text).font(.system(size: 13, design: .monospaced)).padding()
            }
            .onChange(of: text, initial: true) { _, new in NSLog("MEASURE %@", new.replacingOccurrences(of: "\n", with: " | ")) }
        }
        .statusBarHidden()
        .modifier(HingeText(text: $hinge))
    }

    func report(_ geo: GeometryProxy) -> String {
        let i = geo.safeAreaInsets
        var lines = ["size \(geo.size.width)x\(geo.size.height)", "insets t\(i.top) l\(i.leading) b\(i.bottom) r\(i.trailing)", "hinge \(hinge)"]
        if #available(iOS 27.1, *) {
            for r in geo.reservedRegions(kind: .division, options: .includeInactive) { lines.append("fold \(r.frame)") }
            for r in geo.reservedRegions(kind: .occlusion, options: .includeInactive) { lines.append("camera \(r.frame)") }
        }
        return lines.joined(separator: "\n")
    }
}

struct HingeText: ViewModifier {
    @Binding var text: String
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, context in text = context.hinge.map { "\($0.status)" } ?? "none" }
        } else { content }
    }
}
