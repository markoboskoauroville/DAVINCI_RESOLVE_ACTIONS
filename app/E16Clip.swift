// E16Clip.swift: the OXI E16 sets clip levels in Resolve. Marko, 25.12.2026: "if I want to adjust the clip level on track 1,
// I am turning the knob 1 ... I'm not selecting clips, I'm not selecting track, nothing." Step 1 (EK2): knob 1, audio track 1.
//
// While the E16 switch is ON this app holds the E16 (E16Kit.swift, one owner at a time): Remote Mode, relative turns, 0.1 dB a
// step, so there is no 127 limit and no jump. The turns come in on EVERY MIDI source of the E16 (E16Sources), are summed, and
// one thread sends them to Resolve through the router (scripts/e16_clip.py), one call at a time, at most ten a second.
// While Resolve plays on Edit, Cut or Color it answers nothing: the steps stay summed and are set once when it answers again.
import SwiftUI
import CoreMIDI
import Combine

let E16_DB_PER_STEP = 0.1

/// Every MIDI source of the E16 at once: USB ports 1, 2, 3, Bluetooth when it is connected, and any that appears later.
final class E16Sources {
    private var client = MIDIClientRef(), input = MIDIPortRef()
    private var joined: Set<MIDIEndpointRef> = []
    /// source, control number, value; on CoreMIDI's thread
    var onControl: ((MIDIEndpointRef, UInt8, UInt8) -> Void)?
    var onSetup: (() -> Void)?

    init() {
        MIDIClientCreateWithBlock("\(APP_NAME) E16 in" as CFString, &client) { [weak self] _ in
            DispatchQueue.main.async { self?.rescan(); self?.onSetup?() }
        }
        MIDIInputPortCreateWithProtocol(client, "in" as CFString, ._1_0, &input) { [weak self] list, ref in
            let source = MIDIEndpointRef(UInt32(UInt(bitPattern: ref)))
            for packet in list.unsafeSequence() {
                let n = Int(packet.pointee.wordCount)
                let words: [UInt32] = withUnsafeBytes(of: packet.pointee.words) { Array($0.bindMemory(to: UInt32.self).prefix(n)) }
                var i = 0
                while i < words.count {
                    let w = words[i], kind = w >> 28
                    if kind == 0x2, (w >> 20) & 0xF == 0xB { self?.onControl?(source, UInt8((w >> 8) & 0x7F), UInt8(w & 0x7F)) }   // any channel
                    i += kind == 0x3 || kind == 0x4 ? 2 : kind == 0x5 ? 4 : 1
                }
            }
        }
        rescan()
    }
    deinit { MIDIPortDispose(input); MIDIClientDispose(client) }

    func rescan() {
        let now = Set((0..<MIDIGetNumberOfSources()).map { MIDIGetSource($0) }.filter { E16Port.name($0).contains("OXI E16") })
        for s in joined.subtracting(now) { MIDIPortDisconnectSource(input, s) }
        for s in now.subtracting(joined) { MIDIPortConnectSource(input, s, UnsafeMutableRawPointer(bitPattern: UInt(s))) }
        if now != joined { log("E16 sources: " + (now.map { E16Port.name($0) }.sorted().joined(separator: ", "))) }
        joined = now
    }
}

/// One turn that arrives on two sources counts once: the source that spoke first has the knob until it is silent for `hold`.
struct TurnGate {
    let hold = 0.15
    private var owner: [UInt8: (source: UInt32, at: Double)] = [:]
    mutating func accepts(_ source: UInt32, _ knob: UInt8, at t: Double) -> Bool {
        if let o = owner[knob], o.source != source, t - o.at < hold { return false }
        owner[knob] = (source, t)
        return true
    }
}

final class E16Clip: ObservableObject {
    static let track = 1
    @Published private(set) var on = false
    @Published private(set) var found = false              // the E16 is on this Mac and answered ENTER
    private let hub = E16Hub.shared
    private var watch: AnyCancellable?
    private var sources: E16Sources?
    private var timer: Timer?
    private var connecting = false

    // the device: only on `device`
    private let device = DispatchQueue(label: "mantra.e16.device")
    private var port: E16Port?
    private lazy var rings = E16RingSender { [weak self] m in
        guard let self, E16Owner.holds(APP_NAME) else { return }
        self.device.async { if self.live { self.port?.send(m) } }
    }

    // under `lock`
    private let lock = NSCondition()
    private var live = false
    private var run = 0                                     // which switching-on this is: an old thread sees it and ends
    private var gate = TurnGate()
    private var waiting = 0                                 // steps turned, not yet sent
    private var flying = 0                                  // steps in the call that runs, or whose end is not known
    private var clip: String?, level = 0.0
    private var written: String?                            // the title on the E16's screen now (the level in dB)

