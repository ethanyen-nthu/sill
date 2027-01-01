// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import UniformTypeIdentifiers

/// Recolors folders you choose. The icon is stored with the folder by macOS and nothing inside it is touched.
@MainActor
enum Folders {
    static func original() -> String? {
        guard let data = Pictures.encode(NSWorkspace.shared.icon(for: .folder), width: 512, height: 512, type: .png) else { return nil }
        return "data:image/png;base64," + data.base64EncodedString()
    }

    /// The self-test works on a folder of its own.
    static var home = FileManager.default.homeDirectoryForCurrentUser
    static let places = ["desktop": "Desktop", "documents": "Documents", "downloads": "Downloads"]

    /// The folders right inside one of those places. Code projects are left out, because an icon is a small file that would show up as a change
    /// there, and so are folders that already have an icon someone else gave them.
    static func inside(_ place: String, painted: Set<String>) throws -> [String] {
        guard let name = places[place] else { return [] }
        let folder = home.appendingPathComponent(name, isDirectory: true), keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isVolumeKey, .isWritableKey]
        guard let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
            throw Problem(text: "macOS did not let Sill see \(name). Allow it under Files & Folders in Privacy & Security.")
        }
        return all.filter { url in
            guard let facts = try? url.resourceValues(forKeys: Set(keys)), facts.isDirectory == true, facts.isPackage != true, facts.isSymbolicLink != true, facts.isVolume != true, facts.isWritable != false else { return false }
            if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) { return false }
            return painted.contains(url.path) || !Icons.hasOwn(url.path)
        }.map { $0.path }.sorted()
    }

    /// An icon is a file inside the folder, so macOS would call the folder changed today. It keeps its date, and lists sorted by date stay as they are.
    private static func put(_ image: NSImage?, on path: String) -> Bool {
        let date = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate]
        guard NSWorkspace.shared.setIcon(image, forFile: path, options: []) else { return false }
        if let date { try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path) }
        return true
    }

    static func count(_ wanted: [String]) throws -> Int { try list(wanted).count }
    private static func list(_ wanted: [String]) throws -> [String] {
        let tint = Store.shared.dict("tint"), painted = Set(tint["painted"] as? [String] ?? [])
        return try wanted.flatMap { try inside($0, painted: painted) }
    }

    private static func picture(_ base64: String) throws -> NSImage {
        guard let data = Data(base64Encoded: base64), let image = NSImage(data: data) else { throw Problem(text: "No icon was made") }
        return image
    }

    /// Colors every folder in the chosen places, and the ones picked by hand. Folders no longer among them get their own icon back.
    static func match(_ base64: String, places wanted: [String], last: String = "") throws -> [String: Any] {
        let image = try picture(base64), tint = Store.shared.dict("tint"), before = tint["painted"] as? [String] ?? [], own = (tint["own"] as? [String] ?? []).filter { FileManager.default.fileExists(atPath: $0) }
        // A place macOS keeps closed must not stop the others. What is colored there stays as it is.
        var found: [String] = [], closed: [String] = [], problem = ""
        for place in wanted {
            do { found += try inside(place, painted: Set(before)) } catch { problem = error.localizedDescription; closed.append(home.appendingPathComponent(places[place] ?? "", isDirectory: true).path + "/") }
        }
        let now = Set(found + own)
        let done = now.filter { put(image, on: $0) }
        let left = before.filter { path in closed.contains { path.hasPrefix($0) } }, gone = before.filter { !now.contains($0) && !left.contains($0) }
        _ = clear(gone)
        // One that could not be given back is remembered, so it can still be undone later.
        remember(painted: Array(done) + left + gone.filter(Icons.hasOwn), own: own, last: last)
        if done.isEmpty, !now.isEmpty { throw Problem(text: "macOS did not allow changing those folders") }
        return ["count": done.count, "problem": problem]
    }

    private static func remember(painted: [String], own: [String], last: String = "") {
        App.shared.change(["tint": Store.shared.dict("tint").merging(["painted": painted.sorted(), "own": own, "last": last]) { $1 }])
    }

    static func clear(_ paths: [String]) -> Int {
        paths.filter { FileManager.default.fileExists(atPath: $0) && Icons.hasOwn($0) && put(nil, on: $0) }.count
    }

    /// Every folder Sill has colored.
    static func clearAll() -> Int {
        let painted = Store.shared.dict("tint")["painted"] as? [String] ?? [], done = clear(painted)
        if !painted.isEmpty { remember(painted: painted.filter { Icons.hasOwn($0) }, own: []) }
        return done
    }

    /// Folders someone picks by hand keep their color until it is taken off.
    static func paint(_ base64: String) throws -> Int {
        let image = try picture(base64), done = try apply(image, message: "Choose the folders to recolor"), tint = Store.shared.dict("tint")
        guard !done.isEmpty else { return 0 }
        remember(painted: Array(Set(tint["painted"] as? [String] ?? []).union(done)), own: Array(Set(tint["own"] as? [String] ?? []).union(done)))
        return done.count
    }

    static func reset() throws -> Int {
        let done = Set(try apply(nil, message: "Choose folders to give back their original icon")), tint = Store.shared.dict("tint")
        if !done.isEmpty { remember(painted: (tint["painted"] as? [String] ?? []).filter { !done.contains($0) }, own: (tint["own"] as? [String] ?? []).filter { !done.contains($0) }) }
        return done.count
    }

    private static func apply(_ image: NSImage?, message: String) throws -> [String] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = message
        guard panel.runModal() == .OK else { return [] }
        let done = panel.urls.map { $0.path }.filter { put(image, on: $0) }
        if done.isEmpty, !panel.urls.isEmpty { throw Problem(text: "macOS did not allow changing those folders") }
        return done
    }
}

/// Look files, for sharing.
@MainActor
enum LookFiles {
    /// Looks that ship inside the app, as text. The page checks them like any other shared look.
    static func included() -> [String] {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("looks", isDirectory: true) else { return [] }
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
        return names.compactMap { try? String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8) }
    }

    static func save(_ name: String, _ text: String) throws {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let safe = name.components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_")).inverted).joined()
        panel.nameFieldStringValue = (safe.isEmpty ? "Look" : safe) + ".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { throw Problem(text: "The look could not be saved there") }
    }

    static func open() throws -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a look to add"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size < 100_000, let text = try? String(contentsOf: url, encoding: .utf8) else { throw Problem(text: "That file is not a look") }
        return text
    }
}
