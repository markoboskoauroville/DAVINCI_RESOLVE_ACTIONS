// Run by test_e16_knobs.sh together with app/E16Knobs.swift.
import Foundation

let APP_NAME = "E16 test"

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

// KNOB 16 = playback: its state and its colour on the wire. No level, no reset.
check(E16_PLAY_KNOB == 16 && !e16Resets(control: 15) && e16Resets(control: 0), "knob 16 leaves the reset")
check((0..<16).filter { e16SetsLevel(control: $0) } == Array(0..<14), "knobs 15 and 16 set no level")

func wire(_ s: E16State) -> [Int] { E16Message.wire(e16Ring(s, led: 1)) }
check(E16_COLOURS[.play] == 0x33D17A, "on is green")
check(wire(.play) == [25, 104, 61, 16383, 0], "play: the play colour is sent, the whole ring")
check(wire(.stop) != wire(.play) && wire(.stop) == [114, 36, 38, 16383, 0], "stop: the stop colour is sent")
check(Set(E16State.allCases.map { E16_COLOURS[$0] ?? 0 }).count == E16State.allCases.count && !E16_COLOURS.values.contains(0), "every state its own colour")
check(E16State.allCases.allSatisfy { $0.rawValue.count <= 4 }, "4 characters on the E16's screen")
check(E16Message.wire(e16Ring(.play, led: 0)).prefix(3) == [0, 0, 0], "lights off: dark")

// KNOB 16 = J K L (Marko, 25.12.2026: "Backwards is pressing J multiple times. Pressing on the knob is a K, and L forward is
// turning clockwise"): the events of the knob in, the keys for Resolve out
var t = E16Transport()
var sentKeys: [String] = []
func turn16(_ step: Int, _ at: Double) { if let k = t.turn(step, at: at) { sentKeys.append(k.rawValue) } }
func press16(_ at: Double) { sentKeys.append(t.press(at: at).rawValue) }
func keysOf(_ what: () -> Void) -> [String] { sentKeys = []; what(); return sentKeys }
check(t.state == nil && t.word == "", "nothing known before Resolve answers")
for n in 1...5 {
    let t0 = Double(n) * 100
    check(keysOf { for i in 0..<n { turn16(-1, t0 + Double(i) * 0.25) } } == Array(repeating: "J", count: n), "\(n) steps left = \(n) J")
    check(t.state == .reverse && t.step == n, "the ring: reverse, step \(n)")
    check(keysOf { press16(t0 + 50) } == ["K"] && t.state == .stop && t.step == 0, "a press = one K, a stop")
    check(keysOf { for i in 0..<n { turn16(1, t0 + 60 + Double(i) * 0.25) } } == Array(repeating: "L", count: n), "\(n) steps right = \(n) L")
    check(t.state == .play && t.step == n, "the ring: forward, step \(n)")
    press16(t0 + 90)
}
check(keysOf { press16(700); press16(700.05); press16(701) } == ["K", "K", "K"] && t.state == .stop, "a press is always K: it never starts to play")
check(keysOf { turn16(8, 710) } == ["L"] && keysOf { turn16(-8, 711) } == ["J"], "the size of a message is the E16's acceleration: one key")
check(t.state == .reverse && t.step == 1, "the other direction begins at step 1")
press16(719)
check(keysOf { for i in 0..<30 { turn16(3, 720 + Double(i) * 0.033) } }.count == 5, "a fast turn, 30 messages in a second: 5 L, not 30")
check(keysOf { press16(721.0); turn16(1, 721.05); turn16(-1, 721.15) } == ["K"] && t.state == .stop, "the knob moves a little under the press: the stop stays")
check(keysOf { turn16(0, 730) } == [], "no step, no key")
check(keysOf { for i in 0..<9 { turn16(1, 740 + Double(i)) } }.count == 9 && t.step == E16_SPEEDS, "the ring is full at the last step")

