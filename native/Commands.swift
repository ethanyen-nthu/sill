// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ServiceManagement

struct Problem: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

/// Everything the pages can ask the app to do.
@MainActor
enum Commands {
    private static let editable: Set<String> = [
        "look", "background", "style", "gadgets", "positions", "notes", "todos", "clock", "weather", "myLooks",
        "everySpace", "gadgetsHidden", "panelSide", "panelEdge", "panelKey", "pins", "folders",
        "windowKeys", "windowModifier", "windowGap", "world", "countdown", "frame", "dayNight", "keys", "workspaces", "clipboard", "seen", "focus", "fresh", "filesAsked",
        "habits", "breaks", "standBy", "swatches", "links", "engine", "island", "shelf", "apps", "claude", "makeRoom", "icons", "groups", "tint", "weekly", "modes", "saved", "windowLetters", "routines",
    ]

    static func run(_ command: String, _ args: [String: Any], from host: WebHost) throws -> Any? {
        let app = App.shared
        // The self-test draws everything but leaves the Mac as it is.
        if SelfTest.folder != nil, !SelfTest.real {
            if command == "setBackground" { SelfTest.note(args["images"] as? [[String: Any]] ?? []); return nil }
            if ["mac", "restore", "timer", "music", "open", "tile", "web", "pickColor", "breakNow", "standBy", "lyricBar", "setVolume", "airDrop", "reveal", "sidePanel", "arrangeDock", "dockBack", "paintIcon", "clearIcons", "showIcons", "allowIcons", "askUsage", "tidyPlan", "tidy", "untidy", "tidyWeekly", "matchFolders", "clearFolders", "countFolders", "remember", "unmatch", "backdrop", "dayNight", "switchMode", "studio", "startRoutine", "endRoutine", "extendRoutine", "readScreen", "newest"].contains(command) { return nil }
        }
        switch command {
        case "boot": return app.snapshot()
        case "patch":
            guard var changes = args["changes"] as? [String: Any] else { throw Problem(text: "Nothing to save") }
            // Which folders are colored is known here. A page that has not heard yet must not make Sill forget one.
            if let tint = changes["tint"] as? [String: Any] { changes["tint"] = tint.merging(Store.shared.dict("tint").filter { ["painted", "own", "last"].contains($0.key) }) { $1 } }
            app.change(changes.filter { editable.contains($0.key) }, except: host)
        case "setBackground":
            guard let images = args["images"] as? [[String: Any]], !images.isEmpty else { throw Problem(text: "No picture was made") }
            if SelfTest.real { SelfTest.note(images) }
            do { try Wallpaper.set(images) } catch { throw Problem(text: "The picture could not be saved: \(error.localizedDescription)") }
        case "pickPhoto": return Wallpaper.pickPhoto()
        case "photoThumb": return Wallpaper.photoThumb(args["id"] as? String)
        case "backdrop": Backdrop.hand(to: args["owner"] as? String ?? "me")
        case "readScreen":
            app.tuck()
            app.island?.hide()
            // The island and the panel should be out of the way first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { Reader.start() }
        case "newest": return Newest.list(["Downloads", "Desktop"].map { URL(fileURLWithPath: NSHomeDirectory() + "/" + $0) })
        case "startRoutine":
            app.tuck()
            try Routines.begin(args["id"] as? String ?? "")
        case "endRoutine": Routines.end()
        case "extendRoutine": Routines.extend(15)
        case "openApps": return Routines.openApps()
        case "switchMode": try DayNight.switchOver(to: args["to"] as? String)
        case "currentPicture": return Wallpaper.current()
        case "photo": return Wallpaper.photoData(args["id"] as? String)
        case "pickColors": return Wallpaper.pickForColors()
        case "pickColor":
            app.tuck()
            // The panel slides away first, so it is not in the way.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { Picker.pick() }
        case "web":
            guard let url = web(args["url"] as? String ?? ""), NSWorkspace.shared.open(url) else { throw Problem(text: "That address could not be opened") }
            app.tuck()
        case "breakNow":
            app.tuck()
            Breaks.show()
        case "standBy":
            app.tuck()
            StandBy.show()
        case "standByDone": StandBy.end()
        case "breakDone":
            // A soft sound for eyes that are closed.
            if args["finished"] as? Bool ?? false, SelfTest.folder == nil { NSSound(named: "Glass")?.play() }
            Breaks.end(again: (args["again"] as? NSNumber)?.doubleValue)
        case "mac":
            MacSettings.set(args["changes"] as? [String: Any] ?? [:])
            app.refreshMacSoon()
        case "restore":
            Routines.end(quiet: true)
            MacSettings.restore()
            let painted = Store.shared.dict("icons")["painted"] as? [String] ?? []
            _ = Icons.clear(painted)
            if !painted.isEmpty { app.change(["icons": Store.shared.dict("icons").merging(["painted": [String]()]) { $1 }]) }
            _ = Folders.clearAll()
            Store.shared.patch(["beforeMatch": NSNull()])
            try? DockOrder.putBack()
            Backdrop.hand(to: "me")
            app.change(["gadgetsHidden": true])
            app.refreshMacSoon()
        case "apps": return Launcher.apps()
        case "iconApps": return Icons.apps()
        case "iconPicture": return Icons.original(try path(args))
        case "paintIcon": try Icons.paint(try path(args), args["data"] as? String ?? "")
        case "clearIcons": return Icons.clear(args["paths"] as? [String] ?? [])
        case "showIcons": Icons.show()
        case "allowIcons": Icons.allow()
        case "arrangeDock": try DockOrder.set(args["order"] as? [String] ?? [])
        case "dockBack": try DockOrder.putBack()
        case "askUsage": ClaudeUsage.refresh(after: 5)
        case "icon": return Pictures.icon(try path(args))
        case "open":
            guard NSWorkspace.shared.open(URL(fileURLWithPath: try path(args))) else { throw Problem(text: "That could not be opened") }
            app.tuck()
        case "pickFolder": return Launcher.pickFolder()
        case "tile":
            guard Tiler.allowed else { Tiler.askPermission(); throw Problem(text: "Turn on Sill in Accessibility, then try again") }
            app.tuck()
            Tiler.place(args["zone"] as? String ?? "")
        case "focus": Focus.set(args["on"] as? Bool ?? false, minutes: (args["minutes"] as? NSNumber)?.doubleValue ?? 0)
        case "hideOthers":
            app.tuck()
            return Focus.hideOthers()
        case "showAll": Focus.showAll()
        case "running": return Focus.list()
        case "appAct": try Focus.act(args["action"] as? String ?? "", (args["pid"] as? NSNumber)?.intValue ?? -1)
        case "events": return Agenda.read()
        case "askCalendar": Agenda.ask()
        case "applyLook":
            app.tuck()
            Studio.apply(look: args["id"] as? String ?? "")
        case "studio":
            app.tuck()
            Studio.once(args["job"] as? String ?? "")
        case "studioSaid": app.island?.notice(args["glyph"] as? String ?? "looks", String((args["text"] as? String ?? "").prefix(80)))
        case "studioDone": Studio.done()
        case "windows": return try Workspaces.list()
        case "jump":
            app.tuck()
            try Workspaces.jump((args["id"] as? NSNumber)?.intValue ?? -1)
        case "captureWorkspace": return try Workspaces.capture()
        case "restoreWorkspace":
            app.tuck()
            try Workspaces.restore(args["windows"] as? [[String: Any]] ?? [])
        case "clips": return Clipboard.items
        case "clearClips": Clipboard.clear()
        case "copy":
            Clipboard.copy(args["text"] as? String ?? "")
            app.panel?.hide()
        case "find":
            let words = args["words"] as? String ?? ""
            return Later { done in FileSearch.find(words) { done($0) } }
        case "allowFiles":
            // Looking into each folder is what makes macOS ask. Spotlight leaves them out until then.
            for name in ["Desktop", "Documents", "Downloads"] {
                _ = try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/" + name)
            }
        case "tidyPlan": return try Tidy.plan(Tidy.Way(args))
        case "tidy": return try Tidy.run(Set(args["kinds"] as? [String] ?? []), Tidy.Way(args))
        case "untidy": return Tidy.undo()
        case "clean":
            app.tuck()
            CleanDesktop.toggle()
        case "recording": Hotkeys.paused = args["on"] as? Bool ?? false
        case "pickShots":
            guard let folder = Launcher.pickFolder(), let path = folder["path"] else { return nil }
            MacSettings.set(["shotFolder": path])
            app.refreshMacSoon()
        case "askWindows": Tiler.askPermission()
        case "awake": app.setAwake(args["on"] as? Bool ?? false)
        case "timer": app.setTimer(minutes: (args["minutes"] as? NSNumber)?.doubleValue)
        case "loginItem":
            do {
                if args["on"] as? Bool ?? false { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { throw Problem(text: "macOS refused that: \(error.localizedDescription)") }
            app.refreshMacSoon()
        case "track": return NowPlaying.read()
        case "music": NowPlaying.press(args["action"] as? String ?? "")
        case "pickFrame": return Wallpaper.pickFrame()
        case "framePhoto": return Wallpaper.frameData()
        case "folderIcon": return Folders.original()
        case "setFolderIcons": return try Folders.paint(args["data"] as? String ?? "")
        case "countFolders": return try Folders.count(args["places"] as? [String] ?? [])
        case "matchFolders": return try Folders.match(args["data"] as? String ?? "", places: args["places"] as? [String] ?? [], last: args["last"] as? String ?? "")
        case "clearFolders": return Folders.clearAll()
        case "remember":
            Matching.remember()
            app.refreshMacSoon()
        case "unmatch": return Matching.undo()
        case "tidyWeekly": Tidy.weeklyNow()
        case "resetFolderIcons": return try Folders.reset()
        case "saveLook": try LookFiles.save(args["name"] as? String ?? "", args["text"] as? String ?? "")
        case "openLook": return try LookFiles.open()
        case "dayNight": if args["on"] as? Bool ?? false { try DayNight.turnOn(args) } else { DayNight.turnOff() }
        case "stats": return Stats.read()
        case "drag": app.desk?.drag(host, phase: args["phase"] as? String ?? "")
        case "size":
            app.desk?.resize(host, width: (args["width"] as? NSNumber)?.doubleValue ?? 0, height: (args["height"] as? NSNumber)?.doubleValue ?? 0)
            host.setGlass(args["glass"] as? Bool ?? false, dark: args["dark"] as? Bool ?? true, radius: CGFloat((args["radius"] as? NSNumber)?.doubleValue ?? 24))
        case "panelTone": app.panel?.setTone(dark: args["dark"] as? Bool ?? true)
        case "hidePanel": app.panel?.hide()
        case "island": app.island?.show(byKey: args["focus"] as? Bool ?? false)
        case "shortcuts": return Shortcuts.list()
        case "runShortcut":
            app.tuck()
            Shortcuts.run(args["name"] as? String ?? "")
        case "mirror":
            app.tuck()
            Mirror.toggle()
        case "playSound": if let sound = args["name"] as? String, Claude.sounds.contains(sound) { NSSound(named: sound)?.play() }
        case "islandReady": app.island?.ready()
        case "hideIsland": app.island?.hide()
        case "islandSize": app.island?.resize((args["height"] as? NSNumber)?.doubleValue ?? 0, width: (args["width"] as? NSNumber)?.doubleValue ?? 740)
        case "islandHold": app.island?.hold("typing", args["on"] as? Bool ?? false)
        case "menus": return try Menus.list(try path(args))
        case "pressMenu": try Menus.press(try path(args), args["steps"] as? [String] ?? [])
        case "claude": return Claude.snapshot()
        case "claudeConnect": try Claude.connect(args["on"] as? Bool ?? false)
        case "claudeLine": try Claude.line(args["on"] as? Bool ?? false)
        case "claudeAnswer": try Claude.answer(args["id"] as? String ?? "", args["allow"] as? Bool ?? false)
        case "claudeOpen":
            app.tuck()
            try Claude.open()
        case "tryGlow":
            app.island?.glow("try", args["color"] as? String, rank: 3)
            if let state = args["state"] as? String { app.island?.live("try", state) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { app.island?.glow("try", nil); app.island?.live("try", nil) }
        case "sidePanel":
            app.island?.hide()
            app.panel?.toggle()
        case "dragFile": app.island?.point(at: args["path"] as? String)
        case "reveal":
            let path = try path(args)
            app.tuck()
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        case "airDrop":
            let files = (args["paths"] as? [String] ?? []).filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
            guard !files.isEmpty else { throw Problem(text: "Those files are no longer there") }
            app.tuck()
            NSApp.activate(ignoringOtherApps: true)
            NSSharingService(named: .sendViaAirDrop)?.perform(withItems: files)
        case "volume": return Volume.read()
        case "setVolume": Volume.set((args["level"] as? NSNumber)?.doubleValue ?? 0)
        case "lyricBar":
            guard LyricBar.place != nil, let link = LyricBar.link(args["action"] as? String ?? "") else { throw Problem(text: "LyricBar is not on this Mac") }
            let how = NSWorkspace.OpenConfiguration()
            how.activates = false
            NSWorkspace.shared.open(link, configuration: how, completionHandler: nil)
        case "settings":
            app.tuck()
            app.openSettings()
        default: throw Problem(text: "Unknown request: \(command)")
        }
        return nil
    }

    /// Only ordinary web addresses. Anything else, such as a file or another app's link, is refused.
    static func web(_ text: String) -> URL? {
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host?.isEmpty == false else { return nil }
        return url
    }

    private static func path(_ args: [String: Any]) throws -> String {
        guard let path = args["path"] as? String, path.hasPrefix("/"), FileManager.default.fileExists(atPath: path) else {
            throw Problem(text: "It is no longer there")
        }
        return path
    }
}

@MainActor
enum Launcher {
    static func apps() -> [[String: String]] {
        let home = NSHomeDirectory()
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", home + "/Applications"]
        var seen: Set<String> = []
        var out: [[String: String]] = []
        func add(_ path: String) {
            var name = FileManager.default.displayName(atPath: path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
            if seen.insert(name).inserted { out.append(["name": name, "path": path]) }
        }
        add("/System/Library/CoreServices/Finder.app")
        for folder in folders {
            for item in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
                let path = folder + "/" + item
                if item.hasSuffix(".app") { add(path); continue }
                // Some makers put their apps one folder down.
                guard folder == "/Applications", !item.hasPrefix("."), item != "Utilities" else { continue }
                for inner in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] where inner.hasSuffix(".app") { add(path + "/" + inner) }
            }
        }
        return out.sorted { ($0["name"] ?? "").localizedCaseInsensitiveCompare($1["name"] ?? "") == .orderedAscending }
    }

    /// The apps kept in the Dock, in order.
    static func dock() -> [[String: String]] {
        let value = CFPreferencesCopyValue("persistent-apps" as CFString, "com.apple.dock" as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard let tiles = value as? [[String: Any]] else { return [] }
        var out = [["name": "Finder", "path": "/System/Library/CoreServices/Finder.app"]]
        for tile in tiles {
            guard let data = tile["tile-data"] as? [String: Any], let file = data["file-data"] as? [String: Any],
                  let text = file["_CFURLString"] as? String else { continue }
            let path = text.hasPrefix("file:") ? (URL(string: text)?.path ?? "") : text
            guard FileManager.default.fileExists(atPath: path) else { continue }
            out.append(["name": data["file-label"] as? String ?? "App", "path": path])
        }
        return out
    }

    static func pickFolder() -> [String: String]? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.message = "Choose a folder for the side panel"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return ["name": FileManager.default.displayName(atPath: url.path), "path": url.path]
    }
}
