// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// The Dock, Finder and appearance settings Sill may change. Nothing outside this list is ever written.
@MainActor
enum MacSettings {
    enum Kind { case bool, int, string, noDelay, choice([String]), folder, color }

    struct Item {
        let domain: String
        let key: String
        let kind: Kind
        let fallback: Any
        let restart: String?
    }

    static let global = "NSGlobalDomain"

    static let items: [String: Item] = [
        "dockPosition": Item(domain: "com.apple.dock", key: "orientation", kind: .string, fallback: "bottom", restart: "Dock"),
        "dockSize": Item(domain: "com.apple.dock", key: "tilesize", kind: .int, fallback: 48, restart: "Dock"),
        "dockHide": Item(domain: "com.apple.dock", key: "autohide", kind: .bool, fallback: false, restart: "Dock"),
        "dockFast": Item(domain: "com.apple.dock", key: "autohide-delay", kind: .noDelay, fallback: false, restart: "Dock"),
        "dockMagnify": Item(domain: "com.apple.dock", key: "magnification", kind: .bool, fallback: false, restart: "Dock"),
        "dockRecents": Item(domain: "com.apple.dock", key: "show-recents", kind: .bool, fallback: true, restart: "Dock"),
        "desktopIcons": Item(domain: "com.apple.finder", key: "CreateDesktop", kind: .bool, fallback: true, restart: "Finder"),
        "pathBar": Item(domain: "com.apple.finder", key: "ShowPathbar", kind: .bool, fallback: false, restart: "Finder"),
        "statusBar": Item(domain: "com.apple.finder", key: "ShowStatusBar", kind: .bool, fallback: false, restart: "Finder"),
        "foldersFirst": Item(domain: "com.apple.finder", key: "_FXSortFoldersFirst", kind: .bool, fallback: false, restart: "Finder"),
        "hiddenFiles": Item(domain: "com.apple.finder", key: "AppleShowAllFiles", kind: .bool, fallback: false, restart: "Finder"),
        "extensions": Item(domain: global, key: "AppleShowAllExtensions", kind: .bool, fallback: false, restart: "Finder"),
        "shotFolder": Item(domain: "com.apple.screencapture", key: "location", kind: .folder, fallback: "~/Desktop", restart: "SystemUIServer"),
        "shotFormat": Item(domain: "com.apple.screencapture", key: "type", kind: .choice(["png", "jpg", "heic"]), fallback: "png", restart: "SystemUIServer"),
        "shotShadow": Item(domain: "com.apple.screencapture", key: "disable-shadow", kind: .bool, fallback: false, restart: "SystemUIServer"),
        "shotPreview": Item(domain: "com.apple.screencapture", key: "show-thumbnail", kind: .bool, fallback: true, restart: nil),
        "iconStyle": Item(domain: global, key: "AppleIconAppearanceTheme", kind: .choice(["TintedDark", "TintedLight", "ClearDark", "ClearLight", "RegularDark", "RegularLight", "RegularAutomatic"]), fallback: "", restart: "Dock"),
        "iconTintName": Item(domain: global, key: "AppleIconAppearanceTintColor", kind: .choice(["Other"]), fallback: "", restart: nil),
        "iconTint": Item(domain: global, key: "AppleIconAppearanceCustomTintColor", kind: .color, fallback: "", restart: "Dock"),
        "accent": Item(domain: global, key: "AppleAccentColor", kind: .int, fallback: 99, restart: nil),
    ]

    private static var waiting: Set<String> = []

    // MARK: Reading

