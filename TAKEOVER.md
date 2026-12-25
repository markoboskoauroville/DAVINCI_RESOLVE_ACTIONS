# TAKEOVER

**25.12.2026, E16 knob 1 (on main, still v32, not released).** Marko: *"if I want to adjust the clip level on track 1, I am
turning the knob 1 ... I'm not selecting clips"*. The E16 word, first in the first row: green = this app holds the OXI E16
(kits/e16-badge, copied unchanged). Knob 1 sets the AudioVolume of the clip under the playhead on audio track 1, 0.1 dB a step.
- `app/E16Clip.swift`: every MIDI source of the E16, a turn on two sources counted once, one thread to Resolve, ring 1.
- `scripts/e16_clip.py`: runs in the router's worker, reads the level and adds the steps; `INTENT` tells whether a call that
  Resolve never answered still arrived. The knob for the next tracks: `track` is already its argument.
- `scripts/resolve_router.py`: `quiet` calls are not logged, the page is still looked at once a second while polled, 1.5 s
  (was 3) between probes of a busy Resolve.
- A press of a knob = 0.0 dB (Remote Mode: note 0 to 15 = knob 1 to 16, 16 = Shift). It drops the turns still waiting. A knob
  with a press of its own: put its number in `E16_NO_RESET` (`app/E16Knobs.swift`).
- v36, knob 16 = J K L (`E16Transport` in `app/E16Knobs.swift`): turn left = J, press = K (always a stop), turn right = L, sent by
  `JKLModule.send` (`app/JKL.swift`, lends Resolve the focus). One message = one key, at most one key in `E16_KEY_GAP` (0.2 s). The
  ring: colour = direction, lit part = keys sent (`E16_SPEEDS` = full). Play or stop is still read off the playhead; silence on
  Edit, Cut, Color = plays. Only plain play is counted in the timecode, not J or a faster L. Nothing moves the playhead by script.
  Audio tracks 12 and 16 have no knob. The colours of the special knobs: `E16_COLOURS`, one table.
- v35, knob 15 = page navigator (`E16PageKnob`): press = Edit / Fairlight (from any other page: Edit), turn = next / previous page
  of Resolve's own bar (`bar` in ~/.config/pages.json), no wrap, one page a message; opened by `PagesModule.open`.
- v33, the timecode of the playhead, top middle of the E16's screen: the title line of the LABELS message, 101 bytes with the 16
  cells. `E16Timecode` (`app/E16Knobs.swift`): as read while Resolve answers; while it plays silently (Edit, Cut, Color) counted
  by the clock from the last known frame. Write log: `defaults write community.auroville.davinciresolveactions e16Log -bool true`.
- Tests: `tests/test_e16_clip_script.py` (no Resolve), `tests/test_e16_clip_level.py` (the running app and Resolve, no hand;
  only on a copy of the timeline of TEST_EK1_E16, `--hold` takes pictures of the E16).

**25.12.2026, v32: one name everywhere.** Marko: *"we need to rename the repository and project and the software to
DaVinci Resolve Assistant"*. Repository and folder are DAVINCI_RESOLVE_ASSISTANT (until 25.12.2026 DAVINCI_RESOLVE_ACTIONS);
the updater asks the new repository. KEPT with the old name on purpose: the bundle id
`community.auroville.davinciresolveactions` (settings and Accessibility hang on it), the executable `DaVinciResolveActions`
inside the app, the files `~/.config/resolve-actions-*.json`. The older repository that had this name (Resolve's menu
scripts, `~/Developer/resolve-scripts`) is now DAVINCI_RESOLVE_MENU_SCRIPTS. Built and released from this Mac:
`heavy run ... ./build.sh`, zip, `gh release create`; the GitHub workflow only runs by hand.

**31.10.2026, v17: TOP on the first row.** Marko: *"Each needs to have the same user interface elements. On, off and
top"*. TOP (TopWord in Common.swift) left of PERMISSIONS and ✕; green = window `.floating`, UserDefaults `onTop`,
applied at launch. OFF, TOP, PERMISSIONS, ✕ are Accessibility buttons (`off`, `top`, `permissions`, `close`).

