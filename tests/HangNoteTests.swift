// Run by the workflow (never on Marko's Mac):
//   swiftc -O -swift-version 5 -parse-as-library app/HangNote.swift tests/HangNoteTests.swift -o build/hang_tests && build/hang_tests
import Foundation

@main enum HangNoteTests {
    static var bad = 0
    static func check(_ ok: Bool, _ what: String) { print((ok ? "ok    " : "FAIL  ") + what); if !ok { bad += 1 } }
    static func main() {
        let d = try! Data(contentsOf: URL(fileURLWithPath: "tests/fixtures/resolve-hang.stale.json"))
        let old = try! JSONSerialization.jsonObject(with: d) as! [String: Any]
        let yes: (Int32) -> Bool = { _ in true }, no: (Int32) -> Bool = { _ in false }
        check(noteIsStale(old), "the note of 22.12.2026 is never shown")
        check(!noteIsStale(["state": "restarting", "pid": 5, "updated": 1000.0], now: 1010, alive: yes), "a restart under way is shown")
        check(noteIsStale(["state": "restarting", "pid": 5, "updated": 1000.0], now: 1010, alive: no), "its writer is gone: old")
        check(noteIsStale(["state": "restarting", "pid": 5, "updated": 1000.0], now: 1301, alive: yes), "silent over the limit: old")
        check(!noteIsStale(["state": "hung", "pid": 5, "updated": 1000.0], now: 9000, alive: yes), "a hang that lasts stays")
        check(!noteIsStale(["state": "hung", "final": true, "pid": 5, "updated": 1000.0], now: 1010, alive: no), "a failed end is readable")
        check(!noteIsStale(["state": "ok"]), "ok is ok")
        check(pidAlive(getpid()), "this process is alive")
        let a = "/Applications/X (Mantra).app/Contents/Resources/scripts/"
        check(orphans("11 python3 -u \(a)resolve_router.py\n12 python3 \(a)hang_restart.py\n13 python3 \(a)Toggle HD UHD.py\n14 python3 /other/scripts/a.py\n") == [11, 13],
              "orphans are ended, a running restart is not")
        print(bad == 0 ? "all passed" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
    }
}
