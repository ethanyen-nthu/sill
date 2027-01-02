// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Moves and resizes the window you are working in.
@MainActor
enum Tiler {
    /// Zones as fractions of the usable screen: x, y (from the top), width, height.
    static let zones: [String: (CGFloat, CGFloat, CGFloat, CGFloat)] = [
        "left": (0, 0, 0.5, 1), "right": (0.5, 0, 0.5, 1),
        "top": (0, 0, 1, 0.5), "bottom": (0, 0.5, 1, 0.5),
        "topLeft": (0, 0, 0.5, 0.5), "topRight": (0.5, 0, 0.5, 0.5),
        "bottomLeft": (0, 0.5, 0.5, 0.5), "bottomRight": (0.5, 0.5, 0.5, 0.5),
        "leftThird": (0, 0, 1 / 3, 1), "middleThird": (1 / 3, 0, 1 / 3, 1), "rightThird": (2 / 3, 0, 1 / 3, 1),
        "fill": (0, 0, 1, 1), "center": (0.15, 0.08, 0.7, 0.84),
    ]

    /// The last app in front that was not Sill, so the side panel acts on your work and not on itself.
    static var lastApp: NSRunningApplication?

    static var allowed: Bool { AXIsProcessTrusted() }

    private static var asked = false

    /// macOS ties this permission to one exact copy of the app. After an update the old entry still looks switched on
    /// but no longer counts, so it is cleared first. Otherwise there would be nothing left to switch on.
    static func askPermission() {
        if !asked, let id = Bundle.main.bundleIdentifier {
            asked = true
            MacSettings.run("/usr/bin/tccutil", ["reset", "Accessibility", id])
        }
        App.shared.waitForPermission()
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Pressing the same half again steps through a third and two thirds.
    static func part(for zone: String, step: Int) -> (CGFloat, CGFloat, CGFloat, CGFloat)? {
        guard let part = zones[zone] else { return nil }
        let share = [CGFloat(0.5), CGFloat(1) / 3, CGFloat(2) / 3][step % 3]
        switch zone {
        case "left": return (0, 0, share, 1)
        case "right": return (1 - share, 0, share, 1)
        case "top": return (0, 0, 1, share)
        case "bottom": return (0, 1 - share, 1, share)
        default: return part
        }
    }

    /// Where a part of the screen lands, measured from the top left of the first display as Accessibility does.
    static func target(_ part: (CGFloat, CGFloat, CGFloat, CGFloat), area: CGRect, top: CGFloat, gap: CGFloat) -> CGRect {
        // Half a gap on every side of the zone plus half around the screen gives even gaps everywhere.
        let inner = area.insetBy(dx: gap / 2, dy: gap / 2)
        return CGRect(x: inner.minX + part.0 * inner.width + gap / 2, y: (top - inner.maxY) + part.1 * inner.height + gap / 2,
                      width: part.2 * inner.width - gap, height: part.3 * inner.height - gap)
    }

    /// Even cells for a number of windows. A short last row is stretched to fill the width.
    static func grid(_ count: Int) -> [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        guard count > 0 else { return [] }
        let columns = Int(Double(count).squareRoot().rounded(.up)), rows = Int((Double(count) / Double(columns)).rounded(.up))
        return (0..<count).map { index in
            let row = index / columns, inRow = row == rows - 1 ? count - columns * (rows - 1) : columns
            return (CGFloat(index % columns) / CGFloat(inRow), CGFloat(row) / CGFloat(rows), 1 / CGFloat(inRow), 1 / CGFloat(rows))
        }
    }

    private struct Placed { let window: AXUIElement; let before: CGRect; var after: CGRect; var zone: String; var step: Int }
    private static var history: [Placed] = []

    static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 12 && abs(a.minY - b.minY) < 12 && abs(a.width - b.width) < 40 && abs(a.height - b.height) < 40
    }

    static var gap: CGFloat { CGFloat((Store.shared.state["windowGap"] as? NSNumber)?.doubleValue ?? 0) }

