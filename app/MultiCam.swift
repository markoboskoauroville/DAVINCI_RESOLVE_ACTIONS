// MULTICAM (v26, 21.12.2026). Marko: "When MultiCam is enabled my G keys on my G keyboard, G1, G2, are MultiCam function
// ... G3 is MultiCam mode ... G4 and 5 are to switch angle, not cut ... it's a function of the next angle, next or previous
// angle. Same for G1 and G2, make them next and previous angle."
//   G1  cut to the next angle       Timeline > Razor at the playhead, then Edit > Multicam > Next Angle on the new piece
//   G2  cut to the previous angle   Timeline > Razor, then Edit > Multicam > Previous Angle
//   G3  multicam mode on / off      Timeline > Multicam Editing
//   G4  switch to the next angle    Edit > Multicam > Next Angle (the clip under the playhead, no cut)
//   G5  switch to the previous one  Edit > Multicam > Previous Angle
// Resolve's own menu items, pressed through Accessibility: no keyboard shortcut needed, any number of angles.
// v27 (21.12.2026, Marko: "Switching angle is not working. Please create a shortcut for switching angle and map it to these
// buttons ... with the modifier key Command Option Control Shift ... attach some number keys to that"): Resolve greys the
// Multicam menu items out while the timeline has the focus, so the keys are shortcuts now, added to his Resolve keyboard
// preset by scripts/resolve_keys_add.py: ⌘⌥⌃⇧1 Razor, ⌘⌥⌃⇧3 Multicam Editing, ⌘⌥⌃⇧4 Next Angle, ⌘⌥⌃⇧5 Previous Angle.
// The G-keys belong to G815 Lights (HID++): while this module is on and this app runs, it posts the distributed
// notification community.auroville.g815.multicam {key: 1...5} instead of opening a page, and this module acts on it.
// G815 Lights reads "modules.multicam" in ~/.config/resolve-actions.json at each press.
import AppKit
import ApplicationServices

struct MultiCamKey { let key: Int; let name: String; let what: String }
let MULTICAM_KEYS = [
    MultiCamKey(key: 1, name: "CUT → NEXT ANGLE", what: "Razor at the playhead, the new piece to the next angle"),
    MultiCamKey(key: 2, name: "CUT → PREVIOUS ANGLE", what: "Razor at the playhead, the new piece to the previous angle"),
    MultiCamKey(key: 3, name: "MULTICAM MODE", what: "Timeline > Multicam Editing, on and off"),
    MultiCamKey(key: 4, name: "SWITCH → NEXT ANGLE", what: "The clip under the playhead to the next angle, no cut"),
    MultiCamKey(key: 5, name: "SWITCH → PREVIOUS ANGLE", what: "The clip under the playhead to the previous angle, no cut"),
]
let MENU_RAZOR = ["Timeline", "Razor"]
let MENU_MODE = ["Timeline", "Multicam Editing"]
let MENU_NEXT = ["Edit", "Multicam", "Next Angle"]
let MENU_PREV = ["Edit", "Multicam", "Previous Angle"]
// ⌘⌥⌃⇧ + the digit's key code (1 = 18, 3 = 20, 4 = 21, 5 = 23)
let KEY_RAZOR: CGKeyCode = 18, KEY_MODE: CGKeyCode = 20, KEY_NEXT: CGKeyCode = 21, KEY_PREV: CGKeyCode = 23

final class MultiCamModule: ObservableObject {
    @Published var said = ""
    @Published var lastKey = 0
    @Published var modeOn: Bool?             // Multicam Editing's tick in Resolve's menu, nil = not read
    var on = false
    private let work = DispatchQueue(label: "multicam")      // AX calls wait on Resolve: never on the main thread

