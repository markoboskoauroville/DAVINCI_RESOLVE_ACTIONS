# LESSONS

1. (13.10.2026) A status item made while the SwiftUI App is being built crashes (CGSConnectionByID); make it after
   applicationDidFinishLaunching (a lazy global touched there).
2. (13.10.2026) A helper started with Process and a stdin pipe did not see EOF when its app was killed (it stayed, its
   parent became launchd). pages_helper.py now leaves when getppid() == 1.
3. (13.10.2026) `pkill -f "Name (Mantra).app"` matches nothing: the parentheses are a regex group. Quit an app by its
   executable name, `pkill -x ResolvePages`.
4. (20.10.2026) Resolve (Qt) takes keys only while it is the active app: keys posted to its pid in the background, and
   its window made key through SLPSPostEventRecordTo without activating it, were both ignored (the playhead stayed at
   00:00:03:13), and its scripting API has GetCurrentTimecode / SetCurrentTimecode but no play or stop. Hence J K L lend
   the focus (_SLPSSetFrontProcessWithOptions with kCPSNoWindows, nothing raised) and give it back.
5. (20.10.2026) GetProcessForPID is unavailable in Swift; dlsym it from HIServices
   (ApplicationServices.framework/Frameworks/HIServices.framework). dlopen(nil) does not always find it.
6. (22.10.2026) ⌥` "sometimes works": three causes. (a) Resolve's scripting API stalls while Resolve is busy (100 % CPU:
   scriptapp() and GetCurrentPage hung over 25 s, also through Resolve's own MCP), and the helper waited with it; now an
   open unanswered in 0.6 s becomes Resolve's own ⇧2..⇧8. (b) sys.stdin.readline() after select() pulls every waiting
   line into Python's buffer, where select() no longer sees it: a second command waited for the next one. Read the
   descriptor with os.read and split lines yourself. (c) Carbon hot keys armed on didActivateApplication miss switches
   (the SkyLight lend, spaces); an event tap that asks at the press whether the key goes to Resolve does not.
7. (22.10.2026) A helper blocked inside a Resolve API call never reaches its getppid() check: when its app is killed it
   stays (found 23406 orphaned in WaitPkt). A Python watchdog thread does not help either: fusionscript keeps the GIL while it waits. The app kills orphans (pkill -9 -P 1) when it starts, and SIGKILLs its helper 2 s after quit.
8. (22.10.2026) Overwriting media that an open Resolve timeline uses (ffmpeg onto the same .mov) left Resolve's main
   thread spinning at 100 % for over ten minutes: no API, no keys. Hence the router (one connection, timeouts, busy
   answered at once) and the rule: new files, then relink.
9. (22.10.2026) Resolve opens on the screen named in Workspace → Primary Display, not where the window was left. Editing
   UI.preset's PrimaryScreenIdx with Resolve closed was not enough (it still opened on the MacBook); clicking the menu
   item through Accessibility worked and Resolve saved it.

## 28.10.2026: steps live in the script, control lives in a file

The router runs a script inside one worker process and only answers when it ends, so the app cannot reach between
steps through the router. A small file both sides read (control from the app, status from the script) works with the
router, without it, and from Resolve's own menu (no active control: the steps just print). The worker outlives runs, so
steps.py keys its state on the run id the app writes, never on module state alone.

## 29.10.2026
- Resolve's scripting cannot reach inside a multicam clip; work on a normal timeline (and Open in Timeline for angles).
- No command turns a hand-synced timeline into a multicam clip: give the clips the timeline's time code, then Create
  New Multicam Clip with Angle Sync: Timecode.
- Time code that travels with the files: ffmpeg -c copy -timecode for MP4, BWF time_reference for WAV; a 24 h wrap
  (a master starting at 21:43 puts late clips at 00:13) breaks a time-code sync: choose the master's start with room.
- Keypad digits opening the timecode box on a multicam: look for single viewer mode before writing a key mod.
- Resolve's keyboard preset (keyboard.preset.xml) is a hex-encoded binary blob: read it, never edit it by hand.

## 4.11.2026
- The Star alone did not close a companion when Resolve quit; the app closing itself on Resolve's terminate is the sure way.
- Resolve's Shift+9 did nothing from a scripted key; the gear at the bottom right opens Project Settings reliably.

## 6.11.2026 (v21-v23: hang detector, save-and-quit; the detector was REMOVED in v31, 24.12.2026)

- **Cmd+S / Cmd+Q through Macro Recorder did not close DaVinci** after finished renders; `macro ax-quit` did, every time. The hang path keeps Cmd+S, Cmd+Q first (31.57), then ax-quit, SIGTERM, SIGKILL; check which one worked in the log.
- **Half-written files of a hung render are deleted, not moved to the Trash** (v23).
- **A hang detector must not add a second connection to Resolve.** It runs as a thread inside the router, through the router's own queue.
- **The app must not quit while the detector restarts Resolve:** the termination observer checks `restarting` first.

## Lesson: hover card and pipes (16.11.2026)
Poll the mouse (macOS draws a status item once per display, only one copy owns the button, so a tracking area misses the other display). The panel needs `titleVisibility = .hidden` for the one-title guard. A non-activating NSPanel at statusBar+1 never takes focus. Pipes for text items: attributed title; for icon items: pipedIcon + rightPipe; for view items: drawPipes or PipesView.

- 15.12.2026: frontmostApplication, runningApplications and the window list do not belong in an event tap's callback: ResolveWatch keeps the answer ready.

## 23.12.2026 (v29: the hang window that opened by itself)

- **A state file needs its writer's pid and an age.** "restarting" from 22.12 14:43 was shown at every start of 23.12: the reader
  believed any state that was not "ok". Now `stale()` in hang_watch.py and `noteIsStale()` in app/HangNote.swift (same rule).
- **Our own orphan killer stopped the restart.** RESTART quits Resolve; the Star quits this app with Resolve; hang_restart.py is then
  an orphan (parent 1); it opens Resolve, the Star opens the app, and the app's `pkill -9 -P 1 -f Resources/scripts/` kills it.
  A helper meant to outlive the app must be named as an exception (`orphans()`).
- **A Resolve that does not answer may be working.** On 22.12 it was training a voice model; the restart ended the training.

## 24.12.2026 (v31: the hang detector removed)

- **"Resolve does not answer the scripting API" is not "Resolve hangs".** It is silent while it plays, renders, trains or loads, so
  the detector called a working Resolve hung, again and again. Marko had it removed: "please remove this checking of responding of DaVinci Resolve completely. I do not need it at all."
- **Another repository may import a script from here.** claude-code/tools/resolve_guard.py imported hang_restart.save_and_quit; grep
  ~/Developer before deleting a script.

## 25.12.2026 (E16 knob 1)

- **When the last CoreMIDI client of a process is disposed, the next one hears nothing.** Keep one for the app's life.
- **A request given up by the client still stands in the router's queue** and runs later. A call that changes something waits
  for the router's own answer; the time limit is the router's `timeout`.
- **`GetItemListInTrack("audio")` lists cross fades too**, without `AudioVolume`, over the clips they join.
- **Right after `OpenPage` Resolve ignores `SetCurrentTimecode`**: set it until it reads back.
- **`macro ax-menu` takes about 8 s to return while Resolve plays on Edit**: never time a Stop by it.

## Restarting the Assistant drops the E16 (25.12.2026, v34)
The E16 owner file is bound to the pid: after a quit and a new start the E16 does not come back by itself (the default holder takes it).
After an install: click the E16 badge, or write ~/.config/mantra-e16-owner.json with the new pid.
