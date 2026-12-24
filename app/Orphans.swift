// Orphans.swift: which processes are helpers left from an app that was killed (Pages.swift ends them at the start).
// Only Foundation here, so tests/OrphansTests.swift can run it in the workflow.
import Foundation

/// the pids out of `pgrep -P 1 -fl`
func orphans(_ list: String) -> [Int32] {
    list.split(separator: "\n").compactMap { l in
        guard ["scripts/pages_helper.py", "scripts/resolve_router.py", "Resources/scripts/"].contains(where: { l.contains($0) }) else { return nil }
        return l.split(separator: " ").first.flatMap { Int32($0) }
    }
}