**29.10.2026, v11: PROJECT BACKUP (backup and clean up).** scripts/Project Backup.py; actions.json "ask" (a form before
the run: folder → --folder, ticks → --delete-source-media / --delete-source-project, "warn" ticks get a second confirm)
and "direct" (runScript without the router: no time limit). Renders = files in a render job's TargetDir named like its
output (exact, or the words before the clip name for per-clip jobs), never a project source. Generated = CacheClip/<id>,
.gallery/<id>, projectMediaLocation/<name>, linked proxies. Trash through Finder (recoverable). Image sequences are left
in place. Tested 29.10.2026 on two throwaway projects (see momentaryupdates).

**28.10.2026, v10: a MODS tab.** Marko: "we have only one action: Color and Export ... These are all modifications of the
[functionality] of DaVinci Resolve. Please put them in Mods." Tabs: ACTIONS (only Balancing, Grading, and Exporting
Automatic) and MODS, the only two tabs (Marko: "Actions and Mods are two only tabs. Navigate and Projects are under
Mods"). MODS: Create Timeline, Previous Page, Toggle HD / UHD, Check everything, then PAGES, J K L, HD / UHD and the
IMPORT BUTTON. An action's tab is `"tab": "MODS"` in actions.json (none means ACTIONS); a saved NAVIGATE or PROJECT tab
opens as MODS. Both tabs seen in window captures. (A first v10 push had a broken Swift string in the bottom hint; fixed.)

**28.10.2026, v9: every action is played, stepped, stopped, restarted.** Marko: "Every action should have a play button,
a next button ("Next Step"), a stop button, and a restart button" and "a status line for each step, the title of the step".
- Each action has ▶ PLAY, ⏭ NEXT STEP, ■ STOP, ↻ RESTART. While it runs (or after), a box under it shows the run's state
  (RUNNING, WAITING FOR NEXT STEP, STOPPING, DONE, STOPPED, FAILED) and one line per step: mark, number, title, and the
  step's last status line.
- The wire: the app writes ~/.config/resolve-actions-control.json, the script's `scripts/steps.py` (step(title), say(text))
  waits on it between steps and writes ~/.config/resolve-actions-status.json, read four times a second. STOP ends the run
  at the next step() or say(), cleanly (SystemExit 0). A stepped run gets the router's longest time, 1800 s.
- Stepped scripts: Balancing Grading Exporting Automatic (6 steps), check.py (7 steps); their titles are `steps` in
  actions.json. Any other action is one step. Run from Resolve's own Scripts menu, step() and say() only print.
- Tested 28.10.2026 without Resolve, check.py from the terminal with the control file written by hand: NEXT STEP stops at
  each next step, PLAY runs to the end, STOP ends at the waiting step (exit 0), no control runs straight through. The
  window seen (v9, the four controls on every action). **Not yet seen: the step box during a run inside the app**, because
  the app starts an action only while Resolve runs; first time Resolve is open, run CHECK EVERYTHING with NEXT STEP.
- The grading script only got its steps marked; it was not run (Marko, 28.10.2026: "don't do any grading").


- `app/Common.swift`: VERSION, colours and words, JSONFile, Resolve and Python (`runScript`), keys (`Chord`), `HotKeys`
  (one Carbon handler; the set is armed only while Resolve is in front).
- `app/Pages.swift` (PagesModule + HUD), `app/Display.swift`, `app/ImportButton.swift` (the event tap), `app/Actions.swift`
  (actions.json, shortcuts, install into Resolve's menu), `app/JKL.swift` (the key tap, the focus lent to Resolve
  without raising it through SkyLight, given back after FOCUS_BACK), `app/Main.swift` (Umbrella: the status item and its menu, the
  modules on/off; SettingsView; the App).
- `scripts/` travels inside the app as Resources/scripts. `pages_helper.py` protocol: in `open <page>`, `pages`, `quit`;
  out `page <p>`, `pages a,b`, `waiting`, `error …`. It leaves by itself when its parent dies (getppid() == 1).
- Build: `./build.sh` (VERSION from app/Common.swift).

## tools/avsync.py and tools/songfind.py: sync by sound (29.10.2026)

Used on SANTOSH / MEGAMIX to sync Svemir's α7 V (Rec Run timecode, useless for sync) and the eight printed desk songs to
Marko's continuous camera take, after Resolve's own "Sync by sound" failed. The sound is reduced to an onset envelope
(where new sound starts in each band, log magnitude, so level and EQ drop out) and slid against the other recording.
`songfind.py <long file> <songs...>` finds each song in a long take (50 values/s, FFT correlation, strength above 10 is
certain); `avsync.measure(A, tA, B, tB)` refines to 5 ms. Measure at 2–3 points per clip: agreement means right and no drift.
Placement went through the Resolve scripting (DeleteClips + AppendToTimeline with recordFrame, mediaType 1 and 2 separately:
a single AppendToTimeline without mediaType lost the linked audio). Next: make it an Action ("Sync by rhythm").

## 29.10.2026 (afternoon): time code from the music, NUMBER KEYS tried and removed

- **tools/retimecode_by_music.py** (from the Santoshi concert): every clip gets the master camera's time code at the
  moment it was recorded, measured with avsync/songfind (music onsets). MP4: `ffmpeg -map 0:v:0 -map 0:a -c copy
  -timecode HH:MM:SS:FF` into a NEW file (originals untouched; Sony's rtmd data stream is left out). WAV: BWF
  `-write_bext 1 -metadata time_reference=<samples since midnight>`. Resolve reads both as Start TC (checked). Result:
  ~/Music/SantoshiKoncert/SYNCHRONIZED BY TIME CODE (+ time codes.json), bin "synchronized by time code", timeline
  "MEGAMIX synchronized by time code" placed by time code alone. Next: make it an action (Marko: "the user should point
  to the name of the bin ... our algorithm should synchronize by music, changing the time codes").
- Open: Marko's camera picture (V1) looked out of sync against the rest; all sync rests on its SOUND, so if its sound
  is late against its picture, the same offset stays. Light/motion correlation of pictures was too weak (strength ~3)
  and Marko stopped it; ask him the frames by eye.
- NUMBER KEYS (v14) held the keypad back off multicam clips; removed in v15. The real cause was single viewer mode:
  with the source viewer hidden, Switch to Angle has no multicam viewer and Resolve hands the digit to timecode entry.

## 4.11.2026 (v18–v20)
- Toggle HD UHD.py only writes ~/.config/hdbadge.json (no hs); this app follows it every second (menu bar "EDT · HD").
- Opens with Resolve (Star v14 row `with: com.blackmagic-design.DaVinciResolve`), quits itself 1 s after Resolve quits (v19).
- v20: Switch now / Read again are AX buttons (`hd-switch`, `hd-read`). The toggle knows only landscape HD/UHD: a vertical
  project reads "?" and a switch would make it 3840x2160. Test projects only (ELEVATE_MEDIA is vertical).


## From the former README (9.11.2026)

# DaVinci Resolve Assistant (Mantra), was DaVinci Resolve Actions until v25

**One app for everything that automates DaVinci Resolve.** Marko, 13.10.2026: *"all the scripts related to Davinci
Resolve need to go under one common software called Davinci Resolve Actions. In the future, we are going to store
there many other actions which are going to automate by one button things inside Davinci Resolve ... Everything comes
under one umbrella application."*

`/Applications/DaVinci Resolve Actions (Mantra).app`, signed "Mantra Apps", built by `./build.sh`; the star opens it. While Resolve runs, one word sits in the menu bar, **`EDT · HD`** (the page and the resolution); its menu
reaches the pages, the HD/UHD switch, every action and the settings window.

## The hang detector is GONE (v21 to v30; removed in v31, 24.12.2026)

Marko, 24.12.2026: *"I am getting non stop message. DaVinci Resolve not responding, although it is responding. So, please
remove this checking of responding of DaVinci Resolve completely. I do not need it at all."* Nothing in this app or its
router checks whether Resolve answers in order to tell him, speak or restart it. Do not build it again. The router still
answers "busy" to a caller when Resolve does not answer that caller (its own queue, silent). tests/test_no_hang_detector.py
keeps it out (`--installed`, `--live 120`). `orphans()` lives in app/Orphans.swift; `save_and_quit` moved to
claude-code/tools/resolve_guard.py (the memory guard, its only user). Built by GitHub Actions (`.github/workflows/build.yml`).

## ON / OFF and the ✕ (v3, 19.10.2026)

The window starts with **DAVINCI RESOLVE ACTIONS  ON  OFF** (MANTRA_MANIFEST swift-apps.md): ON is lit while it runs;
OFF quits it (the pages helper stops, the shortcuts and the import button go with it). The ✕ at the far right of that
row (Marko: *"unify the position of the close button on every application. It's far upper right corner"*) closes the
window only; every module keeps working, and a click on its row in the star, or Settings… in its menu-bar word, brings
the window back.

## Inside

| Module | What it does | State |
|---|---|---|
| **PAGES** | ⌥\` in Resolve walks its pages like ⌘Tab (⇧ back), let go to open, a quick tap = the last page; the ring is his choice | `~/.config/pages.json` |
| **HD / UHD** | the project flips between 1920x1080 and 3840x2160; a shortcut if he sets one | `~/.config/hdbadge.json` |
| **IMPORT BUTTON** | the mouse's thumb button in Resolve = ⌘I, Import Media; LEARN THE BUTTON, the keys are his | `~/.config/importbutton.json` |
| **J K L** (v4) | J, K, L in any app drive Resolve's playhead; the app in front never sees them (⌘ ⌃ ⌥ combinations stay letters). Resolve takes the focus without coming forward and gives it back 1.5 s after the last key, or at once on any other key. Switch: the window, or "J K L → Resolve from anywhere" in the menu-bar word | `resolve-actions.json` |
| **ONE-BUTTON ACTIONS** | `scripts/actions.json`: Create Timeline, Previous Page, Toggle HD/UHD, Check everything; a shortcut each | `~/.config/resolve-actions.json` |

Each module is ON or OFF in the window (`resolve-actions.json` → `modules`). Every shortcut is live only while Resolve
is in front. INSTALL INTO RESOLVE'S MENU copies the actions marked `menu` into Resolve's Workspace › Scripts › Utility.

## Adding an action

1. A Python script in `scripts/` that reaches Resolve the usual way (inside Resolve `resolve` exists; from outside it
   imports `DaVinciResolveScript`, which needs Resolve › Preferences › System › General › External scripting: **Local**).
   Its last printed line is what the app shows.
2. One entry in `scripts/actions.json`: `id`, `name`, `script`, optional `args`, `about`, `menu`.
3. `./build.sh`. A Claude session can write and try the script first through the DaVinci Resolve MCP
   (`run_script`, the scripting API), then save it here as an action.

## What it replaced (13.10.2026)

The star's Lua apps pages.lua, display.lua, importbutton.lua and their overlays; the same day's separate Swift apps
Resolve Pages, UHD HD Display and Import Button; and the `resolve-scripts` repository (its scripts now live in
`scripts/`). `scripts/Snap Captions.lua` is a Fusion composition script that runs inside Resolve's Fusion page (Fusion
speaks Lua); it is kept here with the rest, not run by the app.

Permission: Accessibility, for the event taps of the shortcuts (v5: ⌥` and the others are caught at the press, only when the key goes to Resolve), the import button and J K L. Every page press is logged in `~/.config/resolve-assistant.log`; when Resolve is too busy to answer its API in 0.6 s, Resolve's own ⇧2..⇧8 open the page.

## The router (v6, 22.10.2026)

`scripts/resolve_router.py` is the one connection to Resolve's scripting API, for this app and every Claude session.
It runs calls one at a time with a timeout and answers busy at once when Resolve hangs. The app starts it while Resolve
runs. `resolve-run` (linked into ~/.local/bin) is the command-line door: `resolve-run status`, `resolve-run --who me
job.py`, `hold`/`release`. Port `resolve` (8940) in ~/.config/mantra-ports.json, log ~/.config/resolve-router.log. The
rule: MANTRA_MANIFEST modules/resolve-router.md.

**v9 (28.10.2026):** every action has PLAY, NEXT STEP, STOP and RESTART, with a status line per step. A script marks its steps with `scripts/steps.py` (`step("title")`, `say("what it does")`) and lists their titles as `steps` in actions.json; see TAKEOVER.

## Menu-bar hover card and pipes (v24, 16.11.2026)
Marko: "with all my apps on the menu bar, make a comprehensive pop-up menu. When I hover over, I want to see what is it and what is it doing." and "for my apps always make a pipes before and after so I know where one app ends and other begins." `app/HoverCard.swift` is the shared kit file (MANTRA_MANIFEST kits/menubar-hover, rule modules/menubar-hover.md): hovering the item about 0.4 s shows a card with name, what it is, state and live lines; a thin grey pipe stands before and after the visible title. The app supplies its lines in the `HoverCard.attach(...)` closure. Test without a mouse: launch with `--hovercard-shot`. Change the lines in the app; change the module only in the kit.

## v25 (15.12.2026): the three event taps off the main thread
Shortcuts (Common.swift HotKeys), the import button and J K L each have their own thread (app/TapGuard.swift, kit tap-guard, MANTRA_MANIFEST
modules/input-taps.md). Their callbacks ask the system nothing: ResolveWatch keeps "running" and "in front" ready. The shortcut and J K L taps are on
only while Resolve runs, the import button only while Resolve is in front. J K L: the callback keeps the keys, the focus is lent on the main thread
afterwards. The app asks to update at start (app/Updater.swift).

Installed 15.12.2026 in /Applications (the version before: ~/Backups/INPUT_TAPS_2026-12-15).

## 21.12.2026, v26: DaVinci Resolve Assistant, MULTICAM
Renamed (app file, window, icon, star row); bundle id `community.auroville.davinciresolveactions`, the repository and
`~/.config/resolve-actions.json` keep the old name, so Accessibility and settings stay. The updater now installs a
renamed .app and removes the old one. MULTICAM (app/MultiCam.swift, tab MULTICAM, menu "MultiCam on G1–G5", word MC):
G815 Lights v41 posts `community.auroville.g815.multicam` {key} instead of opening a page while Resolve is in front and
`modules.multicam` is true; G1/G2 = Timeline > Razor then Edit > Multicam > Next/Previous Angle, G3 = Timeline >
Multicam Editing, G4/G5 = Next/Previous Angle without a cut. All through Resolve's menu bar (AXPress), no key bindings.

## 23.12.2026, v30: MULTICAM with fixed angles
G1 = cut to camera 1, G2 = cut to camera 2, G3 = multicam mode (unchanged), G4 = the clip under the playhead to angle 1, G5 = to
angle 2, no cut. Resolve's own actions, sent with the shortcuts ALREADY in his preset: editMulticamCutToAngle1/2 = ⌃⌥⌘ Num 1/2,
editMulticamSwitchToAngle1/2 = Num 1/2. Table: MULTICAM_KEYS in app/MultiCam.swift; tests/test_multicam_keys.py.
Measured in Resolve 21.2.2, project "test project" (a copy of BozicniKoncert, kept for tests; make a duplicate timeline, delete
it after), the keys posted by a test script; v30 installed the same day, its G-keys not yet tried:
- stopped and playing at 1x and 2x: right angle, playback goes on, the viewer changes, cuts stand 80 / 160 frames apart for
  presses 3.2 s apart. G4 / G5 change the angle and add no cut.
- G1 / G2 on the angle the clip already has: Resolve cuts anyway (same angle on both sides). Not prevented.
- While playing, the scripting API answers only after stop, and finding a menu item takes 0.6 s: neither at a key press. The
  "Multicam Editing" item is found when Resolve comes to the front and kept (reading it: about 0.02 s).
- Not tried: single viewer mode, where a bare Num digit goes to the timecode box (LESSONS.md).

## 24.12.2026, v31: no hang detector
Removed, see "The hang detector is GONE" above. The version moved from the bottom of the window to its first row.
