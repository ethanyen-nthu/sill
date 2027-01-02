// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Keeps attention on one thing: hides the apps you are not using and dims everything behind the front window.
/// None of it needs a permission.
@MainActor
enum Focus {
    private(set) static var on = false
    private(set) static var ends: Date?
    private static var hidden: [NSRunningApplication] = []
    private static var used: [pid_t: Date] = [:]
    private static var idleTimer: Timer?
    private static var endTimer: Timer?
    private static var cleaned = false

    private static func setting(_ key: String, _ fallback: Bool) -> Bool { Store.shared.dict("focus")[key] as? Bool ?? fallback }
    private static func number(_ key: String, _ fallback: Double) -> Double { (Store.shared.dict("focus")[key] as? NSNumber)?.doubleValue ?? fallback }
    /// Apps a routine is about.
    static var also: Set<String> = []
    private static var keep: Set<String> { also.union(Store.shared.dict("focus")["keep"] as? [String] ?? []) }

    /// Ordinary apps other than Sill, in the order they were last used.
    static var apps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            .sorted { (used[$0.processIdentifier] ?? .distantPast) > (used[$1.processIdentifier] ?? .distantPast) }
    }

    static func mayHide(bundle: String?, active: Bool, alreadyHidden: Bool, keep: Set<String>) -> Bool {
        !active && !alreadyHidden && !(bundle.map { keep.contains($0) } ?? false)
    }

    static func start() {
        let now = Date()
        for app in apps { used[app.processIdentifier] = now }
        let timer = Timer(timeInterval: 30, repeats: true) { _ in MainActor.assumeIsolated { hideIdle() } }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    // MARK: Hiding

    @discardableResult
    static func hideOthers() -> Int {
        let front = Tiler.lastApp?.processIdentifier
        var count = 0
        for app in apps where mayHide(bundle: app.bundleIdentifier, active: app.processIdentifier == front, alreadyHidden: app.isHidden, keep: keep) {
            if app.hide() { count += 1; hidden.append(app) }
        }
        return count
    }

    /// Hides all but these. With none to keep, the one in front stays.
    static func hideOthers(keeping: Set<String>) {
        guard !keeping.isEmpty else { hideOthers(); return }
        for app in apps where mayHide(bundle: app.bundleIdentifier, active: false, alreadyHidden: app.isHidden, keep: keep.union(keeping)) {
            if app.hide() { hidden.append(app) }
        }
    }

    static func showAll() {
        for app in hidden where !app.isTerminated { app.unhide() }
        hidden = []
    }

    static func appChanged(from previous: NSRunningApplication?, to app: NSRunningApplication) {
        used[app.processIdentifier] = Date()
        if let previous { used[previous.processIdentifier] = Date() }
        hidden.removeAll { $0.processIdentifier == app.processIdentifier }
        // One app at a time: the one you just left steps back.
        guard on, setting("hide", true), let previous, previous.processIdentifier != app.processIdentifier, !previous.isTerminated,
              mayHide(bundle: previous.bundleIdentifier, active: false, alreadyHidden: previous.isHidden, keep: keep) else { return }
        if previous.hide() { hidden.append(previous) }
    }

    private static func hideIdle() {
        let minutes = number("idle", 0)
        guard minutes > 0 else { return }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        for app in apps where mayHide(bundle: app.bundleIdentifier, active: app.processIdentifier == front, alreadyHidden: app.isHidden, keep: keep) {
            let last = used[app.processIdentifier] ?? Date()
            if used[app.processIdentifier] == nil { used[app.processIdentifier] = last }
            if Date().timeIntervalSince(last) > minutes * 60 { app.hide() }
        }
    }

    // MARK: Focus mode

    static func set(_ wanted: Bool, minutes: Double = 0) {
        endTimer?.invalidate()
        endTimer = nil
        ends = nil
        if wanted {
            on = true
            if setting("hide", true) { hideOthers() }
            if setting("dim", true) { Dimmer.start(level: number("level", 0.45)) } else { Dimmer.stop() }
            if setting("clean", false), !CleanDesktop.on { CleanDesktop.toggle(); cleaned = true }
            if minutes > 0 {
                let end = Date().addingTimeInterval(minutes * 60)
                ends = end
                let timer = Timer(fire: end, interval: 0, repeats: false) { _ in
                    MainActor.assumeIsolated { NSSound(named: "Glass")?.play(); set(false); App.shared.island?.notice("focus", "Focus is over") }
                }
                RunLoop.main.add(timer, forMode: .common)
                endTimer = timer
            }
        } else if on {
            on = false
            Dimmer.stop()
            showAll()
            if cleaned, CleanDesktop.on { CleanDesktop.toggle() }
            cleaned = false
        }
        App.shared.refreshMacSoon()
    }

    /// Called when a Focus setting changes, so a slider shows its effect at once.
    static func settingsChanged() {
        guard on else { return }
        if setting("dim", true) { Dimmer.start(level: number("level", 0.45)) } else { Dimmer.stop() }
    }

    // MARK: Running apps

    static func list() -> [[String: Any]] {
        let front = Tiler.lastApp?.processIdentifier
        return apps.map { app in
            ["pid": Int(app.processIdentifier), "name": app.localizedName ?? "App", "path": app.bundleURL?.path ?? "", "bundle": app.bundleIdentifier ?? "",
             "hidden": app.isHidden, "front": app.processIdentifier == front,
             "idle": Int(Date().timeIntervalSince(used[app.processIdentifier] ?? Date()) / 60)]
        }
    }

    static func act(_ action: String, _ pid: Int) throws {
        guard let app = apps.first(where: { Int($0.processIdentifier) == pid }) else { throw Problem(text: "That app is no longer open") }
        switch action {
        case "hide": app.hide()
        case "show": app.unhide(); app.activate(options: [])
        // The polite way to quit: an app with unsaved work still gets to ask.
        case "quit": app.terminate()
        default: break
        }
    }
}

