// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// App icons in the color of the background. macOS 26 and later can tint all of them itself. Single apps get an icon of their own, the way
/// pasting one into Get Info does it: nothing inside the app changes, and taking it out brings the old one back.
@MainActor
enum Icons {
    static var canTintAll: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 }
    private static var folder: URL { Store.shared.folder.appendingPathComponent("icons", isDirectory: true) }
    private static var timer: Timer?

    static func start() {
        let timer = Timer(timeInterval: 3600, repeats: true) { _ in MainActor.assumeIsolated { renew() } }
        timer.tolerance = 300
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { renew() }
    }

    private static func file(_ path: String, _ kind: String) -> URL {
        let safe = path.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? String($0) : "-" }.joined()
        return folder.appendingPathComponent("\(safe).\(kind).png")
    }
    static func hasOwn(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path + "/Icon\r") }
    /// macOS keeps its own apps sealed.
    static func isSealed(_ path: String) -> Bool { path.hasPrefix("/System/") }

    /// Every app, with what kind of app its maker says it is.
    static func apps() -> [[String: Any]] {
        Launcher.apps().map { app in
            let path = app["path"] ?? "", facts = NSDictionary(contentsOfFile: path + "/Contents/Info.plist")
            return ["name": app["name"] ?? "", "path": path, "sealed": isSealed(path), "own": hasOwn(path), "kind": (facts?["LSApplicationCategoryType"] as? String ?? "").replacingOccurrences(of: "public.app-category.", with: "")]
        }
    }

    /// The icon the app came with, without macOS's tint and without an earlier one from here.
    static func original(_ path: String) -> String? {
        let saved = file(path, "was")
        if hasOwn(path), let data = try? Data(contentsOf: saved) { return "data:image/png;base64," + data.base64EncodedString() }
        let facts = NSDictionary(contentsOfFile: path + "/Contents/Info.plist")
        var image: NSImage?
        if let name = facts?["CFBundleIconFile"] as? String {
            let inside = path + "/Contents/Resources/" + (name.hasSuffix(".icns") ? name : name + ".icns")
            image = NSImage(contentsOfFile: inside)
        }
        guard let data = Pictures.encode(image ?? NSWorkspace.shared.icon(forFile: path), width: 512, height: 512, type: .png) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: saved)
        return "data:image/png;base64," + data.base64EncodedString()
    }

    /// Gives one app the picture the page has drawn.
    static func paint(_ path: String, _ base64: String) throws {
        guard !isSealed(path), path.hasSuffix(".app"), FileManager.default.fileExists(atPath: path) else { throw Problem(text: "macOS does not let anyone change that icon") }
        guard let data = Data(base64Encoded: base64), let image = NSImage(data: data) else { throw Problem(text: "No icon was made") }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard NSWorkspace.shared.setIcon(image, forFile: path, options: []), hasOwn(path) else { throw Problem(text: "permission") }
        try? data.write(to: file(path, "now"))
    }

    static func clear(_ paths: [String]) -> Int {
        var done = 0
        for path in paths where !isSealed(path) {
            try? FileManager.default.removeItem(at: file(path, "now"))
            if hasOwn(path), NSWorkspace.shared.setIcon(nil, forFile: path, options: []) { done += 1 }
        }
        return done
    }

    /// The Dock and the Finder keep pictures of icons, so they have to look again.
    static func show() {
        MacSettings.run("/usr/bin/killall", ["Dock"])
        App.shared.broadcast("icons", [:] as [String: Any])
    }

    /// An app that updates itself comes back with its own icon.
    private static func renew() {
        let chosen = Store.shared.dict("icons")["painted"] as? [String] ?? []
        var changed = false
        for path in chosen where FileManager.default.fileExists(atPath: path) && !hasOwn(path) {
            guard let image = NSImage(contentsOf: file(path, "now")) else { continue }
            if NSWorkspace.shared.setIcon(image, forFile: path, options: []) { changed = true }
        }
        if changed { show() }
    }

    static func allow() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles") { NSWorkspace.shared.open(url) }
    }
}

/// The order of the apps in the Dock, and the way back.
@MainActor
enum DockOrder {
    private static let dock = "com.apple.dock" as CFString, key = "persistent-apps" as CFString

    private static func read() -> [[String: Any]] {
        CFPreferencesSynchronize(dock, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesCopyValue(key, dock, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [[String: Any]] ?? []
    }

    static func path(_ tile: [String: Any]) -> String {
        let address = ((tile["tile-data"] as? [String: Any])?["file-data"] as? [String: Any])?["_CFURLString"] as? String ?? ""
        guard address.hasPrefix("file:") else { return address }
        return URL(string: address)?.path ?? ""
    }

    /// Every tile stays. The ones that were not mentioned, such as spaces, go to the end.
    static func sorted(_ tiles: [[String: Any]], by order: [String]) -> [[String: Any]] {
        let place = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return tiles.enumerated().sorted { a, b in
            let x = place[path(a.element)] ?? Int.max, y = place[path(b.element)] ?? Int.max
            return x == y ? a.offset < b.offset : x < y
        }.map { $0.element }
    }

    static func set(_ order: [String]) throws {
        let now = read()
        guard !now.isEmpty else { throw Problem(text: "The Dock has no apps of its own to arrange") }
        if Store.shared.state["dockBefore"] == nil || Store.shared.state["dockBefore"] is NSNull { App.shared.change(["dockBefore": now.map(path)]) }
        write(sorted(now, by: order))
    }

    static func putBack() throws {
        guard let before = Store.shared.state["dockBefore"] as? [String] else { throw Problem(text: "The Dock is as it was") }
        write(sorted(read(), by: before))
        App.shared.change(["dockBefore": NSNull()])
    }

    private static func write(_ tiles: [[String: Any]]) {
        CFPreferencesSetValue(key, tiles as NSArray, dock, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(dock, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        MacSettings.run("/usr/bin/killall", ["Dock"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { App.shared.broadcast("dock", Launcher.dock()) }
    }
}
