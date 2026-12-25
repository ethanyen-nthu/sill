// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices

/// Lists open windows, jumps to one, and saves and restores where windows sit. Needs the Accessibility permission.
@MainActor
enum Workspaces {
    private struct Item { let element: AXUIElement; let app: NSRunningApplication; let title: String }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }

    private static func windows(of app: NSRunningApplication) -> [Item] {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // One stuck app must not hold everything up.
        AXUIElementSetMessagingTimeout(element, 0.4)
        guard let list = value(element, kAXWindowsAttribute) as? [AXUIElement] else { return [] }
        return list.compactMap { window in
            guard value(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { return nil }
            return Item(element: window, app: app, title: value(window, kAXTitleAttribute) as? String ?? "")
        }
    }

    private static var apps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    }

    static func visible() -> [AXUIElement] {
        apps.filter { !$0.isHidden }.flatMap { windows(of: $0) }.filter { !(value($0.element, kAXMinimizedAttribute) as? Bool ?? false) }.map { $0.element }
    }

    // MARK: Open windows

    private static var shown: [Item] = []

    static func list() throws -> [[String: Any]] {
        guard Tiler.allowed else { throw Problem(text: "permission") }
        shown = apps.flatMap { windows(of: $0) }
        return shown.enumerated().map { index, item in
            ["id": index, "title": item.title.isEmpty ? (item.app.localizedName ?? "Window") : item.title,
             "app": item.app.localizedName ?? "", "path": item.app.bundleURL?.path ?? "",
             "small": value(item.element, kAXMinimizedAttribute) as? Bool ?? false]
        }
    }

    static func jump(_ id: Int) throws {
        guard shown.indices.contains(id), !shown[id].app.isTerminated else { throw Problem(text: "That window is gone") }
        let item = shown[id]
        AXUIElementSetAttributeValue(item.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementSetAttributeValue(item.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(item.element, kAXRaiseAction as CFString)
        item.app.activate(options: [])
    }

    // MARK: Saved arrangements

    /// Places are kept as parts of a display, so they still fit after a change of screen.
    static func capture() throws -> [[String: Any]] {
        guard Tiler.allowed else { Tiler.askPermission(); throw Problem(text: "Turn on Sill in Accessibility, then try again") }
        guard let top = NSScreen.screens.first?.frame.maxY else { return [] }
        let found = apps.flatMap { windows(of: $0) }.compactMap { item -> [String: Any]? in
            guard !(value(item.element, kAXMinimizedAttribute) as? Bool ?? false), let bundle = item.app.bundleIdentifier,
                  let frame = Tiler.frame(of: item.element) else { return nil }
            let middle = NSPoint(x: frame.midX, y: top - frame.midY)
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(middle) }) else { return nil }
            let area = screen.visibleFrame
            return ["bundle": bundle, "app": item.app.localizedName ?? "", "path": item.app.bundleURL?.path ?? "", "title": item.title,
                    "screen": screen.idString, "x": Double((frame.minX - area.minX) / area.width),
                    "y": Double((frame.minY - (top - area.maxY)) / area.height),
                    "w": Double(frame.width / area.width), "h": Double(frame.height / area.height)]
        }
        guard !found.isEmpty else { throw Problem(text: "There are no windows open on this desktop") }
        return found
    }

    static func restore(_ saved: [[String: Any]]) throws {
        guard Tiler.allowed else { Tiler.askPermission(); throw Problem(text: "Turn on Sill in Accessibility, then try again") }
        for (bundle, places) in Dictionary(grouping: saved, by: { $0["bundle"] as? String ?? "" }) where !bundle.isEmpty {
            if NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { continue }
                let how = NSWorkspace.OpenConfiguration()
                how.activates = false
                NSWorkspace.shared.openApplication(at: url, configuration: how, completionHandler: nil)
                settle(bundle, places, tries: 20)
            } else {
                settle(bundle, places, tries: 1)
            }
        }
    }

    /// An app that was just opened needs a moment before it has a window to place.
    private static func settle(_ bundle: String, _ places: [[String: Any]], tries: Int) {
        guard tries > 0 else { return }
        var open = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first.map { windows(of: $0) } ?? []
        guard !open.isEmpty else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { settle(bundle, places, tries: tries - 1) }
            return
        }
        // Windows with the same title go back first. Whatever is left is placed in order.
        var rest: [[String: Any]] = []
        for place in places {
            if let index = open.firstIndex(where: { $0.title == place["title"] as? String }) { put(open.remove(at: index).element, place) }
            else { rest.append(place) }
        }
        for (item, place) in zip(open, rest) { put(item.element, place) }
    }

    private static func put(_ window: AXUIElement, _ place: [String: Any]) {
        guard let screen = NSScreen.screens.first(where: { $0.idString == place["screen"] as? String }) ?? NSScreen.screens.first,
              let top = NSScreen.screens.first?.frame.maxY else { return }
        func part(_ key: String) -> CGFloat { CGFloat((place[key] as? NSNumber)?.doubleValue ?? 0) }
        let area = screen.visibleFrame
        AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        Tiler.move(window, to: CGRect(x: area.minX + part("x") * area.width, y: (top - area.maxY) + part("y") * area.height,
                                      width: part("w") * area.width, height: part("h") * area.height))
    }
}