/// A soft shade that always sits just behind the window you are working in.
@MainActor
enum Dimmer {
    private static var shades: [NSWindow] = []
    private static var timer: Timer?
    private static var level: CGFloat = 0.45
    private static var goal: CGFloat = 0
    private static var refused = 0
    static var visible: Bool { goal > 0 }

    /// Set only by the self-test, which has no front window of its own.
    static var watching: pid_t?
    static var windowNumbers: [Int] { shades.map { $0.windowNumber } }

    static func start(level wanted: Double) {
        level = CGFloat(min(max(wanted, 0.1), 0.85))
        if shades.isEmpty {
            for screen in NSScreen.screens {
                let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.isOpaque = false
                window.backgroundColor = .black
                window.hasShadow = false
                window.canHide = false
                window.ignoresMouseEvents = true
                window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
                window.alphaValue = 0
                window.setFrame(screen.frame, display: true)
                shades.append(window)
            }
        }
        if timer == nil {
            let timer = Timer(timeInterval: 0.12, repeats: true) { _ in MainActor.assumeIsolated { follow() } }
            timer.tolerance = 0.03
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        refused = 0
        follow()
    }

    static func stop() {
        timer?.invalidate()
        timer = nil
        let old = shades
        shades = []
        goal = 0
        refused = 0
        fade(old, to: 0, seconds: 0.3)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            for shade in old {
                shade.orderOut(nil)
                shade.close()
            }
        }
    }

    private static func fade(_ windows: [NSWindow], to alpha: CGFloat, seconds: Double) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = seconds
            for window in windows { window.animator().alphaValue = alpha }
        }, completionHandler: nil)
    }

    /// The numbers of ordinary windows from front to back. macOS gives these without any permission.
    static func stack() -> [(number: Int, owner: pid_t)] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0, let number = (info[kCGWindowNumber as String] as? NSNumber)?.intValue,
                  let owner = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value else { return nil }
            return (number, owner)
        }
    }

    /// The shade shows only while it is known to sit right behind the front window. It must never cover what you are working in.
    private static func follow() {
        let mine = Set(windowNumbers)
        let windows = stack()
        let front = watching ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        let order = windows.map { $0.number }
        guard let place = windows.firstIndex(where: { $0.owner == front && !mine.contains($0.number) }) else {
            // Nothing to focus on, such as an empty desktop.
            aim(0)
            return
        }
        let shade = order.firstIndex { mine.contains($0) }
        switch plan(window: place, shade: shade, refused: refused) {
        case .show:
            refused = 0
            aim(level)
        case .move(let hide):
            for shade in shades { shade.order(.below, relativeTo: order[place]) }
            refused = (shade ?? place) < place ? refused + 1 : 0
            // Full-screen windows let nothing under them, so the shade stays away there.
            if hide { aim(0, at: 0.08) }
        }
    }

    enum Plan: Equatable { case show, move(hide: Bool) }
    static func plan(window: Int, shade: Int?, refused: Int) -> Plan {
        shade == window + 1 ? .show : .move(hide: (shade ?? window) < window && refused >= 1)
    }

    private static func aim(_ alpha: CGFloat, at seconds: Double = 0.3) {
        guard goal != alpha else { return }
        goal = alpha
        fade(shades, to: alpha, seconds: seconds)
    }
}
