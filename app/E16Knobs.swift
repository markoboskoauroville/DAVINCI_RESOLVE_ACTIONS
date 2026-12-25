// E16Knobs.swift: which knob is which track, the steps of the knobs on their way to Resolve, and knob 16, the playback, and knob 15, the pages. No device and no Resolve in
// here, so tests/test_e16_knobs.sh runs it alone. Used by E16Clip.swift, under its lock.
import Foundation

let E16_DB_PER_STEP = 0.1

/// THE TABLE: control 0 ... 15 (the E16 numbers knobs, rings and cells along the rows) -> audio track 1 ... 16, down the columns.
/// Marko, 25.12.2026: "you work in columns. So first column from top to bottom, 1, 2, 3, 4."
func e16Track(control k: Int) -> Int { (k % 4) * 4 + k / 4 + 1 }

/// Marko, 25.12.2026: "number 16, the last button ... Pressing on it, it is toggle play/pause, and turning it, it just scrolls
/// through my timeline." Then, the same day: "Knob 16 is JKL. Backwards is pressing J multiple times. Pressing on the knob is a K,
/// and L forward is turning clockwise." Numbered as on the device; it sets no level.
let E16_PLAY_KNOB = 16
/// Marko, 25.12.2026: "make knob 15 very special. When I press it, it toggles between Fairlight and edit page. When I turn it, it
/// goes page by page ... So this is basically a page navigator." It sets no level either.
let E16_PAGE_KNOB = 15
func e16SetsLevel(control k: Int) -> Bool { ![E16_PAGE_KNOB, E16_PLAY_KNOB].contains(k + 1) }

/// What a special knob shows; the raw value is its word on the E16's screen (4 characters).
/// The pages carry the names the scripting API has for them, in the order of Resolve's own menu Workspace > Switch to Page (21.2.2).
enum E16State: String, CaseIterable {
    case play = "PLAY", stop = "STOP", reverse = "REV"
    case media = "MDIA", photo = "PHOT", cut = "CUT", edit = "EDIT", fusion = "FUSN", color = "COLR", fairlight = "FAIR", deliver = "DELV"
    var page: String { "\(self)" }
    init?(page: String) {
        guard let s = E16_PAGES.first(where: { $0.page == page }) else { return nil }
        self = s
    }
}
let E16_PAGES: [E16State] = [.media, .photo, .cut, .edit, .fusion, .color, .fairlight, .deliver]
/// THE TABLE OF COLOURS (Marko, 25.12.2026: "play is one color, stop is one color, each page has different color"): changed here only.
let E16_COLOURS: [E16State: Int] = [
    .play: 0x33D17A,
    .stop: 0xE5484D,
    .reverse: 0xFFFFFF,
    .media: 0x9B4DFF,
    .photo: 0xFFA8D0,
    .cut: 0xB8C4FF,
    .edit: 0x3D7BFF,
    .fusion: 0xFF7A00,
    .color: 0xFF2FD0,
    .fairlight: 0xFFE000,
    .deliver: 0x00E5FF,
]
func e16RGB(_ hex: Int) -> [Int] { [hex >> 16 & 0xFF, hex >> 8 & 0xFF, hex & 0xFF] }
/// the whole ring in the state's colour; led = the brightness he set, 0 ... 1
func e16Ring(_ s: E16State, led: Double) -> Ring {
    let c = e16RGB(E16_COLOURS[s] ?? 0).map { Int((Double($0) * 127 / 255 * led).rounded()) }
    return Ring(r: c[0], g: c[1], b: c[2], amount: 1)
}

/// Knobs whose press does NOT reset the level, numbered as on the device (1 ... 16, along the rows). A knob that gets a press of
/// its own is entered here.
let E16_NO_RESET: Set<Int> = [E16_PAGE_KNOB, E16_PLAY_KNOB]
func e16Resets(control k: Int, without: Set<Int> = E16_NO_RESET) -> Bool { !without.contains(k + 1) }

