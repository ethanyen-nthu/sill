// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Background, icons and folders change together, so they also go back together.
@MainActor
enum Matching {
    private static let kept = ["look", "background", "style", "auto", "schedule", "phase", "mode", "dayNight", "backgroundFiles", "icons", "tint"]
    private static let mac = ["iconStyle", "iconTintName", "iconTint", "accent"]
    /// What a look changes on the desktop.
    static let scene = ["look", "background", "style", "gadgets", "positions", "clock", "gadgetsHidden", "auto", "schedule", "phase", "mode", "dayNight", "backgroundFiles"]

    /// How things are now, pictures included, because the files themselves are cleared away after a while.
    static func capture(_ kept: [String], in name: String) -> [String: Any] {
        let store = Store.shared, folder = store.folder.appendingPathComponent(name, isDirectory: true)
        var state: [String: Any] = [:], files: [String: String] = [:]
        for key in kept { state[key] = store.state[key] ?? NSNull() }
        let old = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for screen in NSScreen.screens {
            guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else { continue }
            guard url.path.hasPrefix(store.folder.path) else { files[screen.idString] = url.path; continue }
            let copy = folder.appendingPathComponent("\(screen.idString)-\(Int(Date().timeIntervalSince1970 * 1000)).jpg")
            if (try? FileManager.default.copyItem(at: url, to: copy)) != nil { files[screen.idString] = copy.path }
        }
        // Last, because the picture on show may be one of these.
        for url in old where !files.values.contains(url.path) { try? FileManager.default.removeItem(at: url) }
        return ["state": state, "files": files, "mine": store.state["backgroundFiles"] is [String: Any]]
    }

    static func putBack(_ before: [String: Any]) {
        var state = before["state"] as? [String: Any] ?? [:]
        state["backgroundFiles"] = nil
        let files = before["files"] as? [String: String] ?? [:]
        if before["mine"] as? Bool ?? false, !files.isEmpty { Wallpaper.use(files) } else if !files.isEmpty { Wallpaper.restore(files) }
        App.shared.change(state)
    }

    static func remember() {
        var before = capture(kept, in: "Before")
        before["mac"] = MacSettings.current().filter { mac.contains($0.key) }
        Store.shared.patch(["beforeMatch": before])
    }

    static func undo() -> [String: Any]? {
        let store = Store.shared, before = store.dict("beforeMatch")
        guard var state = before["state"] as? [String: Any] else { return nil }
        // Ticked apps and folders that were colored since then get their own icons back. Their earlier color is drawn again by the page.
        _ = Icons.clear(store.dict("icons")["painted"] as? [String] ?? [])
        _ = Folders.clearAll()
        var earlier: [String: Any] = [:]
        for key in ["icons", "tint"] { earlier[key] = (state[key] as? [String: Any])?["painted"] as? [String] ?? [] }
        for key in ["icons", "tint"] { if let old = state[key] as? [String: Any] { state[key] = old.merging(["painted": [String]()]) { $1 } } }
        store.patch(["beforeMatch": NSNull()])
        putBack(before.merging(["state": state]) { $1 })
        MacSettings.set(before["mac"] as? [String: Any] ?? [:])
        Icons.show()
        App.shared.refreshMacSoon()
        return earlier
    }
}
