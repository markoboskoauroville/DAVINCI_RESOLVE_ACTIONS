#!/bin/sh
# One command for the moment Marko has quit DaVinci Resolve (it never quits Resolve itself): writes the multicam shortcuts
# into his preset, installs the latest release and opens it. The live test after it: TAKEOVER.md, v30.
set -e
APP="DaVinci Resolve Assistant (Mantra)"
HERE="$(cd "$(dirname "$0")" && pwd)"
if pgrep -x Resolve >/dev/null; then echo "DaVinci Resolve is running: nothing done. Quit it first, then run this again."; exit 1; fi
T=$(mktemp -d)
gh release download --repo markoboskoauroville/DAVINCI_RESOLVE_ACTIONS --pattern app.zip -D "$T"
ditto -x -k "$T/app.zip" "$T/new"
codesign --force -s "Mantra Apps" "$T/new/$APP.app"
python3 "$HERE/resolve_keys_add.py"
osascript -e 'tell application id "community.auroville.davinciresolveactions" to quit' >/dev/null 2>&1 || true
sleep 2
rm -rf "/Applications/$APP.app"; ditto "$T/new/$APP.app" "/Applications/$APP.app"; rm -rf "$T"
oneapp clean "$APP" || true
open "/Applications/$APP.app"
echo "installed v$(defaults read "/Applications/$APP.app/Contents/Info" CFBundleVersion); shortcuts:"
python3 "$HERE/resolve_keys_add.py" --check
