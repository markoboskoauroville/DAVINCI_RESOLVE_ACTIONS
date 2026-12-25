// Run by test_e16_knobs.sh together with app/E16Knobs.swift.
import Foundation

func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL  \(what)"); exit(1) } }

// the field as he sees it (screen on top): the tracks run down the columns; the controls are numbered along the rows
let field = [[1, 5, 9, 13], [2, 6, 10, 14], [3, 7, 11, 15], [4, 8, 12, 16]]
for r in 0..<4 { for c in 0..<4 { check(e16Track(control: r * 4 + c) == field[r][c], "row \(r + 1) column \(c + 1)") } }

func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.0001 } ?? false }

var k = E16Knobs()
check(k.answer(timeline: "A", levels: [-20, nil, -5, 29.9, 0, -99.9]) == false, "the first timeline is not a change")
check(k.turn(track: 1, 3) && k.turn(track: 6, -2) && k.turn(track: 1, 1), "two knobs at once")
check(!k.turn(track: 7, 1) && !k.turn(track: 16, 5), "a track the timeline does not have")
check(near(k.shown(1), -19.6) && near(k.shown(6), -100) && near(k.shown(3), -5), "shown with the steps on their way")
check(k.shown(2) == nil && k.shown(7) == nil, "no clip and no track: nothing shown")
check(k.take() == "1:0.4,6:-0.2", "both go out in one call")
check(!k.turned, "nothing waits")
check(k.turn(track: 1, 1) && near(k.shown(1), -19.5), "a turn during the call is added")
k.giveBack(landed: [1])                                         // the end of the call was unknown: track 1 landed, track 6 not
check(k.take() == "1:0.1,6:-0.2", "only what did not land goes out again")
k.giveBack(landed: [])
check(k.take() == "1:0.1,6:-0.2", "nothing landed: all again")
_ = k.answer(timeline: "A", levels: [-19.5, nil, -5, 30, 0, -100])
check(near(k.shown(1), -19.5) && k.take() == "", "after the answer nothing is on its way")
_ = k.turn(track: 3, 5)
check(k.answer(timeline: "B", levels: [-1]) && !k.turned, "kept steps belong to their timeline")

// a press = 0.0 dB on the knob's track
var p = E16Knobs()
_ = p.answer(timeline: "A", levels: [-20, nil, -5])
check(p.press(track: 1) && p.turned && near(p.shown(1), 0) && p.take() == "1:=0.0", "a press sets 0.0")
check(near(p.shown(1), 0), "shown at 0.0 while the call runs")
_ = p.answer(timeline: "A", levels: [0, nil, -5])
check(!p.turned && p.take() == "" && near(p.shown(1), 0), "the press goes out once")
check(!p.press(track: 4) && !p.turned, "a press on a track the timeline does not have")
check(p.press(track: 2) && p.shown(2) == nil, "no clip: nothing shown, the script sets nothing")
_ = p.take(); _ = p.answer(timeline: "A", levels: [0, nil, -5])
_ = p.turn(track: 3, 7); _ = p.press(track: 3)
check(near(p.shown(3), 0) && p.take() == "3:=0.0", "turns that wait are dropped by the press")
_ = p.answer(timeline: "A", levels: [0, nil, -5])
_ = p.turn(track: 3, 7); _ = p.take(); _ = p.press(track: 3)     // the turn is in the call that runs
check(near(p.shown(3), 0), "shown at 0.0 over a turn on its way")
p.giveBack(landed: [])                                          // it never landed: it must not come back after the press
check(p.take() == "3:=0.0", "the press wins over a turn that comes back")
_ = p.turn(track: 3, 2)
check(near(p.shown(3), 0.2), "a turn after the press counts from 0.0")
p.giveBack(landed: [])
check(p.take() == "3:=0.2", "press not landed, turn after it: one level")
_ = p.turn(track: 3, 1); p.giveBack(landed: [3])
check(p.take() == "3:0.1", "press landed: only the later turn goes out")
_ = p.answer(timeline: "A", levels: [0, nil, 0.3])
_ = p.press(track: 3)
check(p.answer(timeline: "B", levels: [-1, -1, -1]) && !p.turned, "a kept press belongs to its timeline")

// the table of knobs without the reset (numbers as on the device)
check((0..<16).allSatisfy { e16Resets(control: $0) == !E16_NO_RESET.contains($0 + 1) }, "the table is used")
check(!e16Resets(control: 15, without: [15, 16]) && !e16Resets(control: 14, without: [15, 16]) && e16Resets(control: 13, without: [15, 16]), "15 and 16 left out")

// USB (1) and Bluetooth (2) bring the same press and turn: once; one gate for both, so a late copy never undoes the other
var g = TurnGate()
check(g.accepts(1, 5, at: 10.00) && !g.accepts(2, 5, at: 10.03), "one press on two sources")
check(g.accepts(1, 5, at: 10.10) && !g.accepts(2, 5, at: 10.13), "the turn after it")
check(g.accepts(2, 6, at: 10.13) && g.accepts(2, 5, at: 10.40), "another knob, and later the other source alone")

check([-12.34, -5.04, 0.04, -0.04, 3.2, 12.6, -100].map(e16Cell) == ["-12", "-5.0", "+0.0", "+0.0", "+3.2", "+13", "-100"], "4 characters")
print("knobs: ALL PASSED")
