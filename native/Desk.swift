// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// A borderless window that may still take typing, for notes and search.
final class QuietPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    /// Shown over full-screen apps too. macOS forgets this each time a window is put away.
    var above = false
    override func orderFrontRegardless() { super.orderFrontRegardless(); if above { Above.lift(self) } }
    override func makeKeyAndOrderFront(_ sender: Any?) { super.makeKeyAndOrderFront(sender); if above { Above.lift(self) } }

    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        // Hiding Sill puts away its main window. The desktop stays as it is.
        canHide = false
    }
}

/// The gadgets: small windows that sit on the desktop, under your other windows.
@MainActor
final class Desk {
    static let ids = ["clock", "calendar", "weather", "system", "todo", "notes", "timer", "music", "photo", "world", "countdown", "sound", "events", "habits"]
    private var hosts: [String: WebHost] = [:]
    private var grab: (mouse: NSPoint, origin: NSPoint)?
    private var caught = false
    private var others: [NSRect] = []
    private var watcher: Timer?
    private var missing = 0

    /// Apple's own desktop widgets, which macOS draws above everything else on the desktop.
    static func widgets() -> [NSRect] {
        guard let owner = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first?.processIdentifier, let top = NSScreen.screens.first?.frame.maxY,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        return widgets(list, owner: owner, top: top)
    }

    static func widgets(_ list: [[String: Any]], owner: Int32, top: CGFloat) -> [NSRect] {
        list.compactMap { window in
            // Widgets lie under ordinary windows, on a negative layer. Notifications and the open Notification Center are above them.
            guard (window["kCGWindowOwnerPID"] as? Int).map(Int32.init) == owner, let layer = window["kCGWindowLayer"] as? Int, layer < 0, (window["kCGWindowAlpha"] as? Double ?? 1) > 0.05,
                  let box = window["kCGWindowBounds"] as? [String: Any], let x = box["X"] as? Double, let y = box["Y"] as? Double,
                  let width = box["Width"] as? Double, let height = box["Height"] as? Double, width >= 80, height >= 80, width <= 900, height <= 900 else { return nil }
            return NSRect(x: x, y: Double(top) - y - height, width: width, height: height)
        }.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
    }

    /// The nearest free place for a card: beside, above or below whatever is in its way.
    static func free(_ card: NSRect, from taken: [NSRect], in area: NSRect, gap: CGFloat = 12) -> NSRect {
        func fits(_ rect: NSRect) -> Bool { area.insetBy(dx: -1, dy: -1).contains(rect) && !taken.contains { $0.insetBy(dx: 1, dy: 1).intersects(rect) } }
        if !taken.contains(where: { $0.insetBy(dx: 1, dy: 1).intersects(card) }) { return card }
        var xs = [card.minX, area.minX, area.maxX - card.width], ys = [card.minY, area.minY, area.maxY - card.height]
        for rect in taken {
            xs += [rect.minX - gap - card.width, rect.maxX + gap, rect.minX, rect.maxX - card.width]
            ys += [rect.minY - gap - card.height, rect.maxY + gap, rect.minY, rect.maxY - card.height]
        }
        var best = card, far = CGFloat.infinity
        for x in xs {
            for y in ys {
                let spot = NSRect(x: x, y: y, width: card.width, height: card.height), way = hypot(x - card.minX, y - card.minY)
                if way < far, fits(spot) { best = spot; far = way }
            }
        }
        return best
    }