/// 4 characters for a level: one decimal where it fits, else whole dB
func e16Cell(_ dB: Double) -> String {
    let one = String(format: "%+.1f", abs(dB) < 0.05 ? 0.0 : dB)
    return one.count <= 4 ? one : String(format: "%+.0f", dB)
}

/// One turn or press that arrives on two sources (USB and Bluetooth) counts once: the source that spoke first has the knob until it is silent for `hold`.
struct TurnGate {
    let hold = 0.15
    private var owner: [UInt8: (source: UInt32, at: Double)] = [:]
    mutating func accepts(_ source: UInt32, _ knob: UInt8, at t: Double) -> Bool {
        if let o = owner[knob], o.source != source, t - o.at < hold { return false }
        owner[knob] = (source, t)
        return true
    }
}

/// Resolve's own transport keys, the names JKL.swift sends them by
enum E16Key: String { case j = "J", k = "K", l = "L" }
/// One turn message = one key, whatever its size (1 ... 8 is the E16's acceleration), but at most one key in this many seconds:
/// a fast turn sends a message every 25 to 50 ms, and 30 L are not wanted. How many messages one detent sends is not measured
/// yet; the log tells the messages and the keys of every turn.
let E16_KEY_GAP = 0.2
/// the ring of knob 16 is full after so many keys in one direction
let E16_SPEEDS = 6

/// Knob 16 = J K L: which key an event of the knob sends, and what its ring shows. Each more J or L is one step faster, Resolve
/// itself does that. The scripting API does not say whether it plays, so that is read off the playhead: moved the same way in two
/// looks in a row = plays, not moved = stands. On Edit, Cut and Color Resolve is silent while it plays: silence = plays, unless
/// a key went out since the last answer; then the key counts.
struct E16Transport {
    private(set) var state: E16State?                       // .play, .stop or .reverse
    private(set) var step = 0                               // the keys sent in this direction, 1 ... E16_SPEEDS; 0 = stands
    private var last: (frame: Int, at: Double)?
    private var moves = 0, quiet = 0.0                      // until `quiet` Resolve may not have followed the key yet
    private var sent = false
    private var keyAt = -1.0

    /// nil = no key: too soon after the last one (also after K: the knob moves a little under a press, the stop must stay)
    mutating func turn(_ messageStep: Int, at t: Double) -> E16Key? {
        guard messageStep != 0, t - keyAt >= E16_KEY_GAP else { return nil }
        run(messageStep < 0 ? .reverse : .play, one: 1)
        key(at: t)
        return messageStep < 0 ? .j : .l
    }
    /// always K, a real stop
    mutating func press(at t: Double) -> E16Key {
        state = .stop; step = 0
        key(at: t)
        return .k
    }
    private mutating func key(at t: Double) { keyAt = t; sent = true; quiet = t + 0.5; moves = 0 }
    /// the same direction: `one` step more; the other one begins at step 1
    private mutating func run(_ to: E16State, one: Int) {
        step = state == to ? min(E16_SPEEDS, step + one) : 1
        state = to
    }

    /// Resolve answered
    mutating func look(frame: Int, at t: Double) {
        sent = false
        guard let l = last, t >= quiet else { last = (frame, t); moves = 0; return }
        guard t - l.at >= 0.15 else { return }              // too soon to tell a slow playhead from a standing one
        last = (frame, t)
        let way = (frame - l.frame).signum()
        moves = way == 0 ? 0 : moves.signum() == -way ? way : moves + way
        if moves == 0 { state = .stop; step = 0 } else if abs(moves) >= 2 { run(way > 0 ? .play : .reverse, one: 0) }
    }

    mutating func noAnswer() {
        last = nil; moves = 0
        if !sent, step == 0 { run(.play, one: 0) }
    }

    /// 4 characters: STOP, PLAY, then the direction and the step: "L 2", "J 1"
    var word: String {
        guard let state else { return "" }
        return state == .reverse ? "J \(step)" : state == .play && step > 1 ? "L \(step)" : state.rawValue
    }
    /// the colour = the direction, how much is lit = the step; stopped = all of it. nil = not known
    func ring(led: Double) -> Ring? {
        guard let state else { return nil }
        var r = e16Ring(state, led: led)
        if state != .stop { r.amount = Double(step) / Double(E16_SPEEDS) }
        return r
    }
}

