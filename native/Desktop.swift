// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Sorts loose files on the desktop or in Downloads into folders, and can put every one of them back.
@MainActor
enum Tidy {
    /// Changed only by the self-test, which works on a folder of its own.
    static var desktop = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)

    private static let kinds: [(String, Set<String>)] = [
        ("Images", ["png", "jpg", "jpeg", "heic", "gif", "webp", "tiff", "tif", "bmp", "svg", "raw", "dng", "psd"]),
        ("Videos", ["mov", "mp4", "m4v", "avi", "mkv", "webm"]),
        ("Audio", ["mp3", "m4a", "wav", "aiff", "aif", "flac", "aac"]),
        ("Documents", ["pdf", "doc", "docx", "pages", "txt", "rtf", "md", "xls", "xlsx", "numbers", "csv", "ppt", "pptx", "key", "epub"]),
        ("Archives", ["zip", "dmg", "pkg", "tar", "gz", "7z", "rar", "iso"]),
        ("Code", ["py", "js", "ts", "html", "css", "c", "cpp", "h", "hpp", "swift", "java", "json", "ipynb", "sh", "sql", "xml", "yml", "yaml"]),
    ]

    static var downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)

    /// Where, by what, and only files left alone for this many days.
    struct Way: Equatable {
        var place = "desktop", by = "kind", days = 0.0
        @MainActor var folder: URL { place == "downloads" ? Tidy.downloads : Tidy.desktop }
        init(_ args: [String: Any] = [:]) {
            if args["place"] as? String == "downloads" { place = "downloads" }
            if args["by"] as? String == "month" { by = "month" }
            days = min(max((args["days"] as? NSNumber)?.doubleValue ?? 0, 0), 3650)
        }
    }

    private static let months: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM MMMM"
        return format
    }()

    private static func date(of url: URL) -> Date {
        let facts = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey])
        return facts?.addedToDirectoryDate ?? facts?.contentModificationDate ?? Date()
    }
    private static func group(of url: URL, _ way: Way) -> String { way.by == "month" ? months.string(from: date(of: url)) : kind(of: url) }

    private static func kind(of url: URL) -> String {
        let name = url.lastPathComponent
        for start in ["Screenshot", "Screen Shot", "Screen Recording", "CleanShot", "截圖", "截屏", "螢幕截圖", "螢幕錄影"] where name.hasPrefix(start) { return "Screenshots" }
        let ending = url.pathExtension.lowercased()
        return kinds.first { $0.1.contains(ending) }?.0 ?? "Other"
    }

    /// Loose files only. Folders, apps, aliases and hidden files stay where they are.
    private static func loose(_ way: Way) throws -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isAliasFileKey, .isPackageKey]
        guard let all = try? FileManager.default.contentsOfDirectory(at: way.folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
            throw Problem(text: "macOS did not let Sill see \(way.place == "downloads" ? "Downloads" : "your desktop"). Allow it under Files & Folders in Privacy & Security.")
        }
        return all.filter { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return false }
            guard values.isRegularFile == true, values.isAliasFile != true, values.isPackage != true else { return false }
            // Still arriving.
            if ["crdownload", "download", "part", "partial", "opdownload"].contains(url.pathExtension.lowercased()) { return false }
            return way.days == 0 || Date().timeIntervalSince(date(of: url)) > way.days * 86400
        }
    }

    static func plan(_ way: Way = Way()) throws -> [String: Any] {
        var counts: [String: Int] = [:]
        for url in try loose(way) { counts[group(of: url, way), default: 0] += 1 }
        return ["counts": counts, "undo": (Store.shared.state["tidied"] as? [[String]])?.count ?? 0]
    }

    static func run(_ chosen: Set<String>, _ way: Way = Way()) throws -> Int {
        var moved: [[String]] = []
        var made: [String] = []
        // Saved even if a file refuses to move, so whatever did move can go back.
        defer { if !moved.isEmpty { Store.shared.patch(["tidied": moved, "tidiedFolders": made]) } }
        for url in try loose(way) {
            let name = group(of: url, way)
            guard chosen.contains(name) else { continue }
            let folder = way.folder.appendingPathComponent(name, isDirectory: true)
            if !FileManager.default.fileExists(atPath: folder.path) {
                do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false) }
                catch { throw Problem(text: "The folder \(name) could not be made there") }
                made.append(folder.path)
            }
            let place = free(folder.appendingPathComponent(url.lastPathComponent))
            if (try? FileManager.default.moveItem(at: url, to: place)) != nil { moved.append([url.path, place.path]) }
        }
        return moved.count
    }

    static func undo() -> Int {
        let store = Store.shared
        var back = 0
        for pair in store.state["tidied"] as? [[String]] ?? [] where pair.count == 2 && FileManager.default.fileExists(atPath: pair[1]) {
            if (try? FileManager.default.moveItem(at: URL(fileURLWithPath: pair[1]), to: free(URL(fileURLWithPath: pair[0])))) != nil { back += 1 }
        }
        // Folders made by the last tidy go too, but only when nothing is left in them.
        for path in store.state["tidiedFolders"] as? [String] ?? [] {
            let left = ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? ["?"]).filter { $0 != ".DS_Store" }
            if left.isEmpty { try? FileManager.default.removeItem(atPath: path) }
        }
        store.patch(["tidied": NSNull(), "tidiedFolders": NSNull()])
        return back
    }

    // MARK: Every week, by itself

    private static var timer: Timer?

    static func start() {
        let timer = Timer(timeInterval: 300, repeats: true) { _ in MainActor.assumeIsolated { weekly() } }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 40) { weekly() }
    }

    /// The last time the chosen day and hour came by. A Mac that was asleep then catches up when it wakes.
    static func isDue(day: Int, hour: Int, last: Date, now: Date) -> Bool {
        var wanted = DateComponents()
        wanted.weekday = day + 1
        wanted.hour = hour
        wanted.minute = 0
        guard let latest = Calendar.current.nextDate(after: now, matching: wanted, matchingPolicy: .nextTime, direction: .backward) else { return false }
        return last < latest
    }

    private static func weekly() {
        let plan = Store.shared.dict("weekly")
        guard plan["on"] as? Bool ?? false, SelfTest.folder == nil else { return }
        guard let last = (Store.shared.state["tidiedAt"] as? NSNumber)?.doubleValue else { Store.shared.patch(["tidiedAt": Date().timeIntervalSince1970]); return }
        guard isDue(day: (plan["day"] as? NSNumber)?.intValue ?? 0, hour: (plan["hour"] as? NSNumber)?.intValue ?? 18, last: Date(timeIntervalSince1970: last), now: Date()) else { return }
        Store.shared.patch(["tidiedAt": Date().timeIntervalSince1970])
        Places.ask(Places.needed("tidyWeekly", [:])) { weeklyNow() }
    }

    /// Files whose kind is not known stay, and so does everything newer than the chosen age.
    static func weeklyNow() {
        let plan = Store.shared.dict("weekly"), way = Way(plan.merging(["days": plan["days"] ?? 7]) { $1 })
        var text = ""
        do {
            let counts = try Tidy.plan(way)["counts"] as? [String: Int] ?? [:], kinds = Set(counts.keys).subtracting(["Other"])
            let moved = try run(kinds, way), where_ = way.place == "downloads" ? "Downloads" : "Your desktop"
            text = moved == 0 ? "" : "\(where_) is tidy, \(moved) \(moved == 1 ? "file" : "files") sorted"
            App.shared.change(["tidyNews": ["at": Date().timeIntervalSince1970 * 1000, "count": moved, "place": way.place] as [String: Any]])
        } catch { text = "Sill may not open that folder. See Organize" }
        if !text.isEmpty { App.shared.island?.notice("files", text) }
    }

    /// Never replaces a file: a taken name gets a number.
    private static func free(_ url: URL) -> URL {
        var place = url
        var number = 2
        while FileManager.default.fileExists(atPath: place.path) {
            let base = url.deletingPathExtension().lastPathComponent, ending = url.pathExtension
            place = url.deletingLastPathComponent().appendingPathComponent("\(base) \(number)" + (ending.isEmpty ? "" : ".\(ending)"))
            number += 1
        }
        return place
    }
}

