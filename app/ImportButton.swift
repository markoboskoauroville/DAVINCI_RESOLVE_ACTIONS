// IMPORT BUTTON: the mouse's thumb button, pressed while Resolve is in front, becomes Command-I (Import Media), and
// Resolve never sees the button (from Import Button (Mantra) v1, itself from the star's importbutton.lua). An event tap
// on the other mouse buttons, made only while the module is on; it needs Accessibility, asked once for this app.
// State: ~/.config/importbutton.json (button as a person counts, 4 = the thumb; keys).
import AppKit

let IMPORT_FILE = JSONFile("importbutton.json")

final class ImportModule: ObservableObject {
    static var shared: ImportModule!
    @Published var button = max(3, IMPORT_FILE.read()["button"] as? Int ?? 4) { didSet { publish() } }
    @Published var keys = (IMPORT_FILE.read()["keys"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "cmd+I"
    @Published var learning = false { didSet { publish() } }
    @Published var tapOK = false
    @Published var said = ""
    // v25: its own thread, on only while Resolve is in front or a button is being learned
    private lazy var tap = TapGuard("resolve import button", types: [.otherMouseDown, .otherMouseUp], log: { t in DispatchQueue.global().async { log(t) } }) { [weak self] type, ev in self?.handle(type, ev) ?? false }
    private let lock = NSLock()
    private var plan = (button: 4, learning: false), eaten = Set<Int>()      // under lock
    var on = false
    var retry: Timer?

    init() { ImportModule.shared = self; ResolveWatch.shared.onChange.append { [weak self] in self?.publish() } }

    func setOn(_ v: Bool) {
        on = v
        if v { startTap(); retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in if self?.tap.made == false { self?.startTap() } } }
        else { retry?.invalidate(); tap.stop() }
    }
    func startTap() { tapOK = tap.start(); publish() }
    /// main thread: what the tap decides from
    private func publish() {
        lock.lock(); plan = (button, learning); let want = learning || !eaten.isEmpty; lock.unlock()
        if tap.made { tap.enable(want || ResolveWatch.shared.front) }
    }
    /// on the tap's own thread; true = swallowed
    private func handle(_ type: CGEventType, _ ev: CGEvent) -> Bool {
        let n = Int(ev.getIntegerValueField(.mouseEventButtonNumber)) + 1
        let front = ResolveWatch.shared.front
        lock.lock(); defer { lock.unlock() }
        if type == .otherMouseUp { return eaten.remove(n) != nil }
        if plan.learning {
            plan.learning = false; eaten.insert(n)
            DispatchQueue.main.async { self.button = n; IMPORT_FILE.change { $0["button"] = n }; self.learning = false; self.said = "mouse button \(n) is Import Media in Resolve" }
            return true
        }
        guard n == plan.button, front else { return false }
        eaten.insert(n)
        DispatchQueue.main.async { self.press() }
        return true
    }
    func press() { if let app = resolveApp() { Chord(keys)?.send(to: app) } }
    func learn() {
        guard tapOK else { said = "allow Accessibility first"; return }
        learning = true; said = "press the mouse button you want, within five seconds"
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if self.learning { self.learning = false; self.said = "no button heard; still button \(self.button)" } }
    }
    func setKeys(_ k: String) {
        let t = k.trimmingCharacters(in: .whitespaces)
        guard Chord(t) != nil else { said = "\"\(t)\" is not a key I know (e.g. cmd+I)"; return }
        keys = t; IMPORT_FILE.change { $0["keys"] = t }; said = "the button presses \(t) in Resolve"
    }
}
