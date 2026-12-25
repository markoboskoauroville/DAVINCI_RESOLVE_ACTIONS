// E16Knobs.swift: which knob is which track, and the steps of the 16 knobs on their way to Resolve. No device and no Resolve in
// here, so tests/test_e16_knobs.sh runs it alone. Used by E16Clip.swift, under its lock.
import Foundation

let E16_DB_PER_STEP = 0.1

/// THE TABLE: control 0 ... 15 (the E16 numbers knobs, rings and cells along the rows) -> audio track 1 ... 16, down the columns.
/// Marko, 25.12.2026: "you work in columns. So first column from top to bottom, 1, 2, 3, 4."
func e16Track(control k: Int) -> Int { (k % 4) * 4 + k / 4 + 1 }

/// 4 characters for a level: one decimal where it fits, else whole dB
func e16Cell(_ dB: Double) -> String {
    let one = String(format: "%+.1f", abs(dB) < 0.05 ? 0.0 : dB)
    return one.count <= 4 ? one : String(format: "%+.0f", dB)
}

struct E16Knobs {
    // index = track - 1
    private var waiting = Array(repeating: 0, count: 16)    // steps turned, not yet sent
    private var flying = Array(repeating: 0, count: 16)     // steps in the call that runs, or whose end is not known
    private var levels: [Double?]?                          // one for each track of the timeline; nil = Resolve did not say yet
    private var timeline: String?

    var turned: Bool { waiting.contains { $0 != 0 } }

    /// false = the timeline has no such track, nothing is kept
    mutating func turn(track: Int, _ step: Int) -> Bool {
        if let l = levels, track > l.count { return false }
        waiting[track - 1] = max(-1300, min(1300, waiting[track - 1] + step))      // 130 dB, the whole range
        return true
    }

    /// everything that waits, for one call: "track:dB,track:dB"
    mutating func take() -> String {
        flying = waiting
        waiting = Array(repeating: 0, count: 16)
        return flying.enumerated().filter { $0.element != 0 }
            .map { "\($0.offset + 1):" + String(format: "%.1f", Double($0.element) * E16_DB_PER_STEP) }.joined(separator: ",")
    }

    /// the call did not run (landed: none) or its end was unknown: what did not land waits again
    mutating func giveBack(landed: [Int]) {
        for i in 0..<16 where !landed.contains(i + 1) { waiting[i] += flying[i] }
        flying = Array(repeating: 0, count: 16)
    }

    /// what Resolve has now; true = another timeline than before: the kept steps are dropped, they belong to theirs
    mutating func answer(timeline t: String?, levels l: [Double?]) -> Bool {
        let other = levels != nil && t != timeline
        if other { waiting = Array(repeating: 0, count: 16) }
        flying = Array(repeating: 0, count: 16)
        timeline = t; levels = l
        return other
    }

    /// the level with the steps on their way; nil = no clip under the playhead or no such track
    func shown(_ track: Int) -> Double? {
        guard let l = levels, track <= l.count, let v = l[track - 1] else { return nil }
        return max(-100, min(30, v + Double(waiting[track - 1] + flying[track - 1]) * E16_DB_PER_STEP))
    }
}