    /// Widgets come and go without telling anyone.
    private func watch() {
        guard !hosts.isEmpty else { watcher?.invalidate(); watcher = nil; return }
        guard watcher == nil else { return }
        others = Desk.widgets()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.grab == nil, !Rest.on else { return }
                let now = Desk.widgets()
                // They also vanish behind the lock screen and full-screen apps. Only when they stay away do the gadgets go back.
                self.missing = now.isEmpty && !self.others.isEmpty ? self.missing + 1 : 0
                if now != self.others, self.missing == 0 || self.missing > 200 { self.others = now; self.layout() }
            }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        watcher = timer
    }

    func sync() {
        let gadgets = Store.shared.dict("gadgets")
        let hidden = Store.shared.state["gadgetsHidden"] as? Bool ?? false
        for id in Desk.ids {
            let on = !hidden && ((gadgets[id] as? [String: Any])?["on"] as? Bool ?? false)
            if on, hosts[id] == nil { open(id) }
            if !on, let host = hosts.removeValue(forKey: id) { host.close() }
        }
        watch()
        layout()
    }

    /// Where people put them, except that a gadget under an Apple widget moves to the nearest free place. Its own place is kept for later.
    func layout() {
        for (id, host) in hosts { position(id, host) }
        guard !others.isEmpty, Store.shared.state["makeRoom"] as? Bool ?? true, let area = NSScreen.screens.first?.visibleFrame else { return }
        let all = Desk.ids.compactMap { hosts[$0]?.window }.filter { $0.alphaValue > 0 }
        func card(_ window: NSWindow) -> NSRect { window.frame.insetBy(dx: Desk.pad, dy: Desk.pad) }
        func blocked(_ window: NSWindow) -> Bool { others.contains { $0.insetBy(dx: 1, dy: 1).intersects(card(window)) } }
        var taken = others + all.filter { !blocked($0) }.map(card)
        for window in all where blocked(window) {
            let spot = Desk.free(card(window), from: taken, in: area)
            window.setFrameOrigin(NSPoint(x: spot.minX - Desk.pad, y: spot.minY - Desk.pad))
            taken.append(spot)
        }
    }

    func broadcast(_ event: String, _ payload: Any, except sender: WebHost?) { for host in hosts.values where host !== sender { host.send(event, payload) } }

    private func open(_ id: String) {
        let host = WebHost(page: "gadget.html", id: id, clear: true)
        let window = QuietPanel(size: NSSize(width: 300, height: 200))
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.contentView = host.holder
        host.window = window
        hosts[id] = host
        // On screen but clear until the page reports its size. macOS holds back a page whose window is not on screen.
        window.alphaValue = 0
        window.orderFront(nil)
    }

    func resize(_ host: WebHost, width: Double, height: Double) {
        guard let window = host.window, hosts[host.id] === host else { return }
        window.setContentSize(NSSize(width: min(max(width, 40), 1200), height: min(max(height, 30), 1200)))
        window.alphaValue = 1
        layout()
    }

    /// Positions are 0 to 1 across the free space, so they survive a change of display.
    private func position(_ id: String, _ host: WebHost) {
        guard let window = host.window, let area = NSScreen.screens.first?.visibleFrame else { return }
        let spot = Store.shared.dict("positions")[id] as? [String: Any] ?? [:]
        let x = CGFloat((spot["x"] as? NSNumber)?.doubleValue ?? 0.5)
        let y = CGFloat((spot["y"] as? NSNumber)?.doubleValue ?? 0.5)
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: area.minX + x * max(0, area.width - size.width),
                                      y: area.maxY - size.height - y * max(0, area.height - size.height)))
    }

    /// Clear space around the card inside its window.
    private static let pad: CGFloat = 14

    /// How far to nudge a card so it lines up with its neighbors, or with the middle of the screen. Zero when nothing is near.
    static func line(up card: NSRect, with others: [NSRect], in area: NSRect, reach: CGFloat = 7, gap: CGFloat = 14) -> NSSize {
        var x: [CGFloat] = [area.midX - card.midX], y: [CGFloat] = [area.midY - card.midY]
        for o in others {
            x += [o.minX - card.minX, o.maxX - card.maxX, o.midX - card.midX]
            y += [o.minY - card.minY, o.maxY - card.maxY, o.midY - card.midY]
            // Side by side, or one above the other, with an even gap.
            if card.minY < o.maxY, card.maxY > o.minY { x += [o.maxX + gap - card.minX, o.minX - gap - card.maxX] }
            if card.minX < o.maxX, card.maxX > o.minX { y += [o.maxY + gap - card.minY, o.minY - gap - card.maxY] }
        }
        func nearest(_ all: [CGFloat]) -> CGFloat { all.filter { abs($0) <= reach }.min { abs($0) < abs($1) } ?? 0 }
        return NSSize(width: nearest(x), height: nearest(y))
    }

    func drag(_ host: WebHost, phase: String) {
        guard let window = host.window, let area = NSScreen.screens.first?.visibleFrame else { return }
        let mouse = NSEvent.mouseLocation
        if phase == "start" { grab = (mouse, window.frame.origin); return }
        guard let grab else { return }
        let size = window.frame.size
        var origin = NSPoint(x: grab.origin.x + mouse.x - grab.mouse.x, y: grab.origin.y + mouse.y - grab.mouse.y)
        origin.x = min(max(origin.x, area.minX), max(area.minX, area.maxX - size.width))
        origin.y = min(max(origin.y, area.minY), max(area.minY, area.maxY - size.height))
        // Hold Command to place it freely.
        if !NSEvent.modifierFlags.contains(.command) {
            let others = hosts.values.filter { $0 !== host }.compactMap { $0.window?.frame.insetBy(dx: Desk.pad, dy: Desk.pad) }
            let lined = Desk.line(up: NSRect(origin: origin, size: size).insetBy(dx: Desk.pad, dy: Desk.pad), with: others, in: area)
            let now = lined != .zero
            origin.x += lined.width
            origin.y += lined.height
            // The trackpad taps as it falls into line.
            if now, !caught { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            caught = now
        }
        window.setFrameOrigin(origin)
        if phase == "end" {
            caught = false
            self.grab = nil
            var positions = Store.shared.dict("positions")
            positions[host.id] = ["x": Double((origin.x - area.minX) / max(1, area.width - size.width)),
                                  "y": Double((area.maxY - size.height - origin.y) / max(1, area.height - size.height))]
            App.shared.change(["positions": positions])
        }
    }
}