// the ring and the words
func ring16(_ keys: [Int]) -> (Ring, String) {
    t = E16Transport(); _ = t.press(at: 1)
    for (i, k) in keys.enumerated() { _ = t.turn(k, at: 2 + Double(i)) }
    return (t.ring(led: 1)!, t.word)
}
check(E16Message.wire(ring16([]).0) == wire(.stop) && ring16([]).1 == "STOP", "stop: the whole ring, red")
check(ring16([1]).1 == "PLAY" && ring16([1, 1]).1 == "L 2" && ring16([-1]).1 == "J 1" && ring16([-1, -1, -1]).1 == "J 3", "the words")
check(ring16([1]).0.amount < ring16([1, 1]).0.amount && ring16([-1]).0.amount == ring16([1]).0.amount, "more keys, more ring")
check(Array(E16Message.wire(ring16([-1]).0).prefix(3)) == Array(wire(.reverse).prefix(3)) && wire(.reverse) != wire(.play), "reverse has its own colour")
check(E16Transport().ring(led: 1) == nil, "not known: dark")

// what Resolve says corrects it
t = E16Transport()
t.look(frame: 100, at: 1.0); t.look(frame: 100, at: 1.2)
check(t.state == .stop, "the playhead stands")
_ = t.turn(1, at: 2.0); t.look(frame: 100, at: 2.1)
check(t.state == .play, "Resolve has not started yet: no flicker")
t.look(frame: 110, at: 2.6); t.look(frame: 115, at: 2.8); t.look(frame: 120, at: 3.0)
check(t.state == .play && t.step == 1, "it plays")
_ = t.press(at: 3.1); t.look(frame: 122, at: 3.7); t.look(frame: 122, at: 3.9)
check(t.state == .stop, "it stands")
t.look(frame: 127, at: 4.1); t.look(frame: 132, at: 4.3)
check(t.state == .play && t.step == 1, "played with his space bar on Fairlight")
t.look(frame: 125, at: 4.5); t.look(frame: 118, at: 4.7)
check(t.state == .reverse && t.step == 1, "backwards with his own J")
t.look(frame: 118, at: 4.9)
check(t.state == .stop && t.step == 0, "stopped by hand")
t.look(frame: 900, at: 5.1); t.look(frame: 900, at: 5.3)
check(t.state == .stop, "one jump is not playing")
t.noAnswer()
check(t.state == .play, "Resolve goes silent without a key: it plays on Edit, Cut or Color")
_ = t.press(at: 6.0); t.noAnswer()
check(t.state == .stop, "K on Edit, Resolve still silent: the key counts")
t.look(frame: 1200, at: 8.0); t.look(frame: 1200, at: 8.2)
_ = t.turn(-1, at: 9.0); _ = t.turn(-1, at: 9.3); t.look(frame: 1200, at: 9.4); t.noAnswer()
check(t.state == .reverse && t.step == 2, "backwards on Edit: silence does not make it forward")

// KNOB 15 = the page navigator, against a made-up Resolve: the page it is on, and every OpenPage it gets
final class FakeResolve {
    var page = "edit", opened: [String] = []
    func OpenPage(_ p: String) { page = p; opened.append(p) }
}
let fake = FakeResolve()
let hisBar = e16Bar(["edit", "color", "fairlight", "deliver"])      // his page bar, 25.12.2026
var n15 = E16PageKnob()
func looks() { n15.resolve(E16State(page: fake.page)) }
func opens() { if let p = n15.take() { fake.OpenPage(p.page) }; looks() }
func turnTo(_ step: Int, _ want: String, _ what: String) { _ = n15.turn(step, bar: hisBar); opens(); check(fake.page == want && n15.state?.page == want, what) }
func pressTo(_ want: String, _ what: String) { _ = n15.press(); opens(); check(fake.page == want && n15.state?.page == want, what) }

