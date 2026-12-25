// E16Knobs.swift: which knob is which track, and the steps of the 16 knobs on their way to Resolve. No device and no Resolve in
// here, so tests/test_e16_knobs.sh runs it alone. Used by E16Clip.swift, under its lock.
import Foundation

let E16_DB_PER_STEP = 0.1

/// THE TABLE: control 0 ... 15 (the E16 numbers knobs, rings and cells along the rows) -> audio track 1 ... 16, down the columns.
/// Marko, 25.12.2026: "you work in columns. So first column from top to bottom, 1, 2, 3, 4."
func e16Track(control k: Int) -> Int { (k % 4) * 4 + k / 4 + 1 }

/// Knobs whose press does NOT reset the level, numbered as on the device (1 ... 16, along the rows). A knob that gets a press of
/// its own is entered here.
let E16_NO_RESET: Set<Int> = []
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