    static func place(_ zone: String) {
        guard allowed else { askPermission(); return }
        if zone == "arrange" { arrangeAll(); return }
        guard let window = focusedWindow(), let frame = frame(of: window) else { NSSound.beep(); return }
        let known = history.firstIndex { CFEqual($0.window, window) }
        if zone == "putBack" {
            guard let known else { NSSound.beep(); return }
            move(window, to: history.remove(at: known).before)
            return
        }
        let screens = NSScreen.screens
        guard let primary = screens.first else { return }
        let top = primary.frame.maxY
        // Accessibility measures from the top left of the first display, AppKit from the bottom left.
        let middle = NSPoint(x: frame.midX, y: top - frame.midY)
        let index = screens.firstIndex { $0.frame.contains(middle) } ?? 0
        var screen = screens[index]
        var step = 0
        var part: (CGFloat, CGFloat, CGFloat, CGFloat)

        if zone == "nextDisplay" {
            guard screens.count > 1 else { NSSound.beep(); return }
            let from = screen.visibleFrame
            screen = screens[(index + 1) % screens.count]
            part = ((frame.minX - from.minX) / from.width, (frame.minY - (top - from.maxY)) / from.height,
                    min(1, frame.width / from.width), min(1, frame.height / from.height))
            part.0 = min(max(part.0, 0), 1 - part.2)
            part.1 = min(max(part.1, 0), 1 - part.3)
        } else {
            if let known, history[known].zone == zone, near(history[known].after, frame) { step = history[known].step + 1 }
            guard let found = Self.part(for: zone, step: step) else { return }
            part = found
        }
        move(window, to: target(part, area: screen.visibleFrame, top: top, gap: gap))
        // What the app really did can differ a little from what was asked, such as a terminal that sizes by whole lines.
        let after = self.frame(of: window) ?? frame
        let before = known.map { near(history[$0].after, frame) ? history[$0].before : frame } ?? frame
        if let known { history.remove(at: known) }
        history.append(Placed(window: window, before: before, after: after, zone: zone, step: step))
        if history.count > 60 { history.removeFirst() }
    }

    /// Lays out every window on the main display side by side.
    private static func arrangeAll() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first, let top = NSScreen.screens.first?.frame.maxY else { return }
        let windows = Workspaces.visible().filter { window in
            guard let frame = frame(of: window) else { return false }
            return screen.frame.contains(NSPoint(x: frame.midX, y: top - frame.midY))
        }
        guard !windows.isEmpty else { NSSound.beep(); return }
        for (window, part) in zip(windows, grid(windows.count)) {
            let before = frame(of: window) ?? .zero
            move(window, to: target(part, area: screen.visibleFrame, top: top, gap: gap))
            history.removeAll { CFEqual($0.window, window) }
            history.append(Placed(window: window, before: before, after: frame(of: window) ?? .zero, zone: "arrange", step: 0))
        }
    }

    private static func focusedWindow() -> AXUIElement? {
        guard let app = lastApp, !app.isTerminated else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        for name in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
               let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
                return (value as! AXUIElement)
            }
        }
        return nil
    }

    static func frame(of window: AXUIElement) -> CGRect? {
        var place: CFTypeRef?
        var extent: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &place) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &extent) == .success,
              let place, let extent else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(place as! AXValue, .cgPoint, &point),
              AXValueGetValue(extent as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    static func move(_ window: AXUIElement, to rect: CGRect) {
        var point = rect.origin
        var size = rect.size
        guard let place = AXValueCreate(.cgPoint, &point), let extent = AXValueCreate(.cgSize, &size) else { return }
        // Size is set twice because an app may refuse a size that would not fit at its old position.
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, place)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, extent)
    }
}

/// Shortcuts that work in every app. They need no permission.
@MainActor
enum Hotkeys {
    private static var registered: [EventHotKeyRef] = []
    private static var actions: [UInt32: () -> Void] = [:]
    private static var installed = false

