#!/bin/sh
# The 16 knobs of the E16 without the app, the E16 or Resolve: the table and the step counting (Swift), the script (Python).
set -e
cd "$(dirname "$0")/.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp tests/e16_knobs_test.swift "$T/main.swift"
swiftc -swift-version 5 -o "$T/knobs" app/E16Knobs.swift app/E16Remote.swift "$T/main.swift"
"$T/knobs"
python3 tests/test_e16_clip_script.py
