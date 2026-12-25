# EK1 facts: the level of one audio clip, set and read from a program (Resolve side)

Measured 25.12.2026, 09:37 to 09:58, DaVinci Resolve Studio 21.2.2.9, DaVinci Resolve Assistant v31, macOS 15.0.
Every scripting call went through the router. Test project `TEST_EK1_E16` (kept, closed): 25 fps, 80 s, 16 stereo audio
tracks with 4 clips each, one 1080p H.264 video; tones at a known -20.0 dBFS peak in `~/Movies/TEST_EK1`. Scripts: `tools/ek1/`.

## The short answer

- **Best way: the scripting API**, `TimelineItem.SetProperties({"AudioVolume": dB})`. No selection, any track, 2 to 25 ms.
- **While playing it works on the Fairlight page only.** On Edit, Cut and Color the API answers nothing until playback stops.
- **The live sound follows in steps of about 0.5 s**, and in level steps of 0.1 dB.

## 1. Ways to SET the level of one clip

| Way | Track 1 and 2, clip under the playhead | Selection needed | Result |
|---|---|---|---|
| API `SetProperties({"AudioVolume": dB})` | both, 20 of 20 each, read back exact | no (0 selected before and after) | works; range -100 to +30 dB, values outside are clipped |
| Menu Clip > Audio Operations > Trim Audio Levels, +1/-1/+3/-3 dB | track 1 only: -30 to -29 | yes: greyed out with nothing selected | works, 1 dB is the finest step |
| Inspector > Audio > Volume, slider set through Accessibility (`AXValue`, 7100 = -29.00 dB) | track 1 only: set 6500, API read -35.0 | yes: it shows the selected clip | works; 6507 came out as 6506 |

- The menu items show no key stroke. Whether a key can be given to them: not tested.
- The menu and the Inspector were not tried on track 2.
- **The sound has 0.1 dB steps.** The API keeps -12.34, the render has -12.30. Rendered: -0.05 gives 0.0, -0.06 gives -0.1,
  -0.16 gives -0.1, -0.25 gives -0.2. A knob step finer than 0.1 dB is not heard until it adds up.
- Undo: two sets made in one script went back with one Edit > Undo. Sets from separate calls: not tested.

## 2. Selection

- The API can read the timeline selection (`Timeline.GetSelectedClips`). It has no call that sets it.
- A mouse click on the clip selected it (track 1). Shift+V selected nothing; Edit > Select > Below stayed on the video clip.
- Putting an old selection back: no API way. By clicks only, not tried. The API way never touches the selection.

## 3. While playing

**Fairlight page**
- 20 sets on track 1: median 2.0 ms, max 16.9. Track 2: median 2.3, max 24.5. All read back exact.
- About 20 sets a second for 3 s: median 2 ms, max 24, playhead at 25 fps.
- In the sound: Resolve's own output was recorded through a process tap. Levels changed between -50 and -60 dBFS as set.
- The sound takes a new value only about every 0.51 s: changes landed at 4.705, 5.215, 6.240, 7.260, 8.285 s. Values set in
  between are skipped. Delay from set to sound: up to about 0.5 s, estimated from the playhead, not measured directly.
- Whether a Resolve setting changes this 0.5 s: unknown.

**Edit, Cut and Color pages**
- The scripting API does not answer while the timeline plays. Seen on all three pages, on Edit also with the video track off,
  and with playback started from the menu and with the space bar. It answers again within seconds after Stop.
- Cause, on Edit: a sample of Resolve shows playback running inside the main thread, in a loop that still serves the window.
- Side effect today: the router reports Resolve as BUSY for the whole playback on these pages.
- The Inspector slider does work there while playing: 4 of 4 changes were heard. It took 1.2 to 1.3 s each with the `macro`
  tool, only on the clip selected before; it does not follow the playhead. A faster own Accessibility client: not tested.
- The trim menu also worked while playing (3.0 and 9.6 s for one press), also only on the selected clip.

**Offline proof (render, peak in dBFS, tone -20.0):** set 0 / -6 / -12.34 / +6 dB, measured -20.0 / -26.0 / -32.3 / -14.0.

## 4. Which clip lies under the playhead on track N

`GetCurrentTimecode()` to a frame, then `GetItemListInTrack("audio", N)`, the item with `GetStart() <= frame < GetEnd()`.
- Parked: 0.6 ms median. Playing on Fairlight: 5 ms median, 40 max. Playing on Edit, Cut, Color: no answer.
- There is no direct call for audio (`GetCurrentVideoItem` is video only).

## 5. Reading

| What | Call | Parked, median (max) |
|---|---|---|
| playhead timecode | `GetCurrentTimecode()` | 0.08 ms (0.17) |
| timeline start and end | `GetStartFrame()`, `GetEndFrame()`; length = end - start | 0.21 ms (0.31) |
| In and Out | `GetMarkInOut()`; frames from the timeline start, empty when not set | 0.07 ms (0.13) |
| level of one clip | `GetProperties()["AudioVolume"]` | 0.20 ms (0.27) |
| 16 levels under the playhead, clip list read each time | all of the above | 14.5 ms (15.5) |
| 16 levels, clip list kept in memory | | 3.5 ms (4.3) |

In to Out: set 100 and 349, read back 100 and 349. S decides whether the distance is 249 or 250 frames; not checked against
Resolve's own duration field.

Playing on Fairlight, one full display read (timecode, 16 levels, In/Out, end; clip list in memory):

| Asked for | Got per second | One read, median (max) | Playhead speed |
|---|---|---|---|
| 10 a second | 9.1 | 44 ms (130) | 25.6 fps |
| 25 a second | 20.7 | 38 ms (152) | 25.0 fps |
| as fast as possible | 23.8 | 37 ms (82) | 24.8 fps |
| 25 a second plus a set each time | 8.5 | 110 ms (229) | 25.0 fps |

- Playback was not slowed: 24.8 to 25.6 fps in all phases, 25.2 with almost no polling. No hole in the recorded sound.
  Video frames dropped in the viewer: not measured.
- The road: `resolve-run` costs about 55 ms a call, HTTP `/run` 2 to 11 ms. The app should use HTTP.

## Proposal

1. Set and read by the API. Send only the newest value of each knob, at most 10 a second; steps of 0.1 dB.
2. Display: 10 a second parked and playing on Fairlight. Keep the clip list in memory, read it again about once a second.
3. Playing on Edit, Cut or Color: decision for S. Either the E16 mode plays on Fairlight, or the knob value is kept and set at Stop.

## What cannot be done, what is unknown

- Not possible by the API: anything while playing on Edit, Cut or Color; selecting a timeline clip.
- One stall, not explained: the first long Fairlight run made no level change for the whole playback (88 s). Two later
  runs that were polling when Play was pressed, at 100 and 10 a second, did not stall. The app needs a timeout for this.
- Not tested: his real projects (4K, multicam), clips with volume keyframes, multicam or compound audio, Resolve scripts started
  from inside Resolve.
- His hand: nothing is needed for these facts.

## State afterwards

BozicniKoncert is open again on Fairlight at 21:08:04:02. Its timeline fingerprint is the same, and its `Project.db` is
byte for byte the same as before (saved 09:35:25).
