import AppKit
// click <x> <y>: clicks the Mac's screen there. menu <item>: chooses a menu item of Device Hub by name; menus: lists them all.
func value(_ e: AXUIElement, _ name: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, name as CFString, &v); return v }
func children(_ e: AXUIElement) -> [AXUIElement] { value(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
let a = CommandLine.arguments
if a.count == 4, a[1] == "click", let x = Double(a[2]), let y = Double(a[3]) {
    let p = CGPoint(x: x, y: y)
    print("may post events: \(CGPreflightPostEventAccess())")
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(150_000)
    }
} else if a.count > 1 {
    print("may use accessibility: \(AXIsProcessTrusted())")
    guard let hub = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == "Device Hub" || $0.executableURL?.lastPathComponent == "DeviceHub" }) else { print("no Device Hub"); exit(1) }
    hub.activate()
    let app = AXUIElementCreateApplication(hub.processIdentifier)
    var found = false
    func walk(_ e: AXUIElement, _ depth: Int) {
        let title = value(e, kAXTitleAttribute) as? String ?? "", about = value(e, kAXDescriptionAttribute) as? String ?? ""
        let role = value(e, kAXRoleAttribute) as? String ?? ""
        if a[1] == "menus" { print(String(repeating: " ", count: depth) + "\(role) | \(title) | \(about) | \(value(e, kAXHelpAttribute) as? String ?? "")") }
        if a[1] == "menu", !found, a.count > 2, title == a[2] || about == a[2] { found = true; print("pressed: \(AXUIElementPerformAction(e, kAXPressAction as CFString).rawValue)") }
        if depth < 16 { for c in children(e) { walk(c, depth + 1) } }
    }
    for part in [kAXMenuBarAttribute, kAXWindowsAttribute] {
        let v = value(app, part)
        for e in (v as? [AXUIElement]) ?? (v.map { [$0 as! AXUIElement] } ?? []) { walk(e, 0) }
    }
    if a[1] == "menu" { exit(found ? 0 : 1) }
}
