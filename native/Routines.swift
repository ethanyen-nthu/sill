// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// One press for a whole situation, such as studying: the look, the apps and websites, what is hidden, and for how long.
/// Only one runs at a time, and when it ends the Mac goes back to how it was.
@MainActor
enum Routines {
    private static var timer: Timer?
    /// Apps that were not open before, so "close what it opened" never touches anything else.
    private static var opened: Set<String> = []
    private static var displays = NSScreen.screens.count

    static var all: [[String: Any]] { Store.shared.state["routines"] as? [[String: Any]] ?? [] }
    static var running: String? { Store.shared.dict("routine")["id"] as? String }
    static var ends: Date? { ((Store.shared.dict("routine")["until"] as? NSNumber)?.doubleValue).map { Date(timeIntervalSince1970: $0 / 1000) } }

    static func start() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { note in
            let bundle = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { appOpened(bundle) }
        }
        center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            let bundle = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { appClosed(bundle) }
        }
        let timer = Timer(timeInterval: 10, repeats: true) { _ in MainActor.assumeIsolated { tick() } }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Sill was closed while one was running.
        guard running != nil else { return }
        if let routine = all.first(where: { $0["id"] as? String == running }), (ends ?? .distantFuture) > Date() {
            if on(routine, "awake") { App.shared.setAwake(true) }
            if on(routine, "focus") { Focus.also = bundles(of: routine); Focus.set(true) }
        } else { end() }
    }

    private static func on(_ routine: [String: Any], _ key: String) -> Bool { routine[key] as? Bool ?? false }
    private static func paths(_ routine: [String: Any]) -> [String] { (routine["apps"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String } }
    private static func sites(_ routine: [String: Any]) -> [URL] { (routine["sites"] as? [String] ?? []).compactMap(Commands.web) }

    /// Everything a routine is about, so hiding the rest and Focus leave it alone.
    private static func bundles(of routine: [String: Any]) -> Set<String> {
        var names = Set(paths(routine).compactMap { Bundle(path: $0)?.bundleIdentifier })
        if let id = routine["arrangement"] as? String, !id.isEmpty { names.formUnion(windows(id).compactMap { $0["bundle"] as? String }) }
        if let site = sites(routine).first, let browser = NSWorkspace.shared.urlForApplication(toOpen: site) { Bundle(url: browser)?.bundleIdentifier.map { _ = names.insert($0) } }
        if let when = routine["when"] as? [String: Any], when["kind"] as? String == "app", let path = (when["app"] as? [String: Any])?["path"] as? String { Bundle(path: path)?.bundleIdentifier.map { _ = names.insert($0) } }
        return names
    }
    private static func windows(_ id: String) -> [[String: Any]] {
        (Store.shared.state["workspaces"] as? [[String: Any]] ?? []).first { $0["id"] as? String == id }?["windows"] as? [[String: Any]] ?? []
    }

    // MARK: Start and end

    /// `how` is "hand", "time", "app" or "display". One that began by itself also ends by itself when its reason is gone.
    static func begin(_ id: String, how: String = "hand") throws {
        guard let routine = all.first(where: { $0["id"] as? String == id }) else { throw Problem(text: "That routine is gone") }
        if running == id { return }
        // The one before ends first, so what is remembered is how the Mac really was.
        if running != nil { end(quiet: true) }
        let app = App.shared, name = routine["name"] as? String ?? "Routine", look = routine["look"] as? String ?? "", tone = routine["tone"] as? String ?? ""
        let mac = MacSettings.current()
        var before: [String: Any] = ["mac": mac.filter { ["dark", "accent"].contains($0.key) }, "awake": app.isAwake, "focus": Focus.on]
        if !look.isEmpty { before["look"] = Matching.capture(Matching.scene, in: "BeforeRoutine") }
        Store.shared.patch(["routineBefore": before])
        let minutes = (routine["minutes"] as? NSNumber)?.doubleValue ?? 0
        app.change(["routine": ["id": id, "name": name, "how": how, "look": look, "until": minutes > 0 ? (Date().timeIntervalSince1970 + minutes * 60) * 1000 : NSNull()] as [String: Any]])

        if !look.isEmpty { Studio.apply(look: look) } else if !tone.isEmpty { MacSettings.set(["dark": tone == "dark"]) }
        let known = bundles(of: routine), front = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        opened = []
        for path in paths(routine) where FileManager.default.fileExists(atPath: path) {
            if let bundle = Bundle(path: path)?.bundleIdentifier, !front.contains(bundle) { opened.insert(bundle) }
            let how = NSWorkspace.OpenConfiguration()
            how.activates = path == paths(routine).first
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: how, completionHandler: nil)
        }
        for site in sites(routine) { NSWorkspace.shared.open(site) }
        if let id = routine["arrangement"] as? String, !id.isEmpty, Tiler.allowed {
            try? Workspaces.restore(windows(id))
            // Apps that were not open yet have no windows to place for a moment.
            if windows(id).contains(where: { !front.contains($0["bundle"] as? String ?? "") }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { if running == routine["id"] as? String { try? Workspaces.restore(windows(id)) } }
            }
        }
        if on(routine, "awake") { app.setAwake(true) }
        if let shortcut = routine["shortcut"] as? String, !shortcut.isEmpty { Shortcuts.run(shortcut) }
        // Apps that are still opening need a moment, or the wrong ones would step back.
        let hides = on(routine, "hide"), focuses = on(routine, "focus")
        if hides || focuses {
            DispatchQueue.main.asyncAfter(deadline: .now() + (known.isEmpty ? 0.3 : 2)) {
                guard running == id else { return }
                if focuses { Focus.also = known; Focus.set(true) }
                if hides { Focus.hideOthers(keeping: known) }
            }
        }
        app.refreshMacSoon()
        app.island?.tell()
        app.island?.notice("routines", "\(name) has started")
    }

    /// A little longer.
    static func extend(_ minutes: Double) {
        guard running != nil, let ends else { return }
        App.shared.change(["routine": Store.shared.dict("routine").merging(["until": (max(ends, Date()).timeIntervalSince1970 + minutes * 60) * 1000]) { $1 }])
        App.shared.island?.tell()
    }

    /// What is open and not hidden, to fill a routine with.
    static func openApps() -> [[String: String]] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden && $0.bundleIdentifier != "com.apple.finder" && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            .compactMap { app in app.bundleURL.map { ["path": $0.path, "name": app.localizedName ?? $0.deletingPathExtension().lastPathComponent] } }
    }

    static func end(quiet: Bool = false) {
        let now = Store.shared.dict("routine"), before = Store.shared.dict("routineBefore")
        guard let id = now["id"] as? String else { return }
        let routine = all.first { $0["id"] as? String == id } ?? [:], app = App.shared, state = Store.shared.state
        if on(routine, "focus"), !(before["focus"] as? Bool ?? false) { Focus.set(false) }
        Focus.also = []
        if on(routine, "hide") { Focus.showAll() }
        if on(routine, "awake"), !(before["awake"] as? Bool ?? false) { app.setAwake(false) }
        // A look someone chose meanwhile is what they want now.
        let look = now["look"] as? String ?? "", untouched = look.isEmpty || state["look"] as? String == look
        if !look.isEmpty, untouched, let old = before["look"] as? [String: Any] { Matching.putBack(old) }
        if untouched, !look.isEmpty || !(routine["tone"] as? String ?? "").isEmpty { MacSettings.set(before["mac"] as? [String: Any] ?? [:]) }
        if on(routine, "closes") {
            // The polite way, so an app with unsaved work still gets to ask.
            for open in NSWorkspace.shared.runningApplications where open.bundleIdentifier.map({ opened.contains($0) }) ?? false { open.terminate() }
        }
        opened = []
        Store.shared.patch(["routineBefore": NSNull()])
        app.change(["routine": NSNull()])
        if !look.isEmpty, untouched { Studio.follow() }
        app.refreshMacSoon()
        app.island?.tell()
        if !quiet { app.island?.notice("routines", "\(now["name"] as? String ?? "The routine") has ended") }
    }

    // MARK: By itself

    private static func first(_ kind: String, _ fits: ([String: Any]) -> Bool) -> String? {
        all.first { ($0["when"] as? [String: Any]).map { $0["kind"] as? String == kind && fits($0) } ?? false }?["id"] as? String
    }

    /// Up to ten minutes late, for a Mac that was just waking up. Days count from 0 for Sunday.
    static func isDue(_ when: [String: Any], minute: Int, weekday: Int) -> Bool {
        let parts = (when["at"] as? String ?? "").split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return false }
        let at = parts[0] * 60 + parts[1]
        return (when["days"] as? [NSNumber] ?? []).contains { $0.intValue == weekday } && minute >= at && minute < at + 10
    }

    private static func tick() {
        if let ends, ends <= Date(), running != nil { NSSound(named: "Glass")?.play(); end(); return }
        guard running == nil else { return }
        let clock = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: Date())
        let today = "\(clock.year ?? 0)-\(clock.month ?? 0)-\(clock.day ?? 0)"
        var fired = Store.shared.dict("routineFired")
        guard let id = all.first(where: { routine in
            guard let when = routine["when"] as? [String: Any], when["kind"] as? String == "time", let id = routine["id"] as? String else { return false }
            return fired[id] as? String != today + " " + (when["at"] as? String ?? "") && isDue(when, minute: (clock.hour ?? 0) * 60 + (clock.minute ?? 0), weekday: (clock.weekday ?? 1) - 1)
        })?["id"] as? String else { return }
        let at = (all.first { $0["id"] as? String == id }?["when"] as? [String: Any])?["at"] as? String ?? ""
        fired[id] = today + " " + at
        Store.shared.patch(["routineFired": fired])
        try? begin(id, how: "time")
    }

    private static func bundle(_ when: [String: Any]) -> String? { ((when["app"] as? [String: Any])?["path"] as? String).flatMap { Bundle(path: $0)?.bundleIdentifier } }
    private static func appOpened(_ opened: String?) {
        guard let opened, running == nil, let id = first("app", { bundle($0) == opened }) else { return }
        try? begin(id, how: "app")
    }
    private static func appClosed(_ closed: String?) {
        guard let closed, Store.shared.dict("routine")["how"] as? String == "app", first("app", { bundle($0) == closed }) == running else { return }
        end()
    }
    static func screensChanged() {
        let count = NSScreen.screens.count, before = displays
        displays = count
        if count > 1, before <= 1, running == nil, let id = first("display", { _ in true }) { try? begin(id, how: "display") }
        if count <= 1, before > 1, Store.shared.dict("routine")["how"] as? String == "display" { end() }
    }
}
