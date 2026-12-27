// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices

/// Reads another app's menu bar, so any of its commands can be a button in the island. Needs the Accessibility permission.
@MainActor
enum Menus {
    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }

    private static func title(_ element: AXUIElement) -> String { value(element, "AXTitle") as? String ?? "" }

    /// The entries of a menu. Each one can hold a menu of its own.
    private static func entries(_ element: AXUIElement) -> [AXUIElement] {
        let inside = value(element, "AXChildren") as? [AXUIElement] ?? []
        if inside.count == 1, value(inside[0], "AXRole") as? String == "AXMenu" { return value(inside[0], "AXChildren") as? [AXUIElement] ?? [] }
        return inside
    }

    private static func bar(_ path: String) throws -> (NSRunningApplication, [AXUIElement]) {
        guard Tiler.allowed else { throw Problem(text: "Turn on Sill in Accessibility, then try again") }
        let place = URL(fileURLWithPath: path).standardizedFileURL.path
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.standardizedFileURL.path == place }) else {
            throw Problem(text: "Open \(((path as NSString).lastPathComponent as NSString).deletingPathExtension) first")
        }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.6)
        guard let found = value(element, "AXMenuBar"), CFGetTypeID(found) == AXUIElementGetTypeID() else { throw Problem(text: "That app has no menus") }
        return (app, value(found as! AXUIElement, "AXChildren") as? [AXUIElement] ?? [])
    }

    static func list(_ path: String) throws -> [[String]] {
        let (_, menus) = try bar(path), began = Date()
        var out: [[String]] = []
        func walk(_ element: AXUIElement, _ steps: [String]) {
            guard steps.count < 4, out.count < 500, Date().timeIntervalSince(began) < 4 else { return }
            for entry in entries(element) {
                let name = title(entry)
                guard !name.isEmpty else { continue }
                if entries(entry).isEmpty { out.append(steps + [name]) } else { walk(entry, steps + [name]) }
            }
        }
        // The first one is the Apple menu, which belongs to macOS.
        for menu in menus.dropFirst() where !title(menu).isEmpty { walk(menu, [title(menu)]) }
        return out
    }

    static func press(_ path: String, _ steps: [String]) throws {
        if !NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.path == path }), Tiler.allowed {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            throw Problem(text: "It is opening. Try again in a moment")
        }
        let (app, menus) = try bar(path)
        guard let last = steps.last, var here = menus.dropFirst().first(where: { title($0) == steps.first }) else { throw Problem(text: "That menu is gone") }
        for step in steps.dropFirst() {
            guard let found = entries(here).first(where: { title($0) == step }) else { throw Problem(text: "“\(last)” is not in the menu right now") }
            here = found
        }
        guard value(here, "AXEnabled") as? Bool ?? true else { throw Problem(text: "“\(last)” cannot be used right now") }
        // Most commands act on the app's front window, so it comes forward first.
        app.unhide()
        app.activate(options: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { AXUIElementPerformAction(here, "AXPress" as CFString) }
    }
}