    private static let tiles: [(String, Int)] = [
        ("left", kVK_LeftArrow), ("right", kVK_RightArrow), ("top", kVK_UpArrow), ("bottom", kVK_DownArrow),
        ("topLeft", kVK_ANSI_U), ("topRight", kVK_ANSI_I), ("bottomLeft", kVK_ANSI_J), ("bottomRight", kVK_ANSI_K),
        ("leftThird", kVK_ANSI_D), ("middleThird", kVK_ANSI_F), ("rightThird", kVK_ANSI_G),
        ("fill", kVK_Return), ("center", kVK_ANSI_C), ("nextDisplay", kVK_ANSI_N), ("putBack", kVK_ANSI_Z), ("arrange", kVK_ANSI_A),
    ]

    static let arrows: Set<String> = ["left", "right", "top", "bottom"]

    /// Shortcuts people chose themselves win. An empty choice turns one off.
    static func reload() {
        install()
        for ref in registered { UnregisterEventHotKey(ref) }
        registered = []
        actions = [:]
        guard !paused else { return }
        let state = Store.shared.state
        let chosen = Store.shared.dict("keys")
        func bind(_ name: String, _ key: Int?, _ modifiers: Int, _ action: @escaping () -> Void) {
            if let own = chosen[name] {
                guard let own = own as? [String: Any], let key = own["key"] as? Int, let modifiers = own["mods"] as? Int else { return }
                add(key, modifiers, action)
            } else if let key { add(key, modifiers, action) }
        }
        if state["panelKey"] as? Bool ?? true { bind("panel", kVK_Space, optionKey) { App.shared.panel?.toggle() } }
        bind("island", nil, 0) { App.shared.island?.toggle() }
        bind("clean", nil, 0) { CleanDesktop.toggle() }
        bind("focus", nil, 0) { Focus.set(!Focus.on) }
        bind("hideOthers", nil, 0) { Focus.hideOthers() }
        bind("color", nil, 0) { Picker.pick() }
        bind("copytext", nil, 0) { Reader.start() }
        bind("standBy", nil, 0) { StandBy.showing ? StandBy.end() : StandBy.show() }
        bind("break", nil, 0) { Breaks.showing ? Breaks.end() : Breaks.show() }
        if state["windowKeys"] as? Bool ?? true {
            var modifiers = controlKey | optionKey
            if state["windowModifier"] as? String == "ctrl-opt-cmd" { modifiers |= cmdKey }
            // The four arrows are enough to remember. The rest wait until someone asks for them, or sets one.
            let all = state["windowLetters"] as? Bool ?? false
            for (zone, key) in tiles { bind(zone, all || arrows.contains(zone) ? key : nil, modifiers) { Tiler.place(zone) } }
        }
        for routine in state["routines"] as? [[String: Any]] ?? [] {
            guard let id = routine["id"] as? String else { continue }
            // The same keys start it and end it.
            bind("routine-\(id)", nil, 0) { if Routines.running == id { Routines.end() } else { try? Routines.begin(id) } }
        }
        for (index, workspace) in (state["workspaces"] as? [[String: Any]] ?? []).enumerated() where index < 9 {
            bind("workspace-\(workspace["id"] as? String ?? "")", nil, 0) { try? Workspaces.restore(workspace["windows"] as? [[String: Any]] ?? []) }
        }
    }

    /// While a new shortcut is being typed, the old ones must not fire.
    static var paused = false { didSet { if paused != oldValue { reload() } } }

    private static func add(_ key: Int, _ modifiers: Int, _ action: @escaping () -> Void) {
        let id = UInt32(actions.count + 1)
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x53494C4C), id: id)
        let status = RegisterEventHotKey(UInt32(key), UInt32(modifiers), hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return }
        registered.append(ref)
        actions[id] = action
    }

    static var count: Int { registered.count }
    static func fire(_ id: UInt32) { actions[id]?() }

    private static func install() {
        guard !installed else { return }
        installed = true
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let number = id.id
            DispatchQueue.main.async { Hotkeys.fire(number) }
            return noErr
        }, 1, &kind, nil, nil)
    }
}
