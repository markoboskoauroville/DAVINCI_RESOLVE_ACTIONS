// J K L: Resolve's transport from anywhere. Marko, 20.10.2026: "block JKL keys anywhere in the system, and it will use
// JKL keys to control the playhead in the Davinci Resolve remotely, being Davinci Resolve in focus or not."
// While the module is on and Resolve runs, J, K and L (alone or with ⇧) never reach the app in front; they go to Resolve.
// Resolve takes keys only while it is the active app (tried 20.10.2026: keys posted to its process in the background, and
// its window made key without activating it, both ignored; its scripting API has no play or stop), so the focus is lent:
// Resolve becomes the active app without raising a window (SkyLight, the way yabai and AutoRaise focus without raise),
// the keys play there natively (holding K with J or L, tapping L twice, all as in Resolve), and FOCUS_BACK seconds after
// the last of them the app he was in gets the focus back. Any other key in between gives it back at once and goes there.
// With ⌘, ⌃ or ⌥ the keys are left alone; with Resolve already in front they are Resolve's own. State: resolve-actions.json.
import AppKit

let JKL_CODES: [Int64: String] = [38: "J", 40: "K", 37: "L"]
let FOCUS_BACK = 1.5
let FOCUS_BACK_QUIET = 0.35       // the module is off: no tap brings another key back to his app, so the lend is short

// SkyLight and HIServices, found at run time: if they are missing the lend falls back to a plain activate()
private let SKY = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
private let HIS = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_NOW)
private typealias FrontFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UInt32, UInt32) -> Int32
private typealias RecordFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> Int32
private typealias PsnFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
private let setFront = dlsym(SKY, "_SLPSSetFrontProcessWithOptions").map { unsafeBitCast($0, to: FrontFn.self) }
private let postRecord = dlsym(SKY, "SLPSPostEventRecordTo").map { unsafeBitCast($0, to: RecordFn.self) }
private let psnFor = dlsym(HIS, "GetProcessForPID").map { unsafeBitCast($0, to: PsnFn.self) }

// the app's front window on screen (layer 0), the one that gets the key
func frontWindow(_ pid: pid_t) -> UInt32? {
    let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return infos.first { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }?[kCGWindowNumber as String] as? UInt32
}

// the app becomes the active one and its window the key window, nothing is raised
func focusWithoutRaise(_ app: NSRunningApplication) {
    let pid = app.processIdentifier
    guard let setFront = setFront, let postRecord = postRecord, let psnFor = psnFor, var wid = frontWindow(pid) else { app.activate(); return }
    var psn = ProcessSerialNumber()
    guard psnFor(pid, &psn) == noErr else { app.activate(); return }
    _ = setFront(&psn, wid, 0x400)                       // kCPSNoWindows: front process, windows stay where they are
    var b = [UInt8](repeating: 0, count: 0xf8)
    b[0x04] = 0xf8; b[0x3a] = 0x10
    withUnsafeBytes(of: &wid) { for i in 0..<4 { b[0x3c + i] = $0[i] } }
    for i in 0x20..<0x30 { b[i] = 0xff }
    b[0x08] = 0x01; _ = postRecord(&psn, &b)
    b[0x08] = 0x02; _ = postRecord(&psn, &b)
}

final class JKLModule: ObservableObject {
    static var shared: JKLModule!
    @Published var tapOK = false
    @Published var said = ""
    // v25 (15.12.2026): its own thread, on only while the module is on and Resolve runs. The callback only decides and keeps
    // the keys; lending the focus (window list, SkyLight) happens on the main thread afterwards.
    private lazy var tap = TapGuard("resolve jkl", types: [.keyDown, .keyUp], log: { t in DispatchQueue.global().async { log(t) } },
                                    onGap: { DispatchQueue.main.async { JKLModule.shared.endLend(giveBack: true) } }) { [weak self] type, ev in self?.handle(type, ev) ?? false }
    private let lock = NSLock()
    private var lent = false, turn = 0       // under lock: the focus is (being) lent; which lend it is
    var on = false
    var retry: Timer?
    var lentFrom: NSRunningApplication?      // the app he was in while Resolve holds the focus for J K L
    private var ready = false                // under lock: Resolve is active: the keys go to it the normal way
    private var queue: [CGEvent] = []        // under lock: keys pressed before Resolve was ready
    private var down: Set<Int64> = []        // under lock
    var back: DispatchWorkItem?

