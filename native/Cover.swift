// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// One of Sill's pages over every screen, for breaks and Stand By.
@MainActor
final class Cover {
    private var windows: [NSWindow] = []
    private var host: WebHost?
    var showing: Bool { !windows.isEmpty }

    /// `quietly` is for the self-test: it takes no clicks and no typing.
    func show(_ page: String, id: String, seconds: Double, quietly: Bool = false) {
        guard !showing else { return }
        for screen in NSScreen.screens {
            let window = QuietPanel(size: screen.frame.size)
            window.above = true
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.backgroundColor = .black
            window.ignoresMouseEvents = quietly
            if windows.isEmpty {
                let host = WebHost(page: page, id: id, clear: true)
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
        fade(windows, to: 1, seconds: seconds)
    }

    func hide() {
        let old = windows, page = host
        windows = []
        host = nil
        fade(old, to: 0, seconds: 0.4)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            page?.close()
            for window in old where window !== page?.window {
                window.orderOut(nil)
                window.close()
            }
        }
    }

    private func fade(_ windows: [NSWindow], to alpha: CGFloat, seconds: Double) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = seconds
            for window in windows { window.animator().alphaValue = alpha }
        }, completionHandler: nil)
    }
}

/// A large clock over your background while you are away from the keyboard.
@MainActor
enum StandBy {
    private static let cover = Cover()
    private static var timer: Timer?
    private static var watch: Timer?
    private static var from = NSPoint.zero
    private static var began = Date()
    private static var awake: NSObjectProtocol?
    static var showing: Bool { cover.showing }

    static func sync() {
        timer?.invalidate()
        timer = nil
        guard minutes > 0 else { return }
        let timer = Timer(timeInterval: 10, repeats: true) { _ in
            MainActor.assumeIsolated {
                if isDue(idle: Breaks.idle, minutes: minutes, busy: Breaks.showing || Breaks.holder != nil) { show(byItself: true) }
            }
        }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static var minutes: Double { (Store.shared.dict("standBy")["after"] as? NSNumber)?.doubleValue ?? 0 }
    static func isDue(idle: Double, minutes: Double, busy: Bool) -> Bool { minutes > 0 && idle >= minutes * 60 && !busy }

    static func show(byItself: Bool = false, quietly: Bool = false) {
        guard !showing, !Breaks.showing else { return }
        App.shared.tuck()
        from = NSEvent.mouseLocation
        began = Date()
        cover.show("standby.html", id: "standby", seconds: 1.2, quietly: quietly)
        // Started by hand, it stays on. By itself, it lets the display sleep as usual.
        if !byItself { awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled], reason: "Stand By is on in Sill") }
        guard !quietly else { return }
        let watch = Timer(timeInterval: 0.2, repeats: true) { _ in
            MainActor.assumeIsolated {
                let mouse = NSEvent.mouseLocation
                if ends(moved: hypot(mouse.x - from.x, mouse.y - from.y), after: Date().timeIntervalSince(began), pressed: pressed) { end() }
            }
        }
        RunLoop.main.add(watch, forMode: .common)
        self.watch = watch
    }

    /// Any key, click or real movement ends it, but not a nudge of the desk.
    /// The first moment is skipped, because starting it takes a click or a key.
    static func ends(moved: Double, after seconds: Double, pressed: Double) -> Bool { seconds > 1.5 && (moved > 12 || pressed < seconds - 1.5) }

    /// Seconds since the last key or click.
    private static var pressed: Double {
        [CGEventType.keyDown, .leftMouseDown, .rightMouseDown].map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 9e9
    }

    static func end() {
        guard showing else { return }
        watch?.invalidate()
        watch = nil
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        cover.hide()
    }
}
