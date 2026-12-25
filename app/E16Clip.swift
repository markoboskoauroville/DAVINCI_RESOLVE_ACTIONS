// E16Clip.swift: the OXI E16 sets clip levels in Resolve. Marko, 25.12.2026: "if I want to adjust the clip level on track 1,
// I am turning the knob 1 ... I'm not selecting clips, I'm not selecting track, nothing." Sixteen knobs = audio tracks 1 to 16, down the columns (the
// table: E16Knobs.swift). Knob 16 is the playback instead: a turn left = J, a press = K, a turn right = L (E16Transport, JKL.swift).
// Knob 15 is the page navigator: a press = Edit / Fairlight, a turn = the next or the previous page (E16PageKnob, Pages.swift).
//
// While the E16 switch is ON this app holds the E16 (E16Kit.swift, one owner at a time): Remote Mode, relative turns, 0.1 dB a
// step, so there is no 127 limit and no jump. The turns come in on EVERY MIDI source of the E16 (E16Sources), are summed, and
// one thread sends them to Resolve through the router (scripts/e16_clip.py), one call at a time, at most ten a second.
// While Resolve plays on Edit, Cut or Color it answers nothing: the steps stay summed and are set once when it answers again.
import SwiftUI
import CoreMIDI
import Combine

/// Every MIDI source of the E16 at once: USB ports 1, 2, 3, Bluetooth when it is connected, and any that appears later.
final class E16Sources {
    private var client = MIDIClientRef(), input = MIDIPortRef()
    private var joined: Set<MIDIEndpointRef> = []
    /// source, control number, value; on CoreMIDI's thread
    var onControl: ((MIDIEndpointRef, UInt8, UInt8) -> Void)?
    /// source, note: a knob pressed (0 ... 15) or Shift (16); the release is not told; on CoreMIDI's thread
    var onPress: ((MIDIEndpointRef, UInt8) -> Void)?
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
                    if kind == 0x2, (w >> 20) & 0xF == 0x9, w & 0x7F > 0 { self?.onPress?(source, UInt8((w >> 8) & 0x7F)) }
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

final class E16Clip: ObservableObject {
    @Published private(set) var on = false
    @Published private(set) var found = false              // the E16 is on this Mac and answered ENTER
    @Published private(set) var playback: E16Transport?          // knob 16: what the row beside the switch shows
    @Published private(set) var readout: E16Readout?         // the timecode beside it, as on the E16's screen
    @Published private(set) var page: E16State?              // knob 15: the page, as on its ring
    private weak var pages: PagesModule?
    private var pageWatch: AnyCancellable?
    private var pageSteps: [Int] = [], pageFrom = 0.0, pageNow: DispatchWorkItem?      // main thread: one turn of knob 15, for one OpenPage
    private var playSteps: [String] = [], playFrom = 0.0, playLog: DispatchWorkItem?      // main thread: one turn of knob 16, for the log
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

    private let keys = DispatchQueue(label: "mantra.e16.keys", qos: .userInteractive)     // a key may wait for the focus

    // under `lock`
    private let lock = NSCondition()
    private var live = false
    private var run = 0                                     // which switching-on this is: an old thread sees it and ends
    private var gate = TurnGate()
    private var knobs = E16Knobs()                          // the 16 levels and the steps on their way
    private var transport = E16Transport()                  // knob 16
    private var pageKnob = E16PageKnob()                    // knob 15
    private var timecode = E16Timecode()                    // the top line of the E16's screen
    private var turnedAt: Double?                           // the first turn not yet answered, for the log
    private var written: [String]?                          // the top line and the 16 cells on the E16's screen now
    private var ticker: DispatchSourceTimer?                // counts the timecode while Resolve is silent
    /// each write of the screen and the time from a turn to its level into the log, also while the app runs:
    /// defaults write community.auroville.davinciresolveactions e16Log -bool true
    private var logs: Bool { UserDefaults.standard.bool(forKey: "e16Log") }

