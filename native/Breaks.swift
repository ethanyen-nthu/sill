// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import IOKit.pwr_mgt

/// A quiet screen that comes by now and then, so your eyes and shoulders get a rest.
@MainActor
enum Breaks {
    private static var next: Date?
    private static var timer: Timer?
    private static var windows: [NSWindow] = []
    private static var host: WebHost?
    private static var ending: Timer?

    static var showing: Bool { !windows.isEmpty }
    private static func number(_ key: String, _ fallback: Double) -> Double { (Store.shared.dict("breaks")[key] as? NSNumber)?.doubleValue ?? fallback }
    private static var every: Double { min(max(number("every", 30), 5), 240) * 60 }
    private static var length: Double { min(max(number("length", 30), 10), 900) }

    enum Step { case wait, rested, show }

    /// Someone who has been away has already had a break. A call, a video or a Focus session is never interrupted.
    static func step(now: Date, next: Date, idle: Double, busy: Bool) -> Step {
        if idle > 180 { return .rested }
        return now < next || busy ? .wait : .show
    }

    static func sync() {
        timer?.invalidate()
        timer = nil
        next = nil
        guard Store.shared.dict("breaks")["on"] as? Bool ?? false else { return }
        next = Date().addingTimeInterval(every)
        let timer = Timer(timeInterval: 10, repeats: true) { _ in MainActor.assumeIsolated { tick() } }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func tick() {
        guard let due = next, !showing else { return }
        switch step(now: Date(), next: due, idle: idle, busy: Focus.ends != nil || (waits && holder != nil)) {
        case .wait: break
        case .rested: next = Date().addingTimeInterval(every)
        case .show: show()
        }
    }

    /// Seconds since the keyboard, mouse or trackpad was last used. macOS gives this without a permission.
    static var idle: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0) ?? .mouseMoved)
    }

    /// Apps showing a video, a call or a presentation ask macOS to keep the display on. This is the name of one that does.
    /// Sill's own Keep Awake does not count, and neither do other tools that only keep a Mac awake.
    private static let awakeTools: Set<String> = ["caffeinate", "Amphetamine", "KeepingYouAwake", "Lungo", "Theine", "Caffeine", "powerd"]
    static var holder: String? {
        var found: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&found) == kIOReturnSuccess, let all = found?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return nil }
        let mine = ProcessInfo.processInfo.processIdentifier
        for (owner, held) in all where owner.int32Value != mine {
            guard let one = held.first(where: { ["PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion"].contains($0["AssertType"] as? String ?? "") }) else { continue }
            let process = one["Process Name"] as? String ?? ""
            if awakeTools.contains(process) { continue }
            return NSRunningApplication(processIdentifier: owner.int32Value)?.localizedName ?? (process.isEmpty ? "Another app" : process)
        }
        return nil
    }
    private static var waits: Bool { Store.shared.dict("breaks")["wait"] as? Bool ?? true }

    // MARK: The break itself

    static func show(quietly: Bool = false) {
        guard !showing else { return }
        for screen in NSScreen.screens {
            let window = QuietPanel(size: screen.frame.size)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.backgroundColor = .black
            window.ignoresMouseEvents = quietly
            if windows.isEmpty {
                let host = WebHost(page: "break.html", id: "break", clear: true)
                window.contentView = host.holder
                host.window = window
                self.host = host
            }
            window.alphaValue = 0
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            windows.append(window)
        }
        if !quietly, let first = windows.first {
            first.makeKeyAndOrderFront(nil)
            if let view = host?.view { first.makeFirstResponder(view) }
        }
        fade(windows, to: 1, seconds: 0.9)
        // The page ends the break itself. This makes sure the screen always comes back.
        let timer = Timer(timeInterval: length + 6, repeats: false) { _ in MainActor.assumeIsolated { end() } }
        RunLoop.main.add(timer, forMode: .common)
        ending = timer
    }

    static func end(again minutes: Double? = nil) {
        guard showing else { return }
        ending?.invalidate()
        ending = nil
        let old = windows, page = host
        windows = []
        host = nil
        fade(old, to: 0, seconds: 0.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            page?.close()
            for window in old where window !== page?.window {
                window.orderOut(nil)
                window.close()
            }
        }
        if timer != nil { next = Date().addingTimeInterval(minutes.map { min(max($0, 1), 60) * 60 } ?? every) }
    }

    private static func fade(_ windows: [NSWindow], to alpha: CGFloat, seconds: Double) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = seconds
            for window in windows { window.animator().alphaValue = alpha }
        }, completionHandler: nil)
    }
}
