// DaVinci Resolve Assistant (Mantra): one app for everything that automates DaVinci Resolve. Marko, 13.10.2026: "all the
// scripts related to Davinci Resolve need to go under one common software called Davinci Resolve Actions. In the
// future, we are going to store there many other actions ... So no multiple now things for Resolve. Everything comes
// under one umbrella application." Inside: PAGES, HD / UHD, IMPORT BUTTON (each on or off), and the ONE-BUTTON ACTIONS
// (scripts/actions.json). One word in the menu bar while Resolve runs, "EDT · HD", whose menu reaches all of it.
// v3 (19.10.2026, Marko: "In the top of every user interface, there will now be an on/off switch ... If I say on, I
// close it's on" and "please unify the position of the close button on every application. It's far upper right
// corner"): the first row is DAVINCI RESOLVE ASSISTANT  ON  OFF with the ✕ at its far right. OFF quits (the pages helper
// stops, the shortcuts and the import button's tap go with the app); ✕ (or the red button) closes the window only, every
// module keeps working. The star only opens it now.
// v4 (20.10.2026, Marko: "block JKL keys anywhere in the system, and it will use JKL keys to control the playhead in the
// Davinci Resolve remotely, being Davinci Resolve in focus or not"): the J K L module (JKL.swift), and its switch in the
// menu-bar word, so the letters come back in one click.
// v5 (22.10.2026, Marko: "Alt tick doesn't work to change my pages. Sometimes works, sometimes doesn't"): the shortcuts
// are caught by an event tap at the moment of the press (Common.swift), the pages helper no longer loses a command that
// arrived with another, and when Resolve's API cannot open a page Resolve's own ⇧2..⇧8 do. Every press is logged in
// ~/.config/resolve-assistant.log.
// v16 (30.10.2026, Marko: "If permissions are not set, it needs to have text in the top right"): PERMISSIONS on the ON / OFF row.
// v26 (21.12.2026, Marko: "Rename DaVinci Resolve Actions to DaVinci Resolve Assistant. Add a new option and a new tab
// called MultiCam"): the new name (bundle id, repository and ~/.config/resolve-actions.json keep the old one, so the
// permissions and settings stay), and MULTICAM: the G815's G1-G5 cut and switch angles (MultiCam.swift).
// v31 (24.12.2026, Marko: "please remove this checking of responding of DaVinci Resolve completely. I do not need it at
// all"): nothing here watches whether Resolve answers, says so, or restarts it.
import SwiftUI
import AppKit

