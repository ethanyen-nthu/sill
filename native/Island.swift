// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices

/// The control center behind the camera notch. Closed, it draws nothing at all.
@MainActor
final class Island: NSObject, NSWindowDelegate {
    private enum Mode { case away, notice, open }
    let host = WebHost(page: "island.html", id: "island", clear: true)
    private let window = QuietPanel(size: NSSize(width: 740, height: 420))
    private var mode = Mode.away
    private var round = 0
    private var height: CGFloat = 420
    private var width: CGFloat = 740
    private var news: Timer?
    private var near = 0
    private var far = 0
    private var steps = 0
    private var under = false
    private var dragSeen = NSPasteboard(name: .drag).changeCount
    /// Reasons to stay open while the pointer is elsewhere: typing, a shortcut, or a file on its way.
    private var holds: Set<String> = []
    private static let noticeSize = NSSize(width: 420, height: 96)
    var showing: Bool { mode == .open }
    private static let high = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
    /// Dragged files have a layer of their own, and a window above it is never offered them. Still above the menu bar.
    private static let low = NSWindow.Level(rawValue: 101)

    override init() {
        super.init()
        // One step above full-screen lyrics and other notch apps, so an open island is never under them.
        window.above = true
        window.level = Island.high
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.contentView = host.holder
        window.delegate = self
        host.window = window
        host.view.takesFiles = { [weak self] paths in self?.keep(paths) }
        host.view.dragging = { [weak self] on in
            self?.hold("drag", on)
            self?.window.level = on ? Island.low : Island.high
            if let window = self?.window { if on { Above.lower(window) } else { Above.lift(window) } }
            // Dropping it elsewhere may have moved it, and then it is no longer here.
            if !on { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.forgetMoved() } }
        }
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name(name), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.songChanged() } }
        }
        sync()
    }

    // MARK: Settings

    private static var settings: [String: Any] { Store.shared.dict("island") }
    /// Until someone chooses, it is on for Macs with a notch only.
    static var on: Bool { settings["on"] as? Bool ?? (NSScreen.screens.contains { notch(of: $0) != nil }) }
    private static func wants(_ alert: String) -> Bool { (settings["alerts"] as? [String: Any])?[alert] as? Bool ?? (alert != "music") }

    func sync() {
        Pointer.leave("island")
        news?.invalidate()
        news = nil
        MediaKeys.sync()
        guard Island.on else { hide(); rest(); return }
        Pointer.follow("island") { [weak self] in self?.watch() }
        let news = Timer(timeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        news.tolerance = 1
        RunLoop.main.add(news, forMode: .common)
        self.news = news
    }

    // MARK: Where it is

    /// The camera notch, in screen coordinates, or nil on a display without one.
    static func notch(of screen: NSScreen) -> NSRect? {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 else { return nil }
        return notch(frame: screen.frame, left: left, right: right, inset: screen.safeAreaInsets.top)
    }

    static func notch(frame: NSRect, left: NSRect, right: NSRect, inset: CGFloat) -> NSRect? {
        let rect = NSRect(x: left.maxX, y: frame.maxY - inset, width: right.minX - left.maxX, height: inset)
        return rect.width > 40 ? rect : nil
    }

    /// Without a notch, the very top edge in the middle does the same job.
    static func door(frame: NSRect, notch: NSRect?) -> NSRect {
        // The pointer can rest exactly on the top edge, which a rectangle does not contain.
        if let notch { return NSRect(x: notch.minX, y: notch.minY + 2, width: notch.width, height: notch.height + 2) }
        return NSRect(x: frame.midX - 110, y: frame.maxY - 2, width: 220, height: 6)
    }

    // MARK: Music beside the notch

    private static let ear: CGFloat = 46
    private var song: [String: Any] = [:]
    private var ears = false

    /// The players say so themselves when something changes. The details follow a moment later.
    private func songChanged() {
        guard Island.on else { return }
        NowPlaying.refresh()
        for wait in [0.7, 1.8] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.listen() } }
    }

    private func listen() {
        guard Island.settings["beside"] as? Bool ?? true else { song = [:]; rested(); return }
        let now = NowPlaying.read()
        if !NSDictionary(dictionary: now).isEqual(to: song) { song = now; host.send("song", now) }
        rested()
    }
    private func rested() { if mode == .away, !folding { rest() } }

    private var lives: [String: String] = [:]
    /// What Claude is doing, beside the closed notch. A song gives way to it.
    private var liveNow: String? { Island.pressing(lives) }

    /// One thing at a time: whatever needs someone first, then what is counting down, then what is only good to know.
    static func pressing(_ lives: [String: String]) -> String? {
        if let tried = lives["try"] { return tried }
        let claude = lives["claude"]
        if let claude, claude != "working" { return claude }
        return lives["timer"] ?? claude ?? lives["event"] ?? lives["routine"] ?? lives["focus"]
    }

    private static func showsLive(_ what: String) -> Bool { (settings["live"] as? [String: Any])?[what] as? Bool ?? true }
    private var soon: (start: Date, title: String)?

    /// Timer, next event and focus. Called every few seconds and whenever one of them changes.
    func tell() {
        let end = ((Store.shared.dict("timer")["end"] as? NSNumber)?.doubleValue).map { Date(timeIntervalSince1970: $0 / 1000) }
        let before = liveNow
        lives["timer"] = Island.showsLive("timer") && (end ?? .distantPast) > Date() ? "timer" : nil
        lives["focus"] = Island.showsLive("focus") && Focus.on && Focus.ends != nil ? "focus" : nil
        lives["routine"] = Island.showsLive("focus") && Routines.running != nil && Routines.ends != nil ? "routine" : nil
        let minutes = soon.map { $0.start.timeIntervalSinceNow / 60 } ?? -1
        lives["event"] = Island.showsLive("event") && minutes > 0 && minutes <= 15 ? "event" : nil
        if liveNow != before { liveChanged() }
    }
    private func beside(_ live: String) -> String {
        switch live {
        case "event": return "\(max(1, Int((soon?.start.timeIntervalSinceNow ?? 60) / 60 + 0.5)))m"
        case "routine": return "\(max(1, Int((Routines.ends?.timeIntervalSinceNow ?? 60) / 60 + 0.5)))m"
        case "focus": return "\(max(1, Int((Focus.ends?.timeIntervalSinceNow ?? 60) / 60 + 0.5)))m"
        default: return Claude.used
        }
    }

    func live(_ source: String, _ state: String?) {
        guard lives[source] != state else { return }
        lives[source] = state
        liveChanged()
    }
    func liveChanged() { if Island.on { rested() } }

    private var wantsEars: Bool {
        if liveNow != nil, let screen, Island.notch(of: screen) != nil { return !covered }
        guard Island.settings["beside"] as? Bool ?? true, song["playing"] as? Bool ?? false, let screen, Island.notch(of: screen) != nil else { return false }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return !Island.covered(list, middle: screen.frame.midX, mine: ProcessInfo.processInfo.processIdentifier) && !Island.fullScreen(list, screen.frame.size, inset: screen.safeAreaInsets.top)
    }

    /// A film or a full-screen app fills everything below the camera. Nothing should sit beside it then.
    static func fullScreen(_ windows: [[String: Any]], _ size: NSSize, inset: CGFloat) -> Bool {
        windows.contains { window in
            guard window["kCGWindowLayer"] as? Int == 0, let box = window["kCGWindowBounds"] as? [String: Any], let x = box["X"] as? Double, let y = box["Y"] as? Double,
                  let width = box["Width"] as? Double, let height = box["Height"] as? Double else { return false }
            return abs(x) < 1 && width >= Double(size.width) - 1 && y <= Double(inset) && y + height >= Double(size.height) - 1
        }
    }

    private var screen: NSScreen? { NSScreen.screens.first { Island.notch(of: $0) != nil } ?? NSScreen.screens.first }

    private func place(_ size: NSSize) {
        guard let screen else { return }
        let middle = Island.notch(of: screen)?.midX ?? screen.frame.midX
        window.setFrame(NSRect(x: (middle - size.width / 2).rounded(), y: screen.frame.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    private var shape: [String: Any] {
        guard let screen else { return [:] }
        let notch = Island.notch(of: screen)
        return ["notch": Double(notch?.width ?? 0), "top": Double(notch?.height ?? 30), "room": Double(screen.visibleFrame.height)]
    }

    /// Some apps, such as LyricBar, keep a strip in a system layer above every window. The top row then moves below it.
    private var covered: Bool {
        guard let screen, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        return Island.covered(list, middle: screen.frame.midX, mine: ProcessInfo.processInfo.processIdentifier)
    }

    static func covered(_ windows: [[String: Any]], middle: CGFloat, mine: Int32) -> Bool {
        windows.contains { window in
            guard let layer = window["kCGWindowLayer"] as? Int, layer > high.rawValue, (window["kCGWindowOwnerPID"] as? Int).map(Int32.init) != mine,
                  window["kCGWindowOwnerName"] as? String != "Window Server", (window["kCGWindowAlpha"] as? Double ?? 1) > 0.05,
                  let box = window["kCGWindowBounds"] as? [String: Any], let x = box["X"] as? Double, let y = box["Y"] as? Double,
                  let width = box["Width"] as? Double, let height = box["Height"] as? Double else { return false }
            return y < 5 && height < 90 && x < Double(middle) && x + width > Double(middle) && width > 220
        }
    }

    // MARK: Opening and closing

    private func watch() {
        guard let screen else { return }
        let mouse = NSEvent.mouseLocation, pressed = NSEvent.pressedMouseButtons != 0
        let door = Island.door(frame: screen.frame, notch: Island.notch(of: screen)).insetBy(dx: ears && mode == .away ? -Island.ear : 0, dy: 0)
        if mode == .open {
            let inside = window.frame.insetBy(dx: 14, dy: 10).contains(mouse) || door.contains(mouse)
            far = inside || pressed || !holds.isEmpty ? 0 : far + 1
            if far > 4 { hide(); return }
            // A strip can come or go while the island is open, LyricBar's own button included.
            steps += 1
            if steps % 6 == 0 {
                let now = covered
                if now != under { under = now; host.send("island", ["mode": "cover", "covered": now]) }
            }
            return
        }
        let board = NSPasteboard(name: .drag)
        if !pressed { dragSeen = board.changeCount }
        let files = pressed && board.changeCount != dragSeen && board.types?.contains(.fileURL) == true
        near = door.contains(mouse) && (!pressed || files) ? near + 1 : 0
        if near == Island.patience(Island.settings["wait"] as? String) { show(forFiles: files, tab: tab(at: mouse, screen)) }
    }

    /// Opened from the small icon beside the camera, it starts with what that icon is about.
    private func tab(at mouse: NSPoint, _ screen: NSScreen) -> String {
        guard ears, !Island.door(frame: screen.frame, notch: Island.notch(of: screen)).contains(mouse) else { return "" }
        switch liveNow {
        case "working", "done", "asking", "stopped": return "claude"
        case nil: return "music"
        default: return ""
        }
    }

    /// How long the pointer rests on the notch first, in steps of 0.08 s.
    static func patience(_ choice: String?) -> Int { choice == "slow" ? 6 : 2 }

    /// Which app someone was using, so the island can suit it.
    private var front: String { Tiler.lastApp?.bundleURL?.path ?? "" }

    func toggle() { if showing { hide() } else { show(byKey: true) } }

    func show(byKey: Bool = false, forFiles: Bool = false, tab: String = "") {
        guard mode != .open, !Breaks.showing, !StandBy.showing else { return }
        mode = .open
        Pointer.hurry("island", true)
        folding = false
        round += 1
        far = 0
        holds = byKey ? ["key"] : []
        window.ignoresMouseEvents = false
        window.level = forFiles ? Island.low : Island.high
        window.above = !forFiles
        place(NSSize(width: width, height: height))
        window.alphaValue = 1
        if byKey {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(host.view)
        } else { window.orderFrontRegardless() }
        ClaudeUsage.refresh(after: 60)
        host.send("badges", Badges.latest)
        under = covered
        host.send("island", shape.merging(["mode": "open", "focus": byKey, "covered": under, "tab": tab, "front": front, "frontName": Tiler.lastApp?.localizedName ?? ""]) { $1 })
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// The page has just begun to listen, perhaps after the island was opened or lit.
    func ready() {
        host.send("glow", ["color": shining ?? ""])
        host.send("song", song)
        if mode == .open { host.send("island", shape.merging(["mode": "open", "focus": false, "covered": under]) { $1 }) } else if mode == .away, !folding { rest() }
    }

    func hide() {
        guard mode != .away else { return }
        let before = mode
        mode = .away
        window.above = true
        Pointer.hurry("island", false)
        folding = true
        round += 1
        near = 0
        holds = []
        host.view.dragFile = nil
        if before == .open {
            Claude.seen()
            for source in glows.keys where source.hasPrefix("news ") || source == "timer" { glows[source] = nil }
            host.send("glow", ["color": shining ?? ""])
        }
        host.send("island", ["mode": "away"])
        let mine = round
        // The page folds back into the notch first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.round == mine else { return }
            self.folding = false
            self.rest()
        }
    }

    // MARK: Glow

    private var folding = false
    private var glows: [String: (color: String, rank: Int)] = [:]

    /// A colored edge around the notch, until whatever asked for it is over. The most pressing one shows.
    func glow(_ source: String, _ color: String?, rank: Int = 1) {
        let before = shining
        glows[source] = color.map { ($0, rank) }
        guard shining != before else { return }
        host.send("glow", ["color": shining ?? ""])
        if mode == .away, !folding { rest() }
    }

    var shining: String? { Island.on ? glows.values.max { $0.rank < $1.rank }?.color : nil }

    /// Closed: only the glow is left, or nothing at all. It never takes a click.
    private func rest() {
        ears = wantsEars
        // Under another app's strip there is no room beside the camera, so what Claude does shows just below it.
        let strip = covered, below = strip && liveNow != nil && liveNow != "focus" && liveNow != "routine"
        guard shining != nil || ears || below, let screen, !Breaks.showing, !StandBy.showing else { ears = false; window.orderOut(nil); return }
        window.ignoresMouseEvents = true
        window.level = Island.high
        let notch = Island.notch(of: screen)
        place(NSSize(width: (notch?.width ?? 180) + 160 + (ears ? Island.ear * 2 : 0), height: (notch?.height ?? 4) + 60))
        window.alphaValue = 1
        window.orderFrontRegardless()
        host.send("island", shape.merging(["mode": "rest", "covered": strip, "ear": ears ? Double(Island.ear) : 0, "live": ears || below ? liveNow ?? "" : "", "below": below, "used": beside(liveNow ?? "")]) { $1 })
    }

    /// The page knows how tall its tiles are.
    func resize(_ value: Double, width wide: Double) {
        guard let screen else { return }
        height = min(max(CGFloat(value), 90), screen.frame.height * 0.8)
        width = min(max(CGFloat(wide), 300), screen.frame.width)
        if mode == .open { place(NSSize(width: width, height: height)) }
    }

    func hold(_ reason: String, _ on: Bool) { if on { holds.insert(reason) } else { holds.remove(reason) } }

    func windowDidResignKey(_ notification: Notification) {
        holds.remove("key")
        holds.remove("typing")
    }

    /// Remembers where files are. The files themselves stay put.
    private func keep(_ paths: [String]) {
        let old = Store.shared.state["shelf"] as? [[String: String]] ?? []
        App.shared.change(["shelf": Island.shelf(old, adding: paths)])
    }

    private var carried = ""
    func point(at path: String?) {
        host.view.dragFile = path
        if let path { carried = path }
    }

    private func forgetMoved() {
        let old = Store.shared.state["shelf"] as? [[String: String]] ?? []
        guard !carried.isEmpty, !FileManager.default.fileExists(atPath: carried), old.contains(where: { $0["path"] == carried }) else { return }
        App.shared.change(["shelf": old.filter { $0["path"] != carried }])
    }

    static func shelf(_ old: [[String: String]], adding paths: [String]) -> [[String: String]] {
        let new = paths.map { ["name": FileManager.default.displayName(atPath: $0), "path": $0] }
        return Array((new + old.filter { !paths.contains($0["path"] ?? "") }).prefix(24))
    }

    // MARK: Short alerts

    /// A line under the notch for a few seconds. It never takes a click or the keyboard.
    func notice(_ glyph: String, _ text: String, path: String = "") {
        guard Island.on, mode != .open, !Breaks.showing, !StandBy.showing else { return }
        mode = .notice
        metering = false
        folding = false
        round += 1
        window.ignoresMouseEvents = true
        window.level = Island.high
        place(Island.noticeSize)
        window.alphaValue = 1
        window.orderFrontRegardless()
        host.send("island", shape.merging(["mode": "notice", "glyph": glyph, "text": text, "path": path]) { $1 })
        let mine = round
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.round == mine else { return }
            self.hide()
        }
    }

    /// Volume or brightness, while its key is pressed.
    func meter(_ kind: String, _ value: Double) {
        guard mode != .open else { host.send("meter", ["kind": kind, "value": value]); return }
        guard Island.on, !Breaks.showing, !StandBy.showing else { return }
        round += 1
        if mode != .notice || !metering {
            window.ignoresMouseEvents = true
            window.level = Island.high
            place(Island.noticeSize)
            window.alphaValue = 1
            window.orderFrontRegardless()
        }
        mode = .notice
        metering = true
        folding = false
        host.send("island", shape.merging(["mode": "meter", "kind": kind, "value": value]) { $1 })
        let mine = round
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.round == mine else { return }
            self.hide()
        }
    }
    private var metering = false

    private var power: (level: Double, charging: Bool)?
    private var told: Set<String> = []
    private var track = ""
    private var beats = 0

    private func look() {
        beats += 1
        if Island.settings["beside"] as? Bool ?? true { listen() } else { rested() }
        MediaKeys.sync()
        if beats % 6 == 1, Island.showsLive("event"), Agenda.allowed {
            let next = (Agenda.read()["items"] as? [[String: Any]] ?? []).first { !($0["allDay"] as? Bool ?? false) && ($0["start"] as? Double ?? 0) / 1000 > Date().timeIntervalSince1970 }
            soon = next.map { (Date(timeIntervalSince1970: ($0["start"] as? Double ?? 0) / 1000), $0["title"] as? String ?? "") }
        }
        tell()
        if Island.wants("badges") || mode == .open || (Store.shared.dict("apps").values.contains { ($0 as? [String: Any])?["glow"] as? Bool ?? false }) {
            let before = Badges.latest, now = Badges.read()
            if now != before {
                host.send("badges", now)
                if Badges.ready, let (path, text) = Island.fresh(before, now) {
                    if let color = Island.newsColor(path) { glow("news " + path, color) }
                    if Island.wants("badges") { notice("bell", text, path: path) }
                }
                for source in glows.keys where source.hasPrefix("news ") && now[String(source.dropFirst(5))] == nil { glow(source, nil) }
            }
            Badges.ready = true
        }
        if Island.wants("power"), beats % 3 == 0, let now = Stats.battery() {
            if let before = power, let text = Island.powerNews(before: before, now: now) { notice(now.1 ? "charge" : "battery", text) }
            power = (now.0, now.1)
        }
        if Island.wants("events"), beats % 6 == 0, Agenda.allowed {
            for event in Agenda.read()["items"] as? [[String: Any]] ?? [] where !(event["allDay"] as? Bool ?? false) {
                let start = event["start"] as? Double ?? 0, minutes = Int((start / 1000 - Date().timeIntervalSince1970) / 60)
                guard minutes >= 0, minutes < 10, told.insert("\(event["title"] ?? "")\(start)").inserted else { continue }
                notice("events", "\(event["title"] as? String ?? "Event") \(minutes == 0 ? "now" : "in \(minutes) min")")
            }
        }
        if Island.wants("music") {
            let song = NowPlaying.read(), title = song["title"] as? String ?? ""
            if !track.isEmpty, !title.isEmpty, title != track, song["playing"] as? Bool ?? false { notice("music", [title, song["artist"] as? String ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")) }
            track = title
        }
    }

    /// The color someone chose for an app's news, or nil when it should not glow.
    private static func newsColor(_ path: String) -> String? {
        let app = Store.shared.dict("apps")[path] as? [String: Any]
        return app?["glow"] as? Bool ?? false ? app?["color"] as? String ?? "#5ac8fa" : nil
    }

    func appChanged(to app: NSRunningApplication) { if let path = app.bundleURL?.path { glow("news " + path, nil) } }

    static func powerNews(before: (Double, Bool), now: (Double, Bool)) -> String? {
        let percent = Int((now.0 * 100).rounded())
        if now.1 != before.1 { return now.1 ? "Charging, \(percent)%" : "On battery, \(percent)%" }
        for mark in [0.2, 0.1, 0.05] where !now.1 && before.0 > mark && now.0 <= mark { return "Battery low, \(percent)%" }
        return nil
    }

    /// The first app whose number went up, such as "LINE, 3 new".
    static func fresh(_ before: [String: String], _ now: [String: String]) -> (String, String)? {
        for (path, label) in now.sorted(by: { $0.key < $1.key }) where label != before[path] {
            let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            if let count = Int(label) {
                let old = Int(before[path] ?? "0") ?? 0
                if count > old { return (path, "\(name), \(count - old) new") }
            } else if before[path] == nil { return (path, "\(name) has something new") }
        }
        return nil
    }
}

/// The numbers on Dock icons. macOS shares no app's notifications with another app, but these it does, with the Accessibility permission.
@MainActor
enum Badges {
    private(set) static var latest: [String: String] = [:]
    /// The first reading is only a starting point, not news.
    static var ready = false

    static func read() -> [String: String] {
        guard Tiler.allowed, let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { latest = [:]; return latest }
        let element = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.3)
        var out: [String: String] = [:]
        for list in value(element, "AXChildren") as? [AXUIElement] ?? [] {
            for item in value(list, "AXChildren") as? [AXUIElement] ?? [] {
                guard let label = value(item, "AXStatusLabel") as? String, !label.isEmpty,
                      let url = value(item, "AXURL") as? URL, url.pathExtension == "app" else { continue }
                out[url.path] = label
            }
        }
        latest = out
        return out
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }
}

/// Links that LyricBar, the lyrics app, answers to.
@MainActor
enum LyricBar {
    static var place: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "io.github.ethanyen-nthu.LyricBar") }
    static func link(_ action: String) -> URL? { ["lyrics", "topbar", "fullscreen", "settings"].contains(action) ? URL(string: "lyricbar://\(action)") : nil }
}