    func start() {
        _ = rings                                           // made here, before two threads can ask for it
        hub.start(app: APP_NAME)
        watch = hub.$holder.receive(on: DispatchQueue.main).sink { [weak self] h in self?.follow(h == APP_NAME) }
    }
    func flip() {
        guard on else { hub.claim(); return }
        device.async { self.exit(); DispatchQueue.main.async { self.hub.releaseAtQuit(); self.hub.refresh() } }
    }
    func quit() { if on { device.sync { exit() }; hub.releaseAtQuit() } }
    /// EXIT while the E16 is still ours; the owner file goes after it
    private func exit() {
        if E16Owner.holds(APP_NAME) { port?.exitRemote() }
        port = nil; live = false
    }

    private func follow(_ mine: Bool) {
        guard mine != on else { return }
        on = mine
        log("E16 \(mine ? "ON" : "OFF")")
        lock.lock()
        live = mine; run += 1; waiting = 0; flying = 0; clip = nil; gate = TurnGate()
        let r = run
        lock.broadcast(); lock.unlock()
        if mine {
            // kept for the app's life: when the last CoreMIDI client of a process goes, the next one hears nothing (measured
            // 25.12.2026: the second switching-on never heard the ENTER answer, the E16 itself answered in 1.6 ms)
            if sources == nil {
                let s = E16Sources()
                s.onControl = { [weak self] src, cc, v in self?.turned(src, cc, v) }
                s.onSetup = { [weak self] in self?.connect() }
                sources = s
            }
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.sources?.rescan(); self?.connect() }
            connect()
            let t = Thread { [weak self] in self?.drive(r) }
            t.name = "mantra.e16.resolve"; t.qualityOfService = .userInteractive; t.start()
        } else {
            timer?.invalidate(); timer = nil; found = false
            device.async { self.port = nil }
        }
    }

    // MARK: the device

    /// takes the E16 into Remote Mode when it is there and not taken yet (plugged in again: again)
    private func connect() {
        guard on, !connecting else { return }               // main thread; ENTER may wait 3 s: never a queue of them
        connecting = true
        device.async { [self] in
            defer { DispatchQueue.main.async { self.connecting = false } }
            guard live, E16Owner.holds(APP_NAME) else { return }
            guard let d = E16Port.endpoint(destinations: true, port: 1) else {
                if port != nil { port = nil; log("E16 gone"); DispatchQueue.main.async { self.found = false } }
                return
            }
            if let p = port, p.destination == d { return }
            guard let p = E16Port() else { return }
            guard p.enterRemote(timeout: 1), live, E16Owner.holds(APP_NAME) else { log("E16 does not answer ENTER"); return }
            port = p
            p.send(E16Light.shared.screen < 0.5 ? E16Message.clear
                   : E16Message.labels(title: E16Tag.title("CLIP LEVEL", app: APP_NAME), labels: ["TR 1"]))
            lock.lock(); written = nil; lock.unlock()
            rings.reset()
            log("E16 in Remote Mode")
            DispatchQueue.main.async { self.found = true }
            paint()
        }
    }

    private func turned(_ source: MIDIEndpointRef, _ cc: UInt8, _ value: UInt8) {
        guard cc == 1 else { return }                       // Remote Mode: control 1 ... 16 = knob 1 ... 16
        let step = E16Message.step(value)
        lock.lock()
        guard live, step != 0, gate.accepts(source, cc, at: CACurrentMediaTime()) else { lock.unlock(); return }
        waiting = max(-1300, min(1300, waiting + step))     // 130 dB, the whole range
        lock.signal(); lock.unlock()
        paint()
    }

    /// ring 1: the clip's level with the steps on their way, -60 ... +12 dB; amber above 0 dB; no clip = dark
    private func paint() {
        lock.lock()
        let shown: Double? = clip == nil ? nil : max(-100, min(30, level + Double(waiting + flying) * E16_DB_PER_STEP))
        // the screen: the level in dB as the title (Marko, 25.12.2026: "on display, I want to have readout of decibels for my clip")
        // no track numbers, dB only (his word); the cell of knob 1 has 4 characters: one decimal where it fits, else whole dB
        let text = shown.map { String(format: "%+.1f DB", abs($0) < 0.05 ? 0.0 : $0) } ?? "NO CLIP"
        let cell = shown.map { v -> String in
            let one = String(format: "%+.1f", abs(v) < 0.05 ? 0.0 : v)
            return one.count <= 4 ? one : String(format: "%+.0f", v)
        } ?? ""
        let fresh = text != written
        if fresh { written = text }
        lock.unlock()
        if fresh, E16Light.shared.screen >= 0.5 {
            device.async { [self] in port?.send(E16Message.labels(title: E16Tag.title(text, app: APP_NAME), labels: [cell])) }
        }
        var all = Array(repeating: Ring(r: 0, g: 0, b: 0, amount: 0), count: 16)
        if let dB = shown {
            let k = E16Light.shared.ledLevel
            func c(_ v: Double) -> Int { k <= 0 ? 0 : max(v > 0 ? 1 : 0, Int((v * k).rounded())) }
            all[0] = dB > 0.001 ? Ring(r: c(127), g: c(70), b: 0, amount: 0) : Ring(r: 0, g: c(127), b: c(40), amount: 0)
            all[0].amount = max(0.04, min(1, (dB + 60) / 72))
        }
        rings.update(all)
    }

    // MARK: Resolve, one call at a time

    private func drive(_ r: Int) {
        var seq = Int(Date().timeIntervalSince1970 * 10)    // never a number of an earlier run
        var answers = false                                 // steps go only to a Resolve that answered the call before
        var unknown = 0                                     // the call whose end is not known
        var timeline: String?
        var last = 0.0
        while true {
            lock.lock()
            // a turn goes out at once, but never two calls within 0.1 s; without a turn the ring looks five times a second
            while run == r {
                let now = CACurrentMediaTime(), due = last + (waiting != 0 && answers ? 0.1 : answers ? 0.2 : 0.3)
                if now >= due { break }
                lock.wait(until: Date().addingTimeInterval(due - now))
            }
            guard run == r else { lock.unlock(); return }
            var sent = 0
            if answers && unknown == 0 { sent = waiting; waiting = 0; flying = sent }
            lock.unlock()

            last = CACurrentMediaTime(); seq += 1
            let (code, body) = call(["\(E16Clip.track)", String(format: "%.1f", Double(sent) * E16_DB_PER_STEP), "\(seq)", "\(unknown)"])

            lock.lock()
            guard run == r else { lock.unlock(); return }
            if code == 200, let res = body["result"] as? [String: Any] {
                if unknown != 0 {
                    if res["landed"] as? Bool != true { waiting += flying }
                    unknown = 0
                }
                flying = 0
                let tl = res["tl"] as? String
                if tl != timeline { if timeline != nil { waiting = 0 }; timeline = tl }    // kept steps belong to their timeline
                clip = res["clip"] as? String
                level = (res["level"] as? NSNumber)?.doubleValue ?? 0
                if !answers { log("E16: Resolve answers, \(waiting) steps kept") }
                answers = true
            } else {
                if answers { log("E16: Resolve does not answer (\(code)): the steps are kept") }
                answers = false
                if code == 503 || code == 423 { if unknown == 0 { waiting += flying; flying = 0 } }     // it never ran
                else if sent != 0 { unknown = seq }
                if body["state"] as? String == "gone" { waiting = 0; flying = 0; unknown = 0; clip = nil }
            }
            lock.unlock()
            paint()
        }
    }

    /// Waits for the router's own answer: Resolve gets 2 s, then the router gives up. A call given up HERE could still stand in
    /// the router's queue and run later, a second time; so the wait is longer than anything in front of it.
    private func call(_ args: [String]) -> (Int, [String: Any]) {
        var req = URLRequest(url: URL(string: "http://127.0.0.1:\(ROUTER_PORT)/run")!, timeoutInterval: 2500)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["who": "e16", "file": SCRIPTS + "/e16_clip.py", "args": args, "timeout": 2, "quiet": true])
        let done = DispatchSemaphore(value: 0)
        var answer: (Int, [String: Any]) = (0, [:])
        URLSession.shared.dataTask(with: req) { d, resp, _ in
            answer = ((resp as? HTTPURLResponse)?.statusCode ?? 0, d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:])
            done.signal()
        }.resume()
        done.wait()
        return answer
    }
}

