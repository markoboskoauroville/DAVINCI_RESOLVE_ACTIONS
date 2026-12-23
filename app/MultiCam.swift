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
// v30 (23.12.2026, Marko: "G1: switch to camera 1. G2: switch to camera 2. G3 is now the same ... G4 is switching the angle
// without cutting it if I park the head somewhere, then switch to angle 1 or angle 2"): fixed angles instead of next /
// previous, with Resolve's own actions and the shortcuts already in his preset (this replaces the list at the top):
//   G1  cut to angle 1   ⌃⌥⌘ Num 1  editMulticamCutToAngle1     G4  switch to angle 1   Num 1  editMulticamSwitchToAngle1
//   G2  cut to angle 2   ⌃⌥⌘ Num 2  editMulticamCutToAngle2     G5  switch to angle 2   Num 2  editMulticamSwitchToAngle2
//   G3  multicam mode    ⌘⌥⌃⇧3      timelineMulticamEditing
// Measured 23.12.2026 in "test project": they work while the timeline plays, at 1x and 2x, and playback goes on. With the
// source viewer hidden (single viewer) a bare Num digit goes to the timecode box (LESSONS.md): two viewers for G4 / G5.
// The G-keys belong to G815 Lights (HID++): while this module is on and this app runs, it posts the distributed
// notification community.auroville.g815.multicam {key: 1...5} instead of opening a page, and this module acts on it.
// G815 Lights reads "modules.multicam" in ~/.config/resolve-actions.json at each press.
import AppKit
import ApplicationServices

struct MultiCamKey { let key: Int; let action: String; let code: CGKeyCode; let mods: CGEventFlags; let name: String; let what: String; let done: String }
// action = Resolve's id in the keyboard preset, code + mods = its shortcut there. scripts/resolve_keys_add.py holds the
// same shortcuts (and adds a missing one); tests/test_multicam_keys.py keeps the two together.
let HYPER: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
let CUT: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskNumericPad]
let PAD: CGEventFlags = [.maskNumericPad]
let MULTICAM_KEYS = [
    MultiCamKey(key: 1, action: "editMulticamCutToAngle1", code: 83, mods: CUT, name: "CUT TO CAMERA 1", what: "Cuts at the playhead; the piece after it is angle 1", done: "cut to camera 1 sent"),
    MultiCamKey(key: 2, action: "editMulticamCutToAngle2", code: 84, mods: CUT, name: "CUT TO CAMERA 2", what: "Cuts at the playhead; the piece after it is angle 2", done: "cut to camera 2 sent"),
    MultiCamKey(key: 3, action: "timelineMulticamEditing", code: 20, mods: HYPER, name: "MULTICAM MODE", what: "Timeline > Multicam Editing, on and off", done: "multicam mode"),
    MultiCamKey(key: 4, action: "editMulticamSwitchToAngle1", code: 83, mods: PAD, name: "SWITCH TO ANGLE 1", what: "The clip under the parked playhead becomes angle 1, no cut", done: "switch to angle 1 sent"),
    MultiCamKey(key: 5, action: "editMulticamSwitchToAngle2", code: 84, mods: PAD, name: "SWITCH TO ANGLE 2", what: "The clip under the parked playhead becomes angle 2, no cut", done: "switch to angle 2 sent"),
]
let MENU_MODE = ["Timeline", "Multicam Editing"]
let KEY_MODE: CGKeyCode = 20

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
        // Resolve comes to the front: the menu item is found now, not at the first press during playback
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self = self, self.on, let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  a.processIdentifier == resolveApp()?.processIdentifier else { return }
            self.readMode()
        }
    }

    func setOn(_ v: Bool) { on = v; if v { readMode() } }

    /// G(k) pressed, or its row clicked in the window
    func press(_ k: Int) {
        lastKey = k
        work.async { [weak self] in
            guard let self = self else { return }
            guard let job = MULTICAM_KEYS.first(where: { $0.key == k }) else { return }
            // v28 (21.12.2026, tested): the angle keys do nothing while Multicam Editing is off (Resolve starts with it
            // off), so the cut and switch keys turn it on first
            if k != 3, MultiCamModule.ticked(MENU_MODE) == false {
                _ = MultiCamModule.send(KEY_MODE, HYPER); Thread.sleep(forTimeInterval: 0.3)
                DispatchQueue.main.async { self.modeOn = true }
            }
            var r = MultiCamModule.send(job.code, job.mods)
            if k == 3 {
                Thread.sleep(forTimeInterval: 0.25)
                let m = MultiCamModule.ticked(MENU_MODE)
                DispatchQueue.main.async { self.modeOn = m }
                if r.isEmpty { r = "multicam mode " + (m == true ? "ON" : m == false ? "OFF" : "switched") }
            }
            if r.isEmpty { r = job.done }
            let line = "G\(k): " + r
            log("multicam " + line)
            DispatchQueue.main.async { self.said = line }
        }
    }

    /// One shortcut to Resolve. Resolve takes keys only while active: from the window (Resolve
    /// behind) the focus is lent without raising it and given back (JKL.swift). "" when sent.
    static func send(_ code: CGKeyCode, _ mods: CGEventFlags) -> String {
        guard let resolve = resolveApp() else { return "DaVinci Resolve is not running" }
        var from: NSRunningApplication?
        if !resolveFront() {
            DispatchQueue.main.sync { from = NSWorkspace.shared.frontmostApplication; focusWithoutRaise(resolve) }
            Thread.sleep(forTimeInterval: 0.08)
        }
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { return "could not make the key" }
            e.flags = mods
            e.postToPid(resolve.processIdentifier)
            Thread.sleep(forTimeInterval: 0.03)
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

    private static let lock = NSLock()
    private static var kept: (pid: pid_t, path: [String], item: AXUIElement)?

    /// the tick in front of a menu item, nil when it cannot be read
    static func ticked(_ path: [String]) -> Bool? {
        guard let pid = resolveApp()?.processIdentifier else { return nil }
        // v30, measured 23.12.2026 while the timeline plays at 2x: finding the item takes 0.6 s (a cut 30 frames late), reading
        // one already found 0.02 s. So it is found once per run of Resolve and kept.
        lock.lock(); let held = kept; lock.unlock()
        if let h = held, h.pid == pid, h.path == path, (attr(h.item, kAXTitleAttribute) as? String) == path.last {
            return !((attr(h.item, "AXMenuItemMarkChar") as? String) ?? "").isEmpty
        }
        guard let it = item(path) else { return nil }
        lock.lock(); kept = (pid, path, it); lock.unlock()
        return !((attr(it, "AXMenuItemMarkChar") as? String) ?? "").isEmpty
    }
}