    private static func raw(_ item: Item) -> Any? {
        let domain: CFString = item.domain == global ? kCFPreferencesAnyApplication : item.domain as CFString
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesCopyValue(item.key as CFString, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    static var isDark: Bool {
        let item = Item(domain: global, key: "AppleInterfaceStyle", kind: .string, fallback: "Light", restart: nil)
        return (raw(item) as? String) == "Dark"
    }

    static func current() -> [String: Any] {
        var out: [String: Any] = ["dark": isDark]
        for (id, item) in items {
            let value = raw(item)
            switch item.kind {
            case .bool:
                if let number = value as? NSNumber { out[id] = number.boolValue }
                else if let text = value as? String { out[id] = ["1", "true", "yes"].contains(text.lowercased()) }
                else { out[id] = item.fallback }
            case .int: out[id] = (value as? NSNumber)?.intValue ?? item.fallback
            case .string, .choice, .folder, .color: out[id] = (value as? String) ?? item.fallback
            case .noDelay: out[id] = (value as? NSNumber).map { $0.doubleValue == 0 } ?? false
            }
        }
        return out
    }

    // MARK: Writing

    static func set(_ changes: [String: Any]) {
        rememberOriginals()
        for (id, value) in changes {
            if id == "dark" {
                if let on = value as? Bool, on != isDark { setDark(on) }
                continue
            }
            guard let item = items[id] else { continue }
            switch item.kind {
            case .bool:
                guard let on = value as? Bool else { continue }
                write(item, ["-bool", on ? "true" : "false"])
            case .int:
                guard let number = (value as? NSNumber)?.intValue else { continue }
                if id == "accent" {
                    // 99 stands for "multicolor", which macOS stores as no value at all.
                    if number == 99 { remove(item) }
                    else if (-1...6).contains(number) { write(item, ["-int", String(number)]) }
                    announceAccent()
                } else {
                    write(item, ["-int", String(min(max(number, 16), 128))])
                }
            case .string:
                guard let text = value as? String, ["left", "bottom", "right"].contains(text) else { continue }
                write(item, ["-string", text])
            case .color:
                guard let text = value as? String, text.range(of: #"^[01]\.\d{1,6} [01]\.\d{1,6} [01]\.\d{1,6} 1\.0$"#, options: .regularExpression) != nil else { continue }
                write(item, ["-string", text])
            case .choice(let allowed):
                if id == "iconStyle", value as? String == "" { remove(item); break }
                guard let text = value as? String, allowed.contains(text) else { continue }
                write(item, ["-string", text])
            case .folder:
                guard let path = value as? String else { continue }
                var isFolder: ObjCBool = false
                if path == "~/Desktop" { remove(item) }
                else if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue { write(item, ["-string", path]) }
                else { continue }
            case .noDelay:
                guard let on = value as? Bool else { continue }
                if on { write(item, ["-float", "0"]) } else { remove(item) }
            }
            if let app = item.restart { restartSoon(app) }
        }
    }

    private static func write(_ item: Item, _ value: [String]) {
        run("/usr/bin/defaults", ["write", item.domain, item.key] + value)
    }

    private static func remove(_ item: Item) {
        guard raw(item) != nil else { return }
        run("/usr/bin/defaults", ["delete", item.domain, item.key])
    }

    private static func setDark(_ on: Bool) {
        let script = "tell application \"System Events\" to tell appearance preferences to set dark mode to \(on)"
        // Not waited for: the first time, macOS shows a permission question.
        run("/usr/bin/osascript", ["-e", script], wait: false)
    }

    private static func announceAccent() {
        let center = DistributedNotificationCenter.default()
        for name in ["AppleColorPreferencesChangedNotification", "AppleAquaColorVariantChanged"] {
            center.postNotificationName(Notification.Name(name), object: nil, userInfo: nil, deliverImmediately: true)
        }
    }

    /// The Dock and Finder only read their settings at launch. Several changes in a row cause one restart.
    private static func restartSoon(_ app: String) {
        guard waiting.insert(app).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            waiting.remove(app)
            run("/usr/bin/killall", [app])
        }
    }

    @discardableResult
    static func run(_ tool: String, _ arguments: [String], wait: Bool = true) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        guard wait else { return true }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    // MARK: Putting things back

    /// Saved once, before the first change, so "Restore" returns to how the Mac was before Sill.
    static func rememberOriginals() {
        let store = Store.shared
        if let saved = store.state["originals"] as? [String: Any], var values = saved["values"] as? [String: Any] {
            // Settings that a newer Sill has learned to change.
            let missing = items.filter { values[$0.key] == nil }
            guard !missing.isEmpty else { return }
            for (id, item) in missing { values[id] = raw(item) ?? NSNull() }
            store.patch(["originals": saved.merging(["values": values]) { $1 }])
            return
        }
        var values: [String: Any] = [:]
        for (id, item) in items { values[id] = raw(item) ?? NSNull() }
        var pictures: [String: String] = [:]
        for screen in NSScreen.screens {
            if let url = NSWorkspace.shared.desktopImageURL(for: screen) { pictures[screen.idString] = url.path }
        }
        store.patch(["originals": ["values": values, "dark": isDark, "pictures": pictures] as [String: Any]])
    }

    static func restore() {
        let saved = Store.shared.dict("originals")
        guard let values = saved["values"] as? [String: Any] else { return }
        // Otherwise the next change of day and night would undo the restore.
        DayNight.turnOff()
        for (id, item) in items {
            guard let value = values[id] else { continue }
            if value is NSNull { remove(item) }
            else if let number = value as? NSNumber {
                switch item.kind {
                case .bool: write(item, ["-bool", number.boolValue ? "true" : "false"])
                case .noDelay: write(item, ["-float", number.stringValue])
                default: write(item, ["-int", number.stringValue])
                }
            } else if let text = value as? String { write(item, ["-string", text]) }
        }
        announceAccent()
        if let dark = saved["dark"] as? Bool, dark != isDark { setDark(dark) }
        for app in ["Dock", "Finder", "SystemUIServer"] { restartSoon(app) }
        Wallpaper.restore(saved["pictures"] as? [String: String] ?? [:])
        // The next change takes a fresh restore point.
        Store.shared.patch(["originals": NSNull()])
    }
}

extension NSScreen {
    var idString: String {
        let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        return number?.stringValue ?? "0"
    }
}