/// THE E16 SWITCH, first in the first row (modules/e16-one-owner.md): green = the knobs work here, white = off. Left click: on
/// and off; right click: the E16's lights (the kit's panel).
struct E16Switch: View {
    @ObservedObject var e16: E16Clip
    @ObservedObject var hub = E16Hub.shared
    @State private var panel = false
    var body: some View {
        let other = hub.holder.flatMap { $0 == APP_NAME ? nil : E16Badge.short($0) }
        HStack(spacing: 4) {
            Text("E16").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundColor(e16.on ? GREEN : .white)
            if e16.on && !e16.found { Text("NOT FOUND").font(.system(size: 9, weight: .bold)).foregroundColor(AMBER) }
            if let other { Text(other).font(.system(size: 9, weight: .bold)).foregroundColor(GREY) }
        }
        .padding(.horizontal, 6).padding(.vertical, 4).contentShape(Rectangle())
        .onTapGesture { e16.flip() }
        .overlay(RightClick { panel = true })
        .popover(isPresented: $panel, arrowEdge: .bottom) { E16LightPanel() }
        .help(e16.on ? "Knob 1 sets the level of the clip under the playhead on audio track 1. Click: off. Right click: the E16's lights."
                     : "Click: the E16 works here, knob 1 sets the level of the clip under the playhead on audio track 1. Right click: the E16's lights.")
        .axButton("E16", id: "e16", value: e16.on ? "on" : "off") { e16.flip() }
    }
}