/// the pages ticked in Resolve (pages_helper.py enabled_pages), in Resolve's order; not known = all of them
func e16Bar(_ names: [String]) -> [E16State] {
    let bar = E16_PAGES.filter { names.contains($0.page) }
    return bar.isEmpty ? E16_PAGES : bar
}

/// Knob 15. One message of the E16 = one page, whatever its size (1 ... 8 is the E16's acceleration, not detents). A quick turn
/// runs ahead of Resolve: the ring shows the page asked for, and only the last one is opened.
struct E16PageKnob {
    private(set) var state: E16State?                       // the page shown: Resolve's, or the one asked for
    private var real: E16State?
    private var waiting = false

    /// the page Resolve is on; nil = none, or not known
    mutating func resolve(_ page: E16State?) {
        real = page
        if !waiting || page == nil { state = page; waiting = false }
    }
    /// true = another page is asked for; at the first and the last page of the bar it stops
    mutating func turn(_ step: Int, bar: [E16State]) -> Bool {
        guard let s = state, let at = E16_PAGES.firstIndex(of: s) else { return false }
        let next = step > 0 ? E16_PAGES[(at + 1)...].first(where: bar.contains) : E16_PAGES[..<at].last(where: bar.contains)
        return ask(next)
    }
    /// Edit <-> Fairlight; from any other page: Edit
    mutating func press() -> Bool { state == nil ? false : ask(state == .edit ? .fairlight : .edit) }
    private mutating func ask(_ page: E16State?) -> Bool {
        guard let page else { return false }
        state = page; waiting = true
        return true
    }
    /// the page to open now; nil = Resolve is there already
    mutating func take() -> E16State? {
        defer { waiting = false }
        return waiting && state != real ? state : nil
    }
}

/// a frame number as HH:MM:SS:FF, drop frame with ";"
func e16Timecode(_ frame: Int, rate: Double, drop: Bool) -> String {
    let fps = max(1, Int(rate.rounded()))
    var n = max(0, frame)
    if drop {
        let d = fps / 15, rest = n % (fps * 600 - 9 * d)
        n += 9 * d * (n / (fps * 600 - 9 * d)) + (rest >= d ? d * ((rest - d) / (fps * 60 - d)) : 0)
    }
    let s = n / fps
    return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) + (drop ? ";" : ":") + String(format: "%02d", n % fps)
}

/// the top line of the E16's screen has 16 characters and shows 15: 11 of them in the middle (Marko, 25.12.2026: "a timecode
/// readout top middle of the matrix display. I only need that one, current timecode")
func e16Title(_ timecode: String) -> String { timecode.isEmpty ? "" : "  " + timecode + "   " }

/// The playhead for the E16's screen. Resolve answers: its own number, as read. It plays and Resolve is silent (Edit, Cut,
/// Color): counted by the clock from the last known frame, until Resolve answers again and puts it right.
/// what the E16's top line and the window's status show, one value for both; counted = by the clock, not read from Resolve
struct E16Readout: Equatable {
    let text: String, counted: Bool
    var title: String { e16Title(text) }
}

struct E16Timecode {
    private var frame: Int?, rate = 25.0, drop = false, end = 0
    private(set) var at = 0.0                               // when `frame` was true
    private var playing = false
    private var guessed = false                             // it stopped on a counted frame, Resolve has not answered since
    private var shuttling = false                           // J, or L more than once: the speed is not known, nothing is counted
    private let silence = 0.4                               // an answer younger than this is shown as it is

