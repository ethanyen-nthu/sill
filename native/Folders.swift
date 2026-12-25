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

    static func paint(_ base64: String) throws -> Int {
        guard let data = Data(base64Encoded: base64), let image = NSImage(data: data) else { throw Problem(text: "No icon was made") }
        return try apply(image, message: "Choose the folders to recolor")
    }

    static func reset() throws -> Int { try apply(nil, message: "Choose folders to give back their original icon") }

    private static func apply(_ image: NSImage?, message: String) throws -> Int {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = message
        guard panel.runModal() == .OK else { return 0 }
        let done = panel.urls.filter { NSWorkspace.shared.setIcon(image, forFile: $0.path, options: []) }.count
        if done == 0, !panel.urls.isEmpty { throw Problem(text: "macOS did not allow changing those folders") }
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