    init() {
        JKLModule.shared = self
        ResolveWatch.shared.onChange.append { [weak self] in self?.follow() }
        // a click into another app, or ⌘Tab, ends the lend: nothing to give back
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self = self, self.lentFrom != nil, let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            if a.bundleIdentifier != BUNDLE && a.processIdentifier != self.lentFrom?.processIdentifier { self.endLend(giveBack: false) }
        }
    }

    func setOn(_ v: Bool) {
        on = v
        if v { startTap(); retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in if self?.tap.made == false { self?.startTap() } } }
        else { retry?.invalidate(); tap.stop(); endLend(giveBack: true) }
    }
    func startTap() { tapOK = tap.start(); follow() }
    private func follow() { if tap.made { tap.enable(on && ResolveWatch.shared.pid != 0) } }

    /// on the tap's own thread; true = swallowed. Only J K L are ever kept, and the one other key that ends a lend.
    private func handle(_ type: CGEventType, _ ev: CGEvent) -> Bool {
        let code = ev.getIntegerValueField(.keyboardEventKeycode)
        let isJKL = JKL_CODES[code] != nil && ev.flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty
        let front = ResolveWatch.shared.front
        // a shortcut of ours (⌥` for the pages) is for Resolve, which holds the focus: it stays lent (22.10.2026)
        let ours = !isJKL && HotKeys.shared.match(ev) != nil
        lock.lock(); defer { lock.unlock() }
        if lent {
            if isJKL {
                if type == .keyDown { down.insert(code) } else { down.remove(code) }
                DispatchQueue.main.async { self.schedule() }
                if ready { return false }                                 // Resolve is active: its own keys
                if let c = ev.copy() { queue.append(c) }
                return true
            }
            if ours || type != .keyDown { return false }
            // another key: his app gets the focus back and the key with it
            guard let c = ev.copy() else { return false }
            clear()
            DispatchQueue.main.async {
                let to = self.lentFrom ?? NSWorkspace.shared.frontmostApplication
                self.endLend(giveBack: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { if let to = to { c.postToPid(to.processIdentifier) } }
            }
            return true
        }
        guard isJKL, !front else { return false }
        guard type == .keyDown, let c = ev.copy() else { return true }    // a lone key up from before: dropped
        lent = true; turn += 1; ready = false; queue = [c]; down = [code]
        let mine = turn
        DispatchQueue.main.async { self.lend(mine); self.schedule() }
        return true
    }
    /// with the lock held
    private func clear() { lent = false; ready = false; queue = []; down = []; turn += 1 }

    private func lend(_ mine: Int) {
        lock.lock(); let still = lent && turn == mine; lock.unlock()
        guard still else { return }
        guard let resolve = resolveApp() else { endLend(giveBack: false); return }
        lentFrom = NSWorkspace.shared.frontmostApplication
        focusWithoutRaise(resolve)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            guard self.lent, self.turn == mine else { self.lock.unlock(); return }
            let keys = self.queue
            for e in keys { e.postToPid(resolve.processIdentifier) }      // under the lock: the next key comes after these
            self.queue = []; self.ready = true
            self.lock.unlock()
            if !keys.isEmpty { self.said = "Resolve: " + keys.filter { $0.type == .keyDown }.compactMap { JKL_CODES[$0.getIntegerValueField(.keyboardEventKeycode)] }.joined(separator: " ") }
        }
    }
    /// J, K or L from a controller (knob 16 of the E16), pressed and let go. Resolve in front: straight to it; else the focus is
    /// lent as for the keyboard, and stays lent between the keys of one turn. Never on the main thread. "" when sent.
    func send(_ name: String) -> String {
        guard let code = JKL_CODES.first(where: { $0.value == name })?.key, let resolve = resolveApp() else { return "DaVinci Resolve is not running" }
        let front = resolveFront()
        lock.lock()
        if !lent && !front {
            lent = true; turn += 1; ready = false; queue = []; down = []
            let mine = turn
            DispatchQueue.main.async { self.lend(mine) }
        }
        let borrowed = lent
        lock.unlock()
        if borrowed {
            DispatchQueue.main.async { self.schedule() }
            let until = Date().addingTimeInterval(0.5)
            while true {
                lock.lock(); let ok = ready, still = lent; lock.unlock()
                if ok { break }
                guard still, Date() < until else { return "Resolve did not get the focus" }
                Thread.sleep(forTimeInterval: 0.005)
            }
        }
        for isDown in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: isDown) else { return "could not make the key" }
            e.flags = []
            e.postToPid(resolve.processIdentifier)
            if isDown { Thread.sleep(forTimeInterval: 0.03) }
        }
        return ""
    }
    // FOCUS_BACK seconds after the last J K L, with none held, his app gets the focus back
    func schedule() {
        back?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.lock.lock(); let none = self.down.isEmpty; self.lock.unlock()
            if none { self.endLend(giveBack: true) } else { self.schedule() }
        }
        back = w; DispatchQueue.main.asyncAfter(deadline: .now() + (on ? FOCUS_BACK : FOCUS_BACK_QUIET), execute: w)
    }
    func endLend(giveBack: Bool) {
        back?.cancel(); back = nil
        let from = lentFrom; lentFrom = nil
        lock.lock(); clear(); lock.unlock()
        if giveBack, let a = from, !a.isTerminated, a.bundleIdentifier != BUNDLE { focusWithoutRaise(a) }
    }
}