    mutating func answer(frame f: Int, rate r: Double, drop d: Bool, end e: Int, at t: Double) {
        frame = f; rate = r; drop = d; end = e; at = t; guessed = false
    }
    /// it started or stopped at `t`
    mutating func plays(_ now: Bool, at t: Double) {
        guard now != playing else { return }
        if !now { guessed = counting(at: t); frame = place(at: t) }
        at = max(at, t); playing = now
    }
    /// knob 16 or Resolve changed the transport at `t`; only plain play is counted
    mutating func follow(_ p: E16Transport, at t: Double) {
        let fast = p.state == .reverse || p.step > 1, was = shuttling
        plays(p.state == .play && !fast, at: t)
        if was && !fast { guessed = guessed || t - at > silence }
        shuttling = fast
    }
    private func counting(at t: Double) -> Bool { frame != nil && playing && t - at > silence }
    private func place(at t: Double) -> Int? {
        guard let f = frame, counting(at: t) else { return frame }
        return min(f + Int((t - at) * rate + 0.001), max(end - 1, f))
    }
    func text(at t: Double) -> String { place(at: t).map { e16Timecode($0, rate: rate, drop: drop) } ?? "" }
    func readout(at t: Double) -> E16Readout { E16Readout(text: text(at: t), counted: guessed || counting(at: t) || (frame != nil && shuttling && t - at > silence)) }
}

struct E16Knobs {
    /// one knob's order to Resolve: steps on the level Resolve has, or (after a press) on 0.0 dB
    private struct Order {
        var steps = 0, zero = false
        var none: Bool { steps == 0 && !zero }
        var text: String { (zero ? "=" : "") + String(format: "%.1f", Double(steps) * E16_DB_PER_STEP) }
        func on(_ dB: Double) -> Double { (zero ? 0 : dB) + Double(steps) * E16_DB_PER_STEP }
    }
    private static let nothing = Array(repeating: Order(), count: 16)

    // index = track - 1
    private var waiting = nothing                           // turned or pressed, not yet sent
    private var flying = nothing                            // in the call that runs, or whose end is not known
    private var levels: [Double?]?                          // one for each track of the timeline; nil = Resolve did not say yet
    private var timeline: String?

    var turned: Bool { waiting.contains { !$0.none } }

    private func has(_ track: Int) -> Bool { levels.map { track <= $0.count } ?? true }

    /// false = the timeline has no such track, nothing is kept
    mutating func turn(track: Int, _ step: Int) -> Bool {
        guard has(track) else { return false }
        waiting[track - 1].steps = max(-1300, min(1300, waiting[track - 1].steps + step))      // 130 dB, the whole range
        return true
    }

    /// 0.0 dB, whatever was turned before: the waiting steps go, and those in the running call are overwritten by the next one
    mutating func press(track: Int) -> Bool {
        guard has(track) else { return false }
        waiting[track - 1] = Order(zero: true)
        return true
    }

    /// everything that waits, for one call: "track:dB" adds, "track:=dB" sets, with commas between
    mutating func take() -> String {
        flying = waiting
        waiting = E16Knobs.nothing
        return flying.enumerated().filter { !$0.element.none }.map { "\($0.offset + 1):" + $0.element.text }.joined(separator: ",")
    }

    /// the call did not run (landed: none) or its end was unknown: what did not land waits again, except under a later press
    mutating func giveBack(landed: [Int]) {
        for i in 0..<16 where !landed.contains(i + 1) && !waiting[i].zero {
            waiting[i] = Order(steps: waiting[i].steps + flying[i].steps, zero: flying[i].zero)
        }
        flying = E16Knobs.nothing
    }

    /// what Resolve has now; true = another timeline than before: what was kept is dropped, it belongs to theirs
    mutating func answer(timeline t: String?, levels l: [Double?]) -> Bool {
        let other = levels != nil && t != timeline
        if other { waiting = E16Knobs.nothing }
        flying = E16Knobs.nothing
        timeline = t; levels = l
        return other
    }

    /// the level with the orders on their way; nil = no clip under the playhead or no such track
    func shown(_ track: Int) -> Double? {
        guard let l = levels, track <= l.count, let v = l[track - 1] else { return nil }
        return max(-100, min(30, waiting[track - 1].on(flying[track - 1].on(v))))
    }
}