check(E16_PAGE_KNOB == 15 && !e16Resets(control: 14) && !e16SetsLevel(control: 14), "knob 15: no reset, no level")
check(E16_PAGES.map(\.page) == ["media", "photo", "cut", "edit", "fusion", "color", "fairlight", "deliver"], "Resolve 21.2.2's own order, by its API names")
check(e16Bar(["photo", "edit", "media"]).map(\.page) == ["media", "photo", "edit"], "the bar in Resolve's order, whatever order it is read in")
check(e16Bar([]) == E16_PAGES, "bar not known: every page")
check(!n15.turn(1, bar: hisBar) && !n15.press() && n15.take() == nil, "page not known: nothing")
looks()
pressTo("fairlight", "press on Edit = Fairlight")
pressTo("edit", "press on Fairlight = Edit")
turnTo(1, "color", "right from Edit = Color, Fusion is not in his bar")
pressTo("edit", "press on any other page = Edit")
turnTo(1, "color", "right"); turnTo(1, "fairlight", "Color -> Fairlight"); turnTo(1, "deliver", "Fairlight -> Deliver")
var calls = fake.opened.count
turnTo(1, "deliver", "the last page: it stops")
check(fake.opened.count == calls, "nothing is opened at the end")
turnTo(-1, "fairlight", "left"); turnTo(-1, "color", "left"); turnTo(-1, "edit", "left")
calls = fake.opened.count
turnTo(-1, "edit", "the first page: it stops")
check(fake.opened.count == calls, "nothing is opened at the start")
turnTo(8, "color", "a fast message (8) is one page, not eight")
turnTo(-8, "edit", "and back")
// three messages before the first page is opened: only the last page is, and the ring is there already
calls = fake.opened.count
_ = n15.turn(1, bar: hisBar); _ = n15.turn(1, bar: hisBar); looks(); _ = n15.turn(1, bar: hisBar)
check(n15.state == .deliver, "the ring runs ahead of Resolve")
opens(); check(fake.opened.count == calls + 1 && fake.page == "deliver", "one OpenPage for a quick turn")
fake.page = "cut"; looks()                                      // opened by hand, not in his bar
turnTo(1, "edit", "right from a page outside the bar: the next one in it")
fake.page = "cut"; looks(); calls = fake.opened.count
turnTo(-1, "cut", "left of it there is none")
check(fake.opened.count == calls, "nothing opened")

// each page its own colour, told apart from every other state, and a page change sends it
func apart(_ a: E16State, _ b: E16State) -> Int { zip(e16RGB(E16_COLOURS[a]!), e16RGB(E16_COLOURS[b]!)).map { abs($0 - $1) }.reduce(0, +) }
for a in E16State.allCases { for b in E16State.allCases where a != b { check(apart(a, b) >= 100, "\(a) and \(b) look alike") } }
fake.page = "edit"; looks()
var sentColours: [[Int]] = [wire(n15.state!)]
for _ in 0..<3 { _ = n15.turn(1, bar: hisBar); opens(); sentColours.append(wire(n15.state!)) }
check(sentColours == [.edit, .color, .fairlight, .deliver].map(wire) && Set(sentColours).count == 4, "a page change sends its colour")

// a level is never touched by control 15: its track has no knob
check((0..<16).filter { e16SetsLevel(control: $0) }.map(e16Track).sorted() == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 14, 15], "tracks 12 and 16 have no knob")

// THE TIMECODE, top middle of the E16's screen: live as Resolve says it, counted by the clock while Resolve is silent
func screen(_ m: [UInt8]) -> [String] {                         // the bytes sent -> the title and the 16 cells
    let body = Array(m.dropFirst(E16Message.header.count + 2).dropLast())
    var raw: [UInt8] = []
    for i in stride(from: 0, to: body.count, by: 8) {
        for (k, b) in body[(i + 1)..<min(i + 8, body.count)].enumerated() { raw.append(b | (body[i] >> UInt8(k) & 1) << 7) }
    }
    let s = raw.map { String(UnicodeScalar($0)) }.joined()
    return [String(s.prefix(16))] + (0..<16).map { n in String(s.dropFirst(16 + n * 4).prefix(4)) }
}
var tc = E16Timecode()
check(tc.text(at: 1) == "", "nothing known: nothing shown")
tc.answer(frame: 90000, rate: 25, drop: false, end: 90500, at: 10)
tc.plays(false, at: 10)
check(tc.text(at: 99) == "01:00:00:00", "parked: it stands")
let sentScreen = screen(E16Message.labels(title: e16Title(tc.text(at: 99)), labels: ["-5.0", "", "+3.2"]))
check(sentScreen[0] == "  01:00:00:00   ", "in the middle of the 15 characters that are seen")
check(sentScreen[1] == "-5.0" && sentScreen[3] == "+3.2", "the levels keep their places")
tc.plays(true, at: 20)                                          // knob 16 on Edit, Resolve goes silent
var seen: [String] = []
for i in 0...200 { let x = tc.text(at: 20 + Double(i) * 0.05); if x != seen.last { seen.append(x) } }
check(seen.last == "01:00:10:00" && seen == seen.sorted() && seen.count > 150, "10 s of play: the frames count, \(seen.count) values")
check(tc.text(at: 100) == "01:00:19:24", "never behind the end of the timeline")
tc.plays(false, at: 24)
check(tc.text(at: 60) == "01:00:04:00", "stopped by the knob, Resolve still silent: it stands")
tc.answer(frame: 90103, rate: 25, drop: false, end: 90500, at: 61)
check(tc.text(at: 61) == "01:00:04:03", "Resolve is back: its own number")
tc.plays(true, at: 61); tc.answer(frame: 90106, rate: 25, drop: false, end: 90500, at: 61.1)
check(tc.text(at: 61.2) == "01:00:04:06", "Fairlight: as read, nothing added")
tc.answer(frame: 95000, rate: 25, drop: false, end: 90500, at: 70); tc.plays(false, at: 70)
check(tc.text(at: 71) == "01:03:20:00", "parked behind the end")
check(e16Timecode(1800, rate: 29.97, drop: true) == "00:01:00;02" && e16Timecode(17982, rate: 29.97, drop: true) == "00:10:00;00", "drop frame")
check(e16Timecode(86400, rate: 23.976, drop: false) == "01:00:00:00", "23.976")