final class Umbrella: NSObject, ObservableObject, NSMenuDelegate {
    let pages = PagesModule()
    let display = DisplayModule()
    let importer = ImportModule()
    let actions = ActionsModule()
    let jkl = JKLModule()
    let multicam = MultiCamModule()
    let e16 = E16Clip()          // the E16's knobs set clip levels (E16Clip.swift); always off at start: no app takes the E16 by itself
    @Published var on: [String: Bool] = [:]
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    override init() {
        super.init()
        let saved = SETTINGS.read()["modules"] as? [String: Bool] ?? [:]
        // first run: the modules that were on in the star's Lua apps stay on
        on = ["pages": saved["pages"] ?? true, "display": saved["display"] ?? true, "import": saved["import"] ?? true, "jkl": saved["jkl"] ?? true, "multicam": saved["multicam"] ?? false]
        let menu = NSMenu(); menu.delegate = self; item.menu = menu
        item.button?.toolTip = "DaVinci Resolve Assistant: the page and the resolution; click for everything"
        HoverCard.attach(to: item, autoPipe: true) { [weak self] in
            guard let self = self else { return HoverCard.Content(name: "DaVinci Resolve Assistant (Mantra)", what: "", state: "") }
            return HoverCard.Content(name: "DaVinci Resolve Assistant (Mantra)", what: "Pages, resolution, import, JKL and MultiCam on the G-keys for Resolve", state: (self.on.values.contains(true) ? "ON" : "OFF"), stateColor: .systemGreen, lines: ["Modules on: " + (self.on.filter { $0.value }.keys.sorted().joined(separator: ", ")), "Modules off: " + (self.on.filter { !$0.value }.keys.sorted().joined(separator: ", "))])
        }
        pages.onChange = { [weak self] in self?.paint() }
        display.onChange = { [weak self] in self?.paint() }
        ResolveWatch.shared.start()
        pages.setOn(on["pages"]!); display.on = on["display"]!; importer.setOn(on["import"]!); jkl.setOn(on["jkl"]!); multicam.setOn(on["multicam"]!)
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == BUNDLE else { return }
            self?.paint()
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self?.pages.resolveCame(); self?.display.read(); self?.paint() }   // the project needs a moment
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == BUNDLE else { return }
            self?.pages.resolveLeft(); self?.paint()
            // v19 (Marko, 4.11.2026: "Make sure this app starts with DaVinci Resolve and also closes with DaVinci Resolve"):
            // Resolve gone, this app goes too; the star (v14, row `with`) opens it again with the next Resolve
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if resolveApp() != nil { return }
                NSApp.terminate(nil)
            }
        }
        // every shortcut is his only while Resolve is in front
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
            if resolveFront() { HotKeys.shared.arm() } else { HotKeys.shared.disarm() }
        }
        e16.start(pages: pages)
        rebindKeys()
        if resolveApp() != nil { display.read() }
        paint()
        Updater.checkAtStart()
    }

    func setModule(_ k: String, _ v: Bool) {
        on[k] = v; SETTINGS.change { $0["modules"] = self.on }
        switch k { case "pages": pages.setOn(v); case "display": display.on = v; if v { display.read() }; case "jkl": jkl.setOn(v); case "multicam": multicam.setOn(v); default: importer.setOn(v) }
        rebindKeys(); paint()
    }
    func rebindKeys() { HotKeys.shared.set(pages.hotkeys() + display.hotkeys() + actions.keys()) }

    func paint() {
        let up = resolveApp() != nil
        item.isVisible = up
        var parts: [String] = []
        if on["pages"]! { parts.append(PAGE_CODE[pages.current] ?? "---") }
        if on["display"]! { parts.append(display.mode) }
        if on["multicam"]! { parts.append("MC") }      // v26: the G-keys are MULTICAM
        item.button?.title = parts.isEmpty ? "DR" : parts.joined(separator: " · ")
        objectWillChange.send()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ t: String, _ sel: Selector?, _ obj: Any? = nil, state: Bool = false) {
            let i = NSMenuItem(title: t, action: sel, keyEquivalent: ""); i.target = self; i.representedObject = obj
            i.state = state ? .on : .off; if sel == nil { i.isEnabled = false }; menu.addItem(i)
        }
        if on["pages"]! {
            add("PAGES", nil)
            for p in pages.ring { add("  " + (PAGE_NAME[p] ?? p), #selector(pickPage(_:)), p, state: p == pages.current) }
            add("  Previous page  (\(pages.hotkey))", #selector(prevPage))
            menu.addItem(.separator())
        }
        if on["display"]! {
            add("Switch to \(display.mode == "UHD" ? "HD" : "UHD")  (now \(display.mode))", #selector(switchHD))
            menu.addItem(.separator())
        }
        add("J K L → Resolve from anywhere", #selector(flipJKL), state: on["jkl"]!)
        add("MultiCam: G1 G2 cut to camera 1 2, G3 mode, G4 G5 switch to angle 1 2", #selector(flipMultiCam), state: on["multicam"]!)
        menu.addItem(.separator())
        add("ACTIONS", nil)
        for a in actions.list { add("  " + a.name + (actions.hotkeys[a.id].map { "  (\($0))" } ?? ""), #selector(runAction(_:)), a.id) }
        menu.addItem(.separator())
        add("Settings…", #selector(showSettings))
    }
    @objc func pickPage(_ i: NSMenuItem) { if let p = i.representedObject as? String { pages.open(p) } }
    @objc func prevPage() { pages.previous() }
    @objc func switchHD() { display.toggle() }
    @objc func flipJKL() { setModule("jkl", !on["jkl"]!) }
    @objc func flipMultiCam() { setModule("multicam", !on["multicam"]!) }
    @objc func runAction(_ i: NSMenuItem) { if let id = i.representedObject as? String, let a = actions.list.first(where: { $0.id == id }) { actions.run(a) } }
    @objc func showSettings() {
        NSApp.activate(ignoringOtherApps: true)
        if let w = NSApp.windows.first(where: { $0.title.contains("DaVinci Resolve Assistant") }) { w.makeKeyAndOrderFront(nil) }
        else { NSWorkspace.shared.open(Bundle.main.bundleURL) }    // v3: closed with ✕, the reopen makes it again
    }
}

// MARK: the window

// v9: the run's state, then one line per step: its mark, number and title, and what it is doing now
struct StepList: View {
    let phase: String; let rows: [StepRow]
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(phase).font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(phase.hasPrefix("FAILED") ? .red : phase == "DONE" ? GREEN : AMBER)
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(mark(r.state)) \(i + 1). \(r.title)").font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(color(r.state)).fixedSize(horizontal: false, vertical: true)
                    if !r.line.isEmpty || r.state == "waiting" {
                        Text(r.state == "waiting" ? "waits for NEXT STEP or PLAY" : r.line).font(.system(size: 11, design: .monospaced))
                            .foregroundColor(GREY).padding(.leading, 22).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04)).cornerRadius(6)
    }
    func mark(_ s: String) -> String {
        switch s { case "done": return "✓"; case "running": return "▶"; case "waiting": return "⏸"; case "stopped": return "■"; case "failed": return "✕"; default: return "○" }
    }
    func color(_ s: String) -> Color {
        switch s { case "done": return GREEN; case "running": return .white; case "waiting": return AMBER; case "failed": return .red; default: return GREY }
    }
}

struct ModuleHead: View {
    let title: String; let on: Bool; let set: (Bool) -> Void; var value: String = ""
    var body: some View {
        HStack {
            Text(title).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundColor(.white)
            Word(text: "ON", on: on) { set(true) }
            Word(text: "OFF", on: !on) { set(false) }
            Spacer()
            Text(value).font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundColor(AMBER)
        }
    }
}

struct KeyField: View {
    let placeholder: String; @State var text: String; let set: (String) -> Bool
    var body: some View {
        HStack {
            TextField(placeholder, text: $text).textFieldStyle(.roundedBorder).frame(width: 150).onSubmit { _ = set(text) }
            Word(text: "SET", on: false) { _ = set(text) }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var u: Umbrella
    @ObservedObject var pages: PagesModule
    @ObservedObject var display: DisplayModule
    @ObservedObject var importer: ImportModule
    @ObservedObject var actions: ActionsModule
    @ObservedObject var jkl: JKLModule
    @ObservedObject var multicam: MultiCamModule
    @State var openActions: Set<String> = []     // v13: the actions shown open (collapsed by default)
    @State var tab = (SETTINGS.read()["tab"] as? String).map { TABS.contains($0) ? $0 : "MODS" } ?? "ACTIONS"   // NAVIGATE / PROJECT of v8-v10 are MODS now
    var body: some View {
        VStack(spacing: 0) {
        // v3 (19.10.2026): ON / OFF first, above the scrolling modules; the ✕ at the far right closes the window only
        HStack(spacing: 4) {
            E16Switch(e16: u.e16)                       // first in the first row, as in every app that uses the E16
            Text("DAVINCI RESOLVE ASSISTANT").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundColor(.white)
            Text("v\(VERSION)").font(.system(size: 11, design: .monospaced)).foregroundColor(GREY).padding(.trailing, 6)     // v31: at the top
                .onTapGesture { NSWorkspace.shared.open(URL(string: RELEASES)!) }.help("The newest version")
            Word(text: "ON", on: true) {}.help("DaVinci Resolve Assistant runs")
            Word(text: "OFF", on: false) { NSApp.terminate(nil) }.help("Stop every module and quit")
                .axButton("Off", id: "off") { DispatchQueue.main.async { NSApp.terminate(nil) } }
            Spacer()
            TopWord()                                   // v17: TOP, green = above every window
            PermissionsWord()                           // v16: only while a permission is missing (Permissions.swift)
            CloseX(help: "Close the window (DaVinci Resolve Assistant stays ON)", id: "close") {
                (NSApp.keyWindow ?? NSApp.windows.first { $0.title.contains("DaVinci Resolve Assistant") })?.performClose(nil)
            }
        }.padding(.leading, 24).padding(.trailing, 12).padding(.top, 10).padding(.bottom, 4)
        // v8 (28.10.2026, Marko: "make a tab for Actions ... redesign the user interface for this application with tabs
        // and group different styles of working"): ACTIONS (the one-button jobs, in groups), NAVIGATE (pages, J K L),
        // PROJECT (HD / UHD, the import button). The tab is kept in resolve-actions.json.
        HStack(spacing: 2) {
            ForEach(TABS, id: \.self) { t in Word(text: t, on: tab == t) { tab = t; SETTINGS.change { $0["tab"] = t } } }
            Spacer()
        }.padding(.horizontal, 18).padding(.bottom, 4)
        Divider()
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Label10(text: "DAVINCI RESOLVE")
                    Spacer()
                    Text(resolveApp() == nil ? "NOT RUNNING" : "RUNNING").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundColor(resolveApp() == nil ? GREY : GREEN)
                }
                // v10 (28.10.2026, Marko: "Actions and Mods are two only tabs. Navigate and Projects are under Mods"):
                // ACTIONS is the one action; MODS is the mod actions, then the pages, J K L, HD / UHD and the import button
                if tab != "MULTICAM" {
                // THE ONE-BUTTON ACTIONS, v8: in groups, one per way of working
                HStack { Spacer(); Word(text: "INSTALL INTO RESOLVE'S MENU", on: false) { actions.installIntoResolve() } }
                // v12 (Marko, 29.10.2026: "Simplify action flow: just one action after the other, top of each other. A list
                // of actions so we understand what's going on without too much additional text"): one numbered row per
                // action, no sections, no paragraphs (the explanation is the name's tooltip); the running one shows its steps
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(actions.inTab(tab).enumerated()), id: \.element.id) { n, a in
                        let mine = actions.live && actions.running == a.id
                        // v13 (Marko, 29.10.2026: "The list can be collapsed by default ... If the user clicks on the name of
                        // the action, the whole action list is uncollapsed"): the name alone; a click opens its controls and
                        // its steps; a running action stays open
                        let open = openActions.contains(a.id) || mine
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(open ? "▾" : "▸").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundColor(GREY).frame(width: 12)
                                Text("\(n + 1)").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundColor(GREY)
                                Text(a.name.uppercased()).font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundColor(mine ? GREEN : .white).fixedSize(horizontal: false, vertical: true)
                                    .help(a.about ?? "")
                                Spacer()
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { if openActions.contains(a.id) { openActions.remove(a.id) } else { openActions.insert(a.id) } }
                            if open {
                                HStack(spacing: 6) {
                                    Word(text: "▶ PLAY", on: mine && actions.mode == "play") { actions.play(a) }
                                    Word(text: "⏭ NEXT", on: mine && actions.mode == "step") { actions.next(a) }
                                    Word(text: "■ STOP", on: false) { actions.stop(a) }.opacity(mine ? 1 : 0.4)
                                    Word(text: "↻", on: false) { actions.restart(a) }.help("RESTART")
                                    Spacer()
                                    KeyField(placeholder: "shortcut", text: actions.hotkeys[a.id] ?? "") { let ok = actions.setHotkey(a, $0); u.rebindKeys(); return ok }
                                        .fixedSize()
                                }.padding(.leading, 30)
                                if actions.running == a.id && !actions.rows.isEmpty {
                                    StepList(phase: actions.phase, rows: actions.rows).padding(.leading, 30)
                                } else {
                                    VStack(alignment: .leading, spacing: 2) {
                                        ForEach(Array((a.steps ?? [a.name]).enumerated()), id: \.offset) { k, t in
                                            Text("\(k + 1). \(t)").font(.system(size: 11, design: .monospaced)).foregroundColor(GREY)
                                        }
                                    }.padding(.leading, 30)
                                }
                            }
                        }
                        Divider()
                    }
                }
                if !actions.said.isEmpty { Text(actions.said).font(.system(size: 12, design: .monospaced)).foregroundColor(AMBER).fixedSize(horizontal: false, vertical: true) }
                }
                if tab == "MULTICAM" {
                Divider()
                // v26 (21.12.2026): MULTICAM, the G815's G1–G5 in Resolve's multicam (MultiCam.swift)
                VStack(alignment: .leading, spacing: 8) {
                    ModuleHead(title: "MULTICAM", on: u.on["multicam"]!, set: { u.setModule("multicam", $0) },
                               value: multicam.modeOn == true ? "MODE ON" : multicam.modeOn == false ? "MODE OFF" : "")
                    Small(text: "While it is ON and Resolve is in front: G1 cuts to camera 1, G2 cuts to camera 2, G3 is multicam mode on and off. Park the playhead on a clip: G4 switches it to angle 1, G5 to angle 2, without a cut. Each key sends a Resolve shortcut from your own preset (⌃⌥⌘ Num 1 and 2, ⌘⌥⌃⇧ 3, Num 1 and 2), also during playback. Keep both viewers open. Click a row to try it.")
                    ForEach(MULTICAM_KEYS, id: \.key) { k in
                        HStack(spacing: 8) {
                            Text("G\(k.key)").font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundColor(multicam.lastKey == k.key ? GREEN : AMBER).frame(width: 30, alignment: .leading)
                            Word(text: k.name, on: multicam.lastKey == k.key) { multicam.press(k.key) }.help(k.what)
                                .axButton(k.name, id: "multicam-g\(k.key)") { multicam.press(k.key) }
                            Spacer()
                        }
                    }
                    if NSRunningApplication.runningApplications(withBundleIdentifier: "community.auroville.g815lights").isEmpty {
                        Text("G815 Lights is not running: the G-keys reach nobody (the rows here still work).")
                            .font(.system(size: 11)).foregroundColor(AMBER).fixedSize(horizontal: false, vertical: true)
                    }
                    if !multicam.said.isEmpty { Small(text: multicam.said) }
                }
                }
                if tab == "MODS" {
                Divider()
                // PAGES
                VStack(alignment: .leading, spacing: 8) {
                    ModuleHead(title: "PAGES", on: u.on["pages"]!, set: { u.setModule("pages", $0) }, value: (PAGE_NAME[pages.current] ?? pages.current).uppercased())
                    if u.on["pages"]! {
                        HStack(spacing: 0) {
                            Label10(text: "THE RING ")
                            ForEach(ORDER, id: \.self) { pg in
                                Word(text: PAGE_CODE[pg]!, on: pages.ring.contains(pg)) {
                                    var r = pages.ring; if r.contains(pg) { r.removeAll { $0 == pg } } else { r.append(pg) }; pages.saveRing(r)
                                }
                            }
                        }
                        HStack { Label10(text: "SHORTCUT"); KeyField(placeholder: PAGES_HOTKEY, text: pages.hotkey) { let ok = pages.setHotkey($0); u.rebindKeys(); return ok } }
                        Word(text: "PREVIOUS PAGE NOW", on: false) { pages.previous() }
                        Small(text: "Hold ⌥ and tap ` in Resolve to walk the ring (⇧ back), let go to open. Helper: \(pages.helperState)")
                        if !pages.said.isEmpty { Small(text: pages.said) }
                    }
                }
                Divider()
                // J K L
                VStack(alignment: .leading, spacing: 8) {
                    ModuleHead(title: "J K L", on: u.on["jkl"]!, set: { u.setModule("jkl", $0) }, value: "→ RESOLVE")
                    if u.on["jkl"]! {
                        Small(text: "J, K and L (alone or with ⇧) play, stop and shuttle Resolve from any app; that app never sees them. Resolve takes the focus for them without coming forward and gives it back \(String(format: "%.1f", FOCUS_BACK)) s after the last one, or at once on any other key. With ⌘ ⌃ ⌥ they stay normal letters.")
                        if !jkl.tapOK {
                            Text("Accessibility: not allowed yet. System Settings → Privacy & Security → Accessibility → DaVinci Resolve Assistant (Mantra) on.")
                                .font(.system(size: 11)).foregroundColor(AMBER).fixedSize(horizontal: false, vertical: true)
                        }
                        if !jkl.said.isEmpty { Small(text: jkl.said) }
                    }
                }
                Divider()
                // HD / UHD
                VStack(alignment: .leading, spacing: 8) {
                    ModuleHead(title: "HD / UHD", on: u.on["display"]!, set: { u.setModule("display", $0) }, value: display.mode)
                    if u.on["display"]! {
                        HStack { Word(text: "SWITCH NOW", on: false) { display.toggle() }.axButton("Switch now", id: "hd-switch") { display.toggle() }
                                 Word(text: "READ AGAIN", on: false) { display.read() }.axButton("Read again", id: "hd-read") { display.read() } }
                        HStack { Label10(text: "SHORTCUT"); KeyField(placeholder: "ctrl+alt+cmd+U", text: display.hotkey) { let ok = display.setHotkey($0); u.rebindKeys(); return ok } }
                        if !display.said.isEmpty { Small(text: display.said) }
                    }
                }
                Divider()
                // IMPORT BUTTON
                VStack(alignment: .leading, spacing: 8) {
                    ModuleHead(title: "IMPORT BUTTON", on: u.on["import"]!, set: { u.setModule("import", $0) }, value: "BUTTON \(importer.button) → \(importer.keys.uppercased())")
                    if u.on["import"]! {
                        HStack { Word(text: importer.learning ? "PRESS IT NOW…" : "LEARN THE BUTTON", on: importer.learning) { importer.learn() }
                                 Label10(text: "KEYS"); KeyField(placeholder: "cmd+I", text: importer.keys) { importer.setKeys($0); return true } }
                        if !importer.tapOK {
                            Text("Accessibility: not allowed yet. System Settings → Privacy & Security → Accessibility → DaVinci Resolve Assistant (Mantra) on.")
                                .font(.system(size: 11)).foregroundColor(AMBER).fixedSize(horizontal: false, vertical: true)
                        }
                        if !importer.said.isEmpty { Small(text: importer.said) }
                    }
                }
                Divider()
                Small(text: "Removed on 24.12.2026 (v31): the check whether Resolve responds, with its message, voice and restart. Marko: \"Please remove this checking of responding of DaVinci Resolve completely. I do not need it at all.\"")
                }
            }
            .padding(24)
        }
        }
        .frame(minWidth: 560, idealWidth: 640, maxWidth: .infinity, minHeight: 480, idealHeight: 760, maxHeight: .infinity).background(INK).preferredColorScheme(.dark)
    }
}

let TABS = ["ACTIONS", "MODS", "MULTICAM"]

// made after launch: a status item needs a running NSApplication
let UMBRELLA = Umbrella()

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        _ = UMBRELLA
        // v16: never a request at login (--login); the PERMISSIONS word waits in the window
        let atLogin = CommandLine.arguments.contains("--login")
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: !atLogin] as CFDictionary)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    // v3 (19.10.2026): the reopen (the star's row, the Dock) brings the window back, or lets the WindowGroup make a new one
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        let ws = s.windows.filter { $0.title.contains("DaVinci Resolve Assistant") && ($0.isMiniaturized || $0.isVisible) }
        if ws.isEmpty { return true }
        for w in ws { w.deminiaturize(nil); w.makeKeyAndOrderFront(nil) }
        s.activate(ignoringOtherApps: true)
        return false
    }
    func applicationWillTerminate(_ n: Notification) { UMBRELLA.e16.quit(); UMBRELLA.pages.stopHelper() }
}

@main struct DaVinciResolveActions: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        WindowGroup("DaVinci Resolve Assistant (Mantra)") {
            SettingsView(u: UMBRELLA, pages: UMBRELLA.pages, display: UMBRELLA.display, importer: UMBRELLA.importer, actions: UMBRELLA.actions, jkl: UMBRELLA.jkl, multicam: UMBRELLA.multicam)
        }.windowResizability(.contentMinSize)
    }
}
