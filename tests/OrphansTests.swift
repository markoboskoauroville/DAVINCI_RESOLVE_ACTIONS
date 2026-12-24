// The helpers left from a killed app are found, other scripts are not. Runs in the workflow:
//   swiftc -O -swift-version 5 -parse-as-library app/Orphans.swift tests/OrphansTests.swift -o build/orphan_tests && build/orphan_tests
import Foundation

@main enum OrphansTests {
    static func main() {
        let a = "/Applications/DaVinci Resolve Assistant (Mantra).app/Contents/Resources/scripts/"
        let got = orphans("11 python3 -u \(a)resolve_router.py\n13 python3 \(a)Toggle HD UHD.py\n14 python3 /other/scripts/a.py\n")
        print(got == [11, 13] ? "ok    orphans" : "FAIL  orphans \(got)")
        exit(got == [11, 13] ? 0 : 1)
    }
}