// J and faster L on a silent page: the speed is not known, so nothing is counted; it stands, marked, until Resolve answers
var sh = E16Timecode(), sp = E16Transport()
sh.answer(frame: 90000, rate: 25, drop: false, end: 90500, at: 10)
_ = sp.turn(-1, at: 10); sh.follow(sp, at: 10)
check(sh.readout(at: 15) == E16Readout(text: "01:00:00:00", counted: true), "J: the last known place, marked")
_ = sp.press(at: 16); sh.follow(sp, at: 16)
check(sh.readout(at: 17).counted, "K after it: still marked")
sh.answer(frame: 89900, rate: 25, drop: false, end: 90500, at: 18); sh.follow(sp, at: 18)
check(sh.readout(at: 19) == E16Readout(text: "00:59:56:00", counted: false), "Resolve is back: read")
_ = sp.turn(1, at: 20); sh.follow(sp, at: 20)
check(sh.text(at: 22) == "00:59:58:00", "one L = play: counted as before")
_ = sp.turn(1, at: 22); sh.follow(sp, at: 22)
check(sh.readout(at: 30) == E16Readout(text: "00:59:58:00", counted: true), "a second L: it stands where the counting ended")

// THE WINDOW'S STATUS shows the E16's own value: one readout for both, marked when it is counted and not read
var st = E16Timecode()
func both(_ t: Double) -> (status: String, device: String, counted: Bool) {
    let r = st.readout(at: t)
    let top = screen(E16Message.labels(title: r.title, labels: []))[0]
    return (r.text, top.trimmingCharacters(in: CharacterSet(charactersIn: " \0")), r.counted)
}
check(both(1) == ("", "", false), "status: nothing known, nothing shown")
st.answer(frame: 69347, rate: 25, drop: false, end: 90500, at: 10)
check(both(10) == ("00:46:13:22", "00:46:13:22", false), "status = E16, read from Resolve")
st.plays(true, at: 20)
check(both(20.2).counted == false, "a young answer is a read one")
check(both(22) == ("00:46:15:22", "00:46:15:22", true), "silent while it plays: status = E16, counted")
st.plays(false, at: 23)
check(both(60) == ("00:46:16:22", "00:46:16:22", true), "stopped, still silent: it stays counted")
st.answer(frame: 69423, rate: 25, drop: false, end: 90500, at: 61)
check(both(61) == ("00:46:16:23", "00:46:16:23", false), "Resolve is back: read again")

// USB (1) and Bluetooth (2) bring the same press and turn: once; one gate for both, so a late copy never undoes the other
var g = TurnGate()
check(g.accepts(1, 5, at: 10.00) && !g.accepts(2, 5, at: 10.03), "one press on two sources")
check(g.accepts(1, 5, at: 10.10) && !g.accepts(2, 5, at: 10.13), "the turn after it")
check(g.accepts(2, 6, at: 10.13) && g.accepts(2, 5, at: 10.40), "another knob, and later the other source alone")

check([-12.34, -5.04, 0.04, -0.04, 3.2, 12.6, -100].map(e16Cell) == ["-12", "-5.0", "+0.0", "+0.0", "+3.2", "+13", "-100"], "4 characters")
print("knobs: ALL PASSED")
