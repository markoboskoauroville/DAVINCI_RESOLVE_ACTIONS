// HangNote.swift (v29, 23.12.2026): is the note in ~/.config/resolve-hang.json older than what it tells? Marko: "It opens up
// just by itself ... Even if these things are not hung." The same rule as stale() in scripts/hang_watch.py.
// Only Foundation here, so tests/HangNoteTests.swift can run it in the workflow.
import Foundation

let HANG_STALE: Double = 300      // STALE in hang_watch.py, measured there

func pidAlive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 || errno == EPERM }

func noteIsStale(_ j: [String: Any], now: Double = Date().timeIntervalSince1970, alive: (Int32) -> Bool = pidAlive) -> Bool {
    guard let s = j["state"] as? String, s == "hung" || s == "restarting" else { return false }
    let old = now - (j["updated"] as? Double ?? 0) > HANG_STALE
    guard j["final"] as? Bool != true, let pid = j["pid"] as? Int else { return old }     // no pid: written before v29
    if !alive(Int32(truncatingIfNeeded: pid)) { return true }
    return old && s == "restarting"
}

/// the helpers left from an app that was killed, out of `pgrep -P 1 -fl`; a restart of Resolve that is under way is not one
func orphans(_ list: String) -> [Int32] {
    list.split(separator: "\n").compactMap { l in
        guard !l.contains("hang_restart.py"),
              ["scripts/pages_helper.py", "scripts/resolve_router.py", "Resources/scripts/"].contains(where: { l.contains($0) }) else { return nil }
        return l.split(separator: " ").first.flatMap { Int32($0) }
    }
}
