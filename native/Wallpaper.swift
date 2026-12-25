// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import UniformTypeIdentifiers

@MainActor
enum Wallpaper {
    private static var folder: URL { Store.shared.folder.appendingPathComponent("Backgrounds", isDirectory: true) }

    /// Images arrive already drawn at each display's pixel size.
    static func set(_ images: [[String: Any]]) throws {
        use(try store(images, prefix: "background"))
    }

    static func store(_ images: [[String: Any]], prefix: String) throws -> [String: String] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var files: [String: String] = [:]
        // macOS ignores a changed picture under an old name, so each one gets a new name.
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        for image in images {
            guard let screen = image["screen"] as? String, !screen.isEmpty, screen.allSatisfy({ $0.isNumber }),
                  let text = image["data"] as? String, let data = Data(base64Encoded: text) else { continue }
            let url = folder.appendingPathComponent("\(prefix)-\(screen)-\(stamp).jpg")
            try data.write(to: url)
            files[screen] = url.path
        }
        return files
    }

    static func use(_ files: [String: String]) {
        MacSettings.rememberOriginals()
        let old = Store.shared.dict("backgroundFiles")
        Store.shared.patch(["backgroundFiles": files])
        fade(to: files)
        // Other Spaces may still show the old picture until visited, so it is kept one round longer.
        clear(prefix: "background-", keeping: Set(files.values).union(old.values.compactMap { $0 as? String }))
    }

    static func clear(prefix: String, keeping keep: Set<String>) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let path = folder.appendingPathComponent(name).path
            if name.hasPrefix(prefix), !keep.contains(path) { try? FileManager.default.removeItem(atPath: path) }
        }
    }

    private static var covers: [NSWindow] = []

    /// macOS swaps backgrounds abruptly. A cover above the old picture and under the icons fades the new one in first.
    private static func fade(to files: [String: String]) {
        for screen in NSScreen.screens {
            guard let path = files[screen.idString], let image = NSImage(contentsOf: URL(fileURLWithPath: path)) else { continue }
            let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            window.ignoresMouseEvents = true
            window.hasShadow = false
            let picture = NSImageView(frame: NSRect(origin: .zero, size: screen.frame.size))
            picture.imageScaling = .scaleAxesIndependently
            picture.image = image
            window.contentView = picture
            window.alphaValue = 0
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            covers.append(window)
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.8
                window.animator().alphaValue = 1
            }, completionHandler: nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { apply() }
        let finished = covers
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            finished.forEach { $0.orderOut(nil) }
            covers.removeAll { window in finished.contains { $0 === window } }
        }
    }

    /// macOS sets a picture for the current Space only. This runs again when the Space changes.
    static func apply() {
        let files = Store.shared.dict("backgroundFiles")
        for screen in NSScreen.screens {
            guard let path = files[screen.idString] as? String, FileManager.default.fileExists(atPath: path) else { continue }
            let url = URL(fileURLWithPath: path)
            if NSWorkspace.shared.desktopImageURL(for: screen) == url { continue }
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
    }

    static func spaceChanged() {
        if Store.shared.state["everySpace"] as? Bool ?? true { apply() }
    }

    static func restore(_ pictures: [String: String]) {
        Store.shared.patch(["backgroundFiles": NSNull()])
        for screen in NSScreen.screens {
            guard let path = pictures[screen.idString], FileManager.default.fileExists(atPath: path) else { continue }
            try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: path), for: screen, options: [:])
        }
    }

    // MARK: Your own picture

    private static var photo: URL { Store.shared.folder.appendingPathComponent("photo.jpg") }

    static func pickPhoto() -> Bool { pick("Choose a picture for your background", to: photo, largest: 5120) }

    /// The picture in the Photo gadget.
    private static var frame: URL { Store.shared.folder.appendingPathComponent("frame.jpg") }
    static func pickFrame() -> Bool { pick("Choose a picture for the Photo gadget", to: frame, largest: 1200) }
    static func frameData() -> String? { read(frame) }

    /// A small copy of a picture, only to read its colors. Nothing is saved.
    static func pickForColors() -> String? {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("sill-colors.jpg")
        defer { try? FileManager.default.removeItem(at: place) }
        return pick("Choose a picture to take colors from", to: place, largest: 400) ? read(place) : nil
    }

    private static func pick(_ message: String, to place: URL, largest: CGFloat) -> Bool {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = message
        guard panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) else { return false }
        var width = 0, height = 0
        for rep in image.representations { width = max(width, rep.pixelsWide); height = max(height, rep.pixelsHigh) }
        guard width > 0, height > 0 else { return false }
        let scale = min(1, largest / CGFloat(max(width, height)))
        guard let data = Pictures.encode(image, width: Int(CGFloat(width) * scale), height: Int(CGFloat(height) * scale), type: .jpeg)
        else { return false }
        return (try? data.write(to: place)) != nil
    }

    /// The picture on the main display now, small enough for a preview.
    static func current() -> String? {
        guard let screen = NSScreen.screens.first, let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return nil }
        let height = Int(1800 * image.size.height / image.size.width)
        guard let data = Pictures.encode(image, width: 1800, height: height, type: .jpeg) else { return nil }
        return "data:image/jpeg;base64," + data.base64EncodedString()
    }

    static func photoData() -> String? { read(photo) }

    private static func read(_ file: URL) -> String? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return "data:image/jpeg;base64," + data.base64EncodedString()
    }
}

@MainActor
enum Pictures {
    static func encode(_ image: NSImage, width: Int, height: Int, type: NSBitmapImageRep.FileType) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: type, properties: type == .jpeg ? [.compressionFactor: 0.92] : [:])
    }

    static func icon(_ path: String) -> String? {
        let image = NSWorkspace.shared.icon(forFile: path)
        guard let data = encode(image, width: 96, height: 96, type: .png) else { return nil }
        return "data:image/png;base64," + data.base64EncodedString()
    }
}