/// The panel that slides in from the edge of the screen.
@MainActor
final class SidePanel: NSObject, NSWindowDelegate {
    let host = WebHost(page: "panel.html", id: "panel", clear: true)
    private let window = QuietPanel(size: NSSize(width: 356, height: 700))
    private var visible = false
    private var byEdge = false
    private var atEdge = 0
    private var away = 0

    override init() {
        super.init()
        window.above = true
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.contentView = host.holder
        window.delegate = self
        host.setGlass(true, dark: true, radius: 24)
        host.window = window
        Pointer.follow("panel") { [weak self] in self?.watchEdge() }
    }

    private var onLeft: Bool { Store.shared.state["panelSide"] as? String == "left" }

    func toggle() { if visible { hide() } else { show(edge: false) } }

    private func show(edge: Bool) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame
        let width: CGFloat = 356
        window.setFrame(NSRect(x: onLeft ? area.minX : area.maxX - width, y: area.minY, width: width, height: area.height), display: true)
        visible = true
        Pointer.hurry("panel", true)
        byEdge = edge
        away = 0
        // It slides the last few points into place while it fades in.
        let rest = window.frame
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.alphaValue = 0
        window.setFrame(rest.offsetBy(dx: still ? 0 : slide, dy: 0), display: true)
        if edge { window.orderFrontRegardless() } else { window.makeKeyAndOrderFront(nil); window.makeFirstResponder(host.view) }
        animate(alpha: 1, to: rest, seconds: 0.24)
        host.send("panel", ["open": true, "focus": !edge])
    }

    private var slide: CGFloat { onLeft ? -22 : 22 }

    private func animate(alpha: CGFloat, to frame: NSRect, seconds: Double) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = seconds
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
            window.animator().alphaValue = alpha
            window.animator().setFrame(frame, display: true)
        }, completionHandler: nil)
    }

    func hide() {
        guard visible else { return }
        visible = false
        Pointer.hurry("panel", false)
        host.send("panel", ["open": false])
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        animate(alpha: 0, to: window.frame.offsetBy(dx: still ? 0 : slide, dy: 0), seconds: 0.16)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, !self.visible else { return }
            self.window.orderOut(nil)
        }
    }

    func setTone(dark: Bool) { host.setGlass(true, dark: dark, radius: 24) }

    func windowDidResignKey(_ notification: Notification) { hide() }

    /// Opens after a short rest at the screen edge and closes when the pointer moves away.
    private func watchEdge() {
        let mouse = NSEvent.mouseLocation
        if visible {
            guard byEdge, !window.isKeyWindow else { return }
            away = window.frame.insetBy(dx: -20, dy: -20).contains(mouse) ? 0 : away + 1
            if away > 3 { hide() }
            return
        }
        guard Store.shared.state["panelEdge"] as? Bool ?? true, NSEvent.pressedMouseButtons == 0,
              let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else { atEdge = 0; return }
        let frame = screen.frame
        let touching = onLeft ? mouse.x <= frame.minX + 1 : mouse.x >= frame.maxX - 2
        // The corners are left alone because macOS has its own hot corners.
        let inMiddle = mouse.y > frame.minY + frame.height * 0.2 && mouse.y < frame.maxY - frame.height * 0.2
        atEdge = touching && inMiddle ? atEdge + 1 : 0
        if atEdge == 3 { show(edge: true) }
    }
}
