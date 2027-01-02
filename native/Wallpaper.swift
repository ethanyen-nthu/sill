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
        settled = false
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

    /// The picture each Space was given since Sill started.
    private static var given: [UInt64: String] = [:]

    /// What to do on the Space in front. A picture set while an app is in full screen never reaches the desktop, but macOS then calls it
    /// the desktop's picture all the same, so what macOS says is only believed once Sill has set it here itself.
    enum Step { case wait, leave, set, renew }
    static func step(desktop: Bool, reported: Bool, given: Bool) -> Step { !desktop ? .wait : !reported ? .set : given ? .leave : .renew }

    /// macOS sets a picture for the current Space only. This runs again when the Space changes.
    static func apply() {
        var files = Store.shared.dict("backgroundFiles")
        let front = Above.front, own = front?.id ?? 0, key = files.values.compactMap { $0 as? String }.sorted().joined(separator: "|")
        var renewed = false
        defer { if renewed { Store.shared.patch(["backgroundFiles": files]) } }
        for screen in NSScreen.screens {
            guard let path = files[screen.idString] as? String, FileManager.default.fileExists(atPath: path) else { continue }
            var url = URL(fileURLWithPath: path)
            let same = NSWorkspace.shared.desktopImageURL(for: screen)?.path == path
            switch step(desktop: front?.desktop ?? true, reported: same, given: front == nil || given[own] == key) {
            case .wait: return
            case .leave: continue
            case .set: break
            case .renew:
                // macOS ignores a picture it thinks is there already, so it gets the same one under another name.
                let copy = folder.appendingPathComponent("background-\(screen.idString)-\(Int(Date().timeIntervalSince1970 * 1000)).jpg")
                guard (try? FileManager.default.copyItem(at: url, to: copy)) != nil else { continue }
                url = copy
                files[screen.idString] = copy.path
                renewed = true
            }
            try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
        }
        given[own] = files.values.compactMap { $0 as? String }.sorted().joined(separator: "|")
    }

    // MARK: A picture chosen in System Settings

    private static var settled = false
    private static var strange = 0
    private static var timer: Timer?

    static func start() {
        let timer = Timer(timeInterval: 10, repeats: true) { _ in MainActor.assumeIsolated { look() } }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // A desktop that got the wrong picture before is put right.
        if SelfTest.folder == nil { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if covers.isEmpty { spaceChanged() } } }
    }

    /// Someone who sets another picture in System Settings means it, so Sill lets go of the background instead of putting its own back.
    /// That is certain only when Sill's picture was seen here first and nobody has gone to another Space since.
    private static func look() {
        guard !Rest.on else { return }
        let files = Store.shared.dict("backgroundFiles")
        guard covers.isEmpty, Above.front?.desktop ?? true, let screen = NSScreen.screens.first, let path = files[screen.idString] as? String,
              let now = NSWorkspace.shared.desktopImageURL(for: screen)?.path else { strange = 0; return }
        switch theirs(now: now, mine: path, settled: settled, strange: strange) {
        case .mine: settled = true; strange = 0
        case .wait: strange += 1
        case .unsure: strange = 0
        case .theirs:
            settled = false
            strange = 0
            Store.shared.patch(["backgroundFiles": NSNull()])
            Backdrop.hand(to: "me")
            App.shared.change(["background": NSNull()])
            App.shared.broadcast("letgo", [:] as [String: Any])
        }
    }
    enum Whose { case mine, wait, unsure, theirs }
    static func theirs(now: String, mine: String, settled: Bool, strange: Int) -> Whose {
        if now == mine { return .mine }
        guard settled, !now.contains("/Sill/Backgrounds/") else { return .unsure }
        return strange >= 1 ? .theirs : .wait
    }

    /// A display that was just connected has no picture of its size yet.
    static func screensChanged() {
        spaceChanged()
        let files = Store.shared.dict("backgroundFiles")
        if !files.isEmpty, NSScreen.screens.contains(where: { files[$0.idString] == nil }) { Studio.again() }
    }

    static func spaceChanged() {
        settled = false
        strange = 0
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

    private static var photos: URL { Store.shared.folder.appendingPathComponent("photos", isDirectory: true) }

    /// Every picture keeps a file of its own, so a saved look never loses the one it was made with.
    private static func file(_ id: String?) -> URL {
        guard let id, !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return photo }
        return photos.appendingPathComponent(id + ".jpg")
    }

    static func pickPhoto() -> [String: Any]? {
        try? FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        let id = "p" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36), place = file(id)
        guard pick("Choose a picture for your background", to: place, largest: 5120), let data = read(place) else { return nil }
        return ["id": id, "data": data]
    }

    /// Pictures that nothing uses any more. Only when Sill starts, so one that was just chosen is safe.
    static func tidyPhotos() {
        let used = jsonString(Store.shared.state)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: photos.path)) ?? [] where name.hasSuffix(".jpg") && !used.contains("\"" + name.dropLast(4) + "\"") {
            try? FileManager.default.removeItem(at: photos.appendingPathComponent(name))
        }
    }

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

    static func photoData(_ id: String? = nil) -> String? { read(file(id)) }

    /// A small copy for a list.
    static func photoThumb(_ id: String?) -> String? {
        guard let image = NSImage(contentsOf: file(id)), image.size.width > 0, image.size.height > 0 else { return nil }
        guard let data = Pictures.encode(image, width: 480, height: Int(480 * image.size.height / image.size.width), type: .jpeg) else { return nil }
        return "data:image/jpeg;base64," + data.base64EncodedString()
    }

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