    init() {
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("community.auroville.g815.multicam"), object: nil, queue: .main) { [weak self] n in
            guard let self = self, self.on, let k = n.userInfo?["key"] as? Int else { return }
            self.press(k)
        }
    }

    func setOn(_ v: Bool) { on = v; if v { readMode() } }

    /// G(k) pressed, or its row clicked in the window
    func press(_ k: Int) {
        lastKey = k
        work.async { [weak self] in
            guard let self = self else { return }
            var r: String
            // v28 (21.12.2026, tested): Next / Previous Angle do nothing while Multicam Editing is off (Resolve starts with it
            // off), so the cut and switch keys turn it on first
            if [1, 2, 4, 5].contains(k), MultiCamModule.ticked(MENU_MODE) == false {
                _ = MultiCamModule.keys([KEY_MODE]); Thread.sleep(forTimeInterval: 0.3)
                DispatchQueue.main.async { self.modeOn = true }
            }
            switch k {
            case 1: r = MultiCamModule.keys([KEY_RAZOR, KEY_NEXT]); if r.isEmpty { r = "cut, next angle" }
            case 2: r = MultiCamModule.keys([KEY_RAZOR, KEY_PREV]); if r.isEmpty { r = "cut, previous angle" }
            case 3:
                r = MultiCamModule.keys([KEY_MODE])
                Thread.sleep(forTimeInterval: 0.25)
                let m = MultiCamModule.ticked(MENU_MODE)
                DispatchQueue.main.async { self.modeOn = m }
                if r.isEmpty { r = "multicam mode " + (m == true ? "ON" : m == false ? "OFF" : "switched") }
            case 4: r = MultiCamModule.keys([KEY_NEXT]); if r.isEmpty { r = "switched to the next angle" }
            case 5: r = MultiCamModule.keys([KEY_PREV]); if r.isEmpty { r = "switched to the previous angle" }
            default: r = "no job for G\(k)"
            }
            let line = "G\(k): " + r
            log("multicam " + line)
            DispatchQueue.main.async { self.said = line }
        }
    }

    private func cut(_ angle: [String]) -> String {
        let a = MultiCamModule.pressMenu(MENU_RAZOR)
        if !a.isEmpty { return a }
        Thread.sleep(forTimeInterval: 0.12)                 // the razor lands before the angle changes
        let b = MultiCamModule.pressMenu(angle)
        return b.isEmpty ? "cut, " + (angle == MENU_NEXT ? "next" : "previous") + " angle" : "cut made, but " + b
    }

    /// ⌘⌥⌃⇧ + each key, one after the other, to Resolve. Resolve takes keys only while active: from the window (Resolve
    /// behind) the focus is lent without raising it and given back (JKL.swift). "" when sent.
    static func keys(_ codes: [CGKeyCode]) -> String {
        guard let resolve = resolveApp() else { return "DaVinci Resolve is not running" }
        var from: NSRunningApplication?
        if !resolveFront() {
            DispatchQueue.main.sync { from = NSWorkspace.shared.frontmostApplication; focusWithoutRaise(resolve) }
            Thread.sleep(forTimeInterval: 0.08)
        }
        let flags: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        for c in codes {
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: nil, virtualKey: c, keyDown: down) else { return "could not make the key" }
                e.flags = flags
                e.postToPid(resolve.processIdentifier)
                Thread.sleep(forTimeInterval: 0.03)
            }
            Thread.sleep(forTimeInterval: 0.12)        // the razor lands before the angle changes
        }
        if let a = from, a.bundleIdentifier != BUNDLE {
            Thread.sleep(forTimeInterval: 0.3)
            DispatchQueue.main.async { focusWithoutRaise(a) }
        }
        return ""
    }

    func readMode() { work.async { let m = MultiCamModule.ticked(MENU_MODE); DispatchQueue.main.async { self.modeOn = m } } }

    // MARK: Resolve's menu bar through Accessibility

    private static func attr(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
        var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
    }
    private static func children(_ e: AXUIElement) -> [AXUIElement] { (attr(e, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }
    private static func title(_ e: AXUIElement) -> String { (attr(e, kAXTitleAttribute) as? String) ?? "" }

    /// the menu item at the end of the path ("Edit", "Multicam", "Next Angle"), nil when Resolve or the item is not there
    static func item(_ path: [String]) -> AXUIElement? {
        guard let app = resolveApp() else { return nil }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 1.5)
        guard let bar = attr(ax, kAXMenuBarAttribute) else { return nil }
        var here = bar as! AXUIElement
        for (i, name) in path.enumerated() {
            // a menu bar item or a menu item holds one AXMenu, whose children are the items
            let items = i == 0 ? children(here) : children(here).flatMap { children($0) }
            guard let next = items.first(where: { title($0) == name }) else { return nil }
            here = next
        }
        return here
    }

    /// "" when pressed, otherwise what went wrong
    static func pressMenu(_ path: [String]) -> String {
        guard resolveApp() != nil else { return "DaVinci Resolve is not running" }
        guard let it = item(path) else { return "no \(path.joined(separator: " > ")) in Resolve's menu (Accessibility allowed?)" }
        if (attr(it, kAXEnabledAttribute) as? Bool) == false { return "\(path.joined(separator: " > ")) is greyed out (a multicam clip under the playhead, timeline in focus?)" }
        let e = AXUIElementPerformAction(it, kAXPressAction as CFString)
        return e == .success ? "" : "\(path.last!) did not press (\(e.rawValue))"
    }

    /// the tick in front of a menu item, nil when it cannot be read
    static func ticked(_ path: [String]) -> Bool? {
        guard let it = item(path) else { return nil }
        let mark = attr(it, "AXMenuItemMarkChar") as? String
        return !(mark ?? "").isEmpty
    }
}