/// Hides desktop files and gadgets at once, for a screenshot, a call or some quiet.
@MainActor
enum CleanDesktop {
    private static var covers: [NSWindow] = []
    static var on: Bool { !covers.isEmpty }

    static func toggle() {
        if on {
            covers.forEach { $0.orderOut(nil) }
            covers = []
        } else {
            // The same picture above the icons hides them at once, without restarting the Finder.
            for screen in NSScreen.screens {
                let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
                window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
                window.hasShadow = false
                window.canHide = false
                window.backgroundColor = .black
                if let url = NSWorkspace.shared.desktopImageURL(for: screen), let image = NSImage(contentsOf: url) {
                    let layer = CALayer()
                    layer.contents = image
                    layer.contentsGravity = .resizeAspectFill
                    let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
                    view.layer = layer
                    view.wantsLayer = true
                    window.contentView = view
                }
                window.setFrame(screen.frame, display: true)
                window.orderFrontRegardless()
                covers.append(window)
            }
        }
        App.shared.refreshMacSoon()
    }
}

enum FileSearch {
    /// Spotlight answers in no useful order and includes the insides of programming tools. Your own files come first:
    /// names that start with the words, in the usual folders, not buried deep.
    static func best(_ paths: [String], for words: String, home: String, count: Int) -> [String] {
        let inside = ["/Library/", "/node_modules/", "/site-packages/", "/__pycache__/", "/lib/python", "/.", ".app/", "/DerivedData/", "/venv/", "/miniconda", "/anaconda", "/miniforge"]
        let usual = ["/Desktop/", "/Documents/", "/Downloads/"].map { home + $0 }
        let query = words.lowercased()
        let scored = paths.compactMap { path -> (Int, String)? in
            guard path.hasPrefix(home + "/"), !path.hasSuffix(".app") else { return nil }
            let rest = String(path.dropFirst(home.count))
            guard !inside.contains(where: { rest.contains($0) }) else { return nil }
            let name = (path as NSString).lastPathComponent.lowercased()
            let match = name.hasPrefix(query) ? 0 : name.split(whereSeparator: { " -_.()".contains($0) }).contains { $0.hasPrefix(query) } ? 10 : 25
            return (match + (usual.contains { path.hasPrefix($0) } ? 0 : 6) + rest.filter { $0 == "/" }.count, path)
        }
        return scored.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }.prefix(count).map { $0.1 }
    }

    /// Asks Spotlight for files by name in your home folder.
    @MainActor static func find(_ words: String, then done: @escaping @MainActor ([[String: String]]) -> Void) {
        let home = NSHomeDirectory()
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
            process.arguments = ["-onlyin", home, "-name", words]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            var text = ""
            if (try? process.run()) != nil { text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "" }
            let paths = text.split(separator: "\n").prefix(4000).map(String.init)
            let out = best(paths, for: words, home: home, count: 6).map { path -> [String: String] in
                let folder = (path as NSString).deletingLastPathComponent
                return ["path": path, "name": (path as NSString).lastPathComponent, "folder": folder == home ? "Home" : (folder as NSString).lastPathComponent]
            }
            let found = out
            DispatchQueue.main.async { done(found) }
        }
    }
}