    func start(pages p: PagesModule) {
        pages = p
        pageWatch = p.$current.removeDuplicates().sink { [weak self] name in
            guard let self else { return }
            self.lock.lock(); self.pageKnob.resolve(E16State(page: name)); self.lock.unlock()
            self.paint()
        }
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
        live = mine; run += 1; knobs = E16Knobs(); gate = TurnGate(); transport = E16Transport(); timecode = E16Timecode(); turnedAt = nil
        let r = run
        lock.broadcast(); lock.unlock()
        if mine {
            // kept for the app's life: when the last CoreMIDI client of a process goes, the next one hears nothing (measured
            // 25.12.2026: the second switching-on never heard the ENTER answer, the E16 itself answered in 1.6 ms)
            if sources == nil {
                let s = E16Sources()
                s.onControl = { [weak self] src, cc, v in self?.turned(src, cc, v) }
                s.onPress = { [weak self] src, note in self?.pressed(src, note) }
                s.onSetup = { [weak self] in self?.connect() }
                sources = s
            }
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.sources?.rescan(); self?.connect() }
            connect()
            let tick = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "mantra.e16.timecode"))
            tick.schedule(deadline: .now(), repeating: 0.05)      // paint() sends only a screen that changed
            tick.setEventHandler { [weak self] in self?.tick() }
            tick.resume(); ticker = tick
            let t = Thread { [weak self] in self?.drive(r) }
            t.name = "mantra.e16.resolve"; t.qualityOfService = .userInteractive; t.start()
        } else {
            ticker?.cancel(); ticker = nil
            timer?.invalidate(); timer = nil; found = false; playback = nil; readout = nil; page = nil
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
            // how fast the screen takes text: 20 writes, then ENTER again; its answer comes after them
            let t0 = CACurrentMediaTime()
            for i in 0..<20 { p.send(E16Message.labels(title: "", labels: ["\(i)"])) }
            let t1 = CACurrentMediaTime(), heard = p.enterRemote(timeout: 1)
            log(String(format: "E16 screen: 20 writes handed over in %.1f ms, ", (t1 - t0) * 1000)
                + (heard ? String(format: "all taken after %.1f ms", (CACurrentMediaTime() - t0) * 1000) : "no answer after them"))
            p.send(E16Message.clear)                        // paint() writes the timecode and the levels
            lock.lock(); written = nil; lock.unlock()
            rings.reset()
            log("E16 in Remote Mode")
            DispatchQueue.main.async { self.found = true }
            paint()
        }
    }

    private func turned(_ source: MIDIEndpointRef, _ cc: UInt8, _ value: UInt8) {
        guard (1...16).contains(cc) else { return }         // Remote Mode: control 1 ... 16 = knob 1 ... 16
        let step = E16Message.step(value)
        lock.lock()
        guard live, step != 0, gate.accepts(source, cc, at: CACurrentMediaTime()) else { lock.unlock(); return }
        if Int(cc) == E16_PAGE_KNOB { lock.unlock(); DispatchQueue.main.async { self.pageTurned(step) }; return }
        if Int(cc) == E16_PLAY_KNOB {
            let t = CACurrentMediaTime(), key = transport.turn(step, at: t)
            if key != nil { timecode.follow(transport, at: t) }
            lock.unlock()
            if let key { paint(); send(key) }
            DispatchQueue.main.async { self.playTurned(step, key, at: t) }
            return
        }
        let kept = knobs.turn(track: e16Track(control: Int(cc) - 1), step)
        if kept, turnedAt == nil { turnedAt = CACurrentMediaTime() }
        lock.signal(); lock.unlock()
        if kept { paint() }
    }

    /// a press sets the level to 0.0 dB (Marko, 25.12.2026: "when I press the knob so the level is resetting to 0")
    private func pressed(_ source: MIDIEndpointRef, _ note: UInt8) {
        if Int(note) + 1 == E16_PLAY_KNOB { playPressed(source, note); return }
        if Int(note) + 1 == E16_PAGE_KNOB { pagePressed(source, note); return }
        guard note < 16, e16Resets(control: Int(note)) else { return }      // Remote Mode: note 0 ... 15 = knob 1 ... 16
        let track = e16Track(control: Int(note))
        lock.lock()
        guard live, gate.accepts(source, note + 1, at: CACurrentMediaTime()) else { lock.unlock(); return }     // the turns' number
        let kept = knobs.press(track: track)
        lock.signal(); lock.unlock()
        log("E16: knob \(note + 1) pressed, track \(track)" + (kept ? " to 0 dB" : ": no such track"))
        if kept { paint() }
    }

    /// Knob 16 = J K L, Resolve's own transport keys (the scripting API has none); they work on every page, also while the API is
    /// silent, and Resolve gets the focus lent when another app is in front (JKL.swift). A press is K: always a stop.
    private func playPressed(_ source: MIDIEndpointRef, _ note: UInt8) {
        let now = CACurrentMediaTime()
        lock.lock()
        guard live, gate.accepts(source, note + 1, at: now) else { lock.unlock(); return }
        let key = transport.press(at: now)
        timecode.follow(transport, at: now)
        lock.unlock()
        paint(); send(key)
        log("E16: knob \(note + 1) pressed: \(key.rawValue)")
    }
    private func send(_ key: E16Key) {
        keys.async { [self] in
            let no = JKLModule.shared.send(key.rawValue)
            guard !no.isEmpty else { return }
            log("E16: \(key.rawValue) not sent: \(no)")
            lock.lock(); transport = E16Transport(); lock.unlock()      // what the ring said is not true; Resolve's next answer tells
            paint()
        }
    }
    /// one line in the log for each turn: every message with its time, and the keys. It measures the detent (E16_KEY_GAP).
    private func playTurned(_ step: Int, _ key: E16Key?, at t: Double) {
        if playSteps.isEmpty { playFrom = t }
        playSteps.append(String(format: "%+d@%.0f", step, (t - playFrom) * 1000) + (key.map { "=" + $0.rawValue } ?? ""))
        playLog?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            log("E16: knob \(E16_PLAY_KNOB) turned, \(self.playSteps.count) messages (step@ms=key): " + self.playSteps.joined(separator: " "))
            self.playSteps = []
        }
        playLog = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    /// Knob 15, on the main thread, where Pages.swift lives. The page is opened 0.12 s after the last message: a quick turn over
    /// three pages is one OpenPage. The log tells the messages of each turn: how many the E16 sends for one detent is not measured yet.
    private func pageTurned(_ step: Int) {
        let bar = e16Bar(PAGES_FILE.read()["bar"] as? [String] ?? [])
        if pageSteps.isEmpty { pageFrom = CACurrentMediaTime() }
        pageSteps.append(step)
        lock.lock(); let asked = pageKnob.turn(step, bar: bar); lock.unlock()
        if asked { paint() }
        pageNow?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let steps = self.pageSteps.map { String(format: "%+d", $0) }.joined(separator: " "); self.pageSteps = []
            self.openPage(String(format: "turned, messages %@ in %.0f ms", steps, max(0, CACurrentMediaTime() - self.pageFrom - 0.12) * 1000))
        }
        pageNow = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }
    private func pagePressed(_ source: MIDIEndpointRef, _ note: UInt8) {
        lock.lock()
        guard live, gate.accepts(source, note + 1, at: CACurrentMediaTime()) else { lock.unlock(); return }
        lock.unlock()
        DispatchQueue.main.async { [self] in
            lock.lock(); let asked = pageKnob.press(); lock.unlock()
            if asked { paint() }
            openPage("pressed")
        }
    }
    /// through the scripting API; while Resolve is silent (it plays on Edit, Cut, Color) by Resolve's own page keys: PagesModule.open
    private func openPage(_ why: String) {
        lock.lock()
        let to = live ? pageKnob.take() : nil, at = pageKnob.state
        lock.unlock()
        log("E16: knob \(E16_PAGE_KNOB) \(why): " + (to.map { "open \($0.page)" } ?? "stays on \(at?.page ?? "no page")"))
        if let to { pages?.open(to.page) }
    }

    private func tick() {
        lock.lock()
        let now = e16Title(timecode.text(at: CACurrentMediaTime()))
        let old = !live || now == written?.first
        lock.unlock()
        if !old { paint() }
    }

    /// each ring: its clip's level with the steps on their way, -60 ... +12 dB; amber above 0 dB; no clip or no track = dark.
    /// The screen: the same levels in dB in the same places, no track numbers, and the timecode in the middle of the top line (Marko, 25.12.2026).
    private func paint() {
        lock.lock()
        let shown = (0..<16).map { knobs.shown(e16Track(control: $0)) }
        let play = live && transport.state != nil ? transport : nil, at = E16_PLAY_KNOB - 1
        var cells = shown.map { $0.map(e16Cell) ?? "" }
        cells[at] = play?.word ?? ""
        let page = live ? pageKnob.state : nil, pageAt = E16_PAGE_KNOB - 1
        cells[pageAt] = page?.rawValue ?? ""
        let clock = timecode.readout(at: CACurrentMediaTime()), title = clock.title
        // queued under the lock: the window never gets an older value after a newer one
        DispatchQueue.main.async { let v = clock.text.isEmpty ? nil : clock; if self.on, self.readout != v { self.readout = v } }
        let fresh = written != [title] + cells
        if fresh { written = [title] + cells }
        if fresh, E16Light.shared.screen >= 0.5 {           // queued under the lock: an older screen never overtakes a newer one
            let bytes = E16Message.labels(title: title, labels: cells), tell = logs
            device.async { [self] in
                port?.send(bytes)
                if tell { log("E16 screen: \(title.trimmingCharacters(in: .whitespaces)), \(bytes.count) bytes: " + bytes.map { String(format: "%02X", $0) }.joined()) }
            }
        }
        lock.unlock()
        DispatchQueue.main.async { if self.playback?.word != play?.word { self.playback = play }; if self.page != page { self.page = page } }
        let k = E16Light.shared.ledLevel
        func c(_ v: Double) -> Int { k <= 0 ? 0 : max(v > 0 ? 1 : 0, Int((v * k).rounded())) }
        var all = shown.map { dB -> Ring in
            guard let dB else { return Ring(r: 0, g: 0, b: 0, amount: 0) }
            let amount = max(0.04, min(1, (dB + 60) / 72))
            return dB > 0.001 ? Ring(r: c(127), g: c(70), b: 0, amount: amount) : Ring(r: 0, g: c(127), b: c(40), amount: amount)
        }
        all[at] = play?.ring(led: k) ?? Ring(r: 0, g: 0, b: 0, amount: 0)
        all[pageAt] = page.map { e16Ring($0, led: k) } ?? Ring(r: 0, g: 0, b: 0, amount: 0)
        rings.update(all)
    }

    // MARK: Resolve, one call at a time

    private func drive(_ r: Int) {
        var seq = Int(Date().timeIntervalSince1970 * 10)    // never a number of an earlier run
        var answers = false                                 // steps go only to a Resolve that answered the call before
        var unknown = 0                                     // the call whose end is not known
        var last = 0.0, lastTurn = 0.0                      // the last call, the last one with steps
        while true {
            lock.lock()
            // a turn goes out at once, but never two turns within 0.1 s; without a turn the ring looks five times a second, ten
            // times while it plays (the timecode)
            while run == r {
                let now = CACurrentMediaTime(), due = !answers ? last + 0.3 : knobs.turned ? lastTurn + 0.1 : last + (transport.step > 0 ? 0.1 : 0.2)
                if now >= due { break }
                lock.wait(until: Date().addingTimeInterval(due - now))
            }
            guard run == r else { lock.unlock(); return }
            let sent = answers && unknown == 0 ? knobs.take() : ""
            lock.unlock()

            last = CACurrentMediaTime(); seq += 1
            if !sent.isEmpty { lastTurn = last }
            let (code, body) = call([sent, "\(seq)", "\(unknown)"])

            lock.lock()
            guard run == r else { lock.unlock(); return }
            if code == 200, let res = body["result"] as? [String: Any] {
                if unknown != 0 { knobs.giveBack(landed: res["landed"] as? [Int] ?? []); unknown = 0 }
                _ = knobs.answer(timeline: res["tl"] as? String, levels: (res["levels"] as? [Any] ?? []).map { ($0 as? NSNumber)?.doubleValue })
                if let f = res["frame"] as? Int {
                    transport.look(frame: f, at: CACurrentMediaTime())
                    timecode.answer(frame: f, rate: (res["rate"] as? NSNumber)?.doubleValue ?? 25, drop: res["drop"] as? Bool ?? false,
                                    end: (res["end"] as? NSNumber)?.intValue ?? 0, at: CACurrentMediaTime())
                    timecode.follow(transport, at: CACurrentMediaTime())
                } else { timecode = E16Timecode() }         // no timeline is open
                if !sent.isEmpty, let t = turnedAt {
                    if logs { log(String(format: "E16: turn to level %.0f ms", (CACurrentMediaTime() - t) * 1000)) }
                    turnedAt = knobs.turned ? CACurrentMediaTime() : nil
                }
                if let no = res["refused"] as? [Int], !no.isEmpty { log("E16: Resolve refused the level on track \(no)") }
                if !answers { log("E16: Resolve answers" + (knobs.turned ? ", steps kept" : "")) }
                answers = true
            } else {
                if answers { log("E16: Resolve does not answer (\(code)): the steps are kept") }
                answers = false
                if code == 503 || code == 423 { if unknown == 0 { knobs.giveBack(landed: []) } }     // it never ran
                else if !sent.isEmpty { unknown = seq }
                if code == 504 || (code == 503 && body["state"] as? String == "busy") {
                    transport.noAnswer()
                    timecode.follow(transport, at: timecode.at)     // silent since the last answer
                }
                if body["state"] as? String == "gone" { knobs = E16Knobs(); transport = E16Transport(); timecode = E16Timecode(); unknown = 0 }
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

func e16Colour(_ s: E16State) -> Color {
    let c = e16RGB(E16_COLOURS[s] ?? 0).map { Double($0) / 255 }
    return Color(red: c[0], green: c[1], blue: c[2])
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
            if e16.on, e16.found, let p = e16.playback, let s = p.state {        // knob 16, in the colour of its ring
                Text(p.word).font(.system(size: 9, weight: .bold)).foregroundColor(e16Colour(s))
            }
            if e16.on, e16.found, let p = e16.page {            // knob 15, in the colour of its ring
                Text(p.rawValue).font(.system(size: 9, weight: .bold)).foregroundColor(e16Colour(p))
            }
            if e16.on, e16.found, let r = e16.readout {         // grey with ~ : counted by the clock, not read from Resolve
                Text((r.counted ? "~" : "") + r.text).font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(r.counted ? GREY : .white).lineLimit(1).fixedSize()
                    .help(r.counted ? "Counted by the clock: Resolve is silent while it plays here." : "The playhead, as Resolve says it.")
            }
            if let other { Text(other).font(.system(size: 9, weight: .bold)).foregroundColor(GREY) }
        }
        .padding(.horizontal, 6).padding(.vertical, 4).contentShape(Rectangle())
        .onTapGesture { e16.flip() }
        .overlay(RightClick { panel = true })
        .popover(isPresented: $panel, arrowEdge: .bottom) { E16LightPanel() }
        .help(e16.on ? "Each knob sets the level of the clip under the playhead on its audio track: tracks 1 to 4 down the left column, then 5 to 8, 9 to 12, 13 to 16. A press of the knob: 0 dB. Knob 15: press = Edit / Fairlight, turn = the next page. Knob 16: turn left = J, press = K, turn right = L. Click: off. Right click: the E16's lights."
                     : "Click: the E16 works here, each knob sets the level of the clip under the playhead on its audio track. Right click: the E16's lights.")
        .axButton("E16", id: "e16", value: e16.on ? "on" : "off") { e16.flip() }
    }
}
