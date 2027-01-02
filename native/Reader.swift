// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Vision

/// Mark an area of the screen and its text is copied, also from pictures, videos and slides. A QR code gives its address.
/// Everything happens on this Mac, and the picture is deleted straight away.
@MainActor
enum Reader {
    private static var busy = false

    static func start() {
        guard !busy else { return }
        // Without this, macOS only hands over the desktop picture.
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            App.shared.island?.notice("copytext", "Allow Sill under Screen Recording, then try again")
            return
        }
        busy = true
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sill-\(UUID().uuidString).png")
        DispatchQueue.global(qos: .userInitiated).async {
            let job = Process()
            job.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            job.arguments = ["-i", "-x", file.path]
            if (try? job.run()) != nil { job.waitUntilExit() }
            let image = NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            try? FileManager.default.removeItem(at: file)
            let text = image.map(read)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(text) } }
        }
    }

    private static func done(_ text: String?) {
        busy = false
        // Nothing was marked.
        guard let text else { return }
        guard !text.isEmpty else { App.shared.island?.notice("copytext", "There is no text there"); return }
        Clipboard.copy(text)
        App.shared.island?.notice("copytext", "Copied: " + String(text.replacingOccurrences(of: "\n", with: " ").prefix(60)))
    }

    nonisolated static func read(_ image: CGImage) -> String {
        let words = VNRecognizeTextRequest(), codes = VNDetectBarcodesRequest()
        words.recognitionLevel = .accurate
        words.usesLanguageCorrection = true
        // Chinese first also reads English. The other way around it does not.
        let known = (try? words.supportedRecognitionLanguages()) ?? [], mine = Locale.preferredLanguages.compactMap { one in known.first { one.hasPrefix($0) || $0.hasPrefix(String(one.prefix(2))) } }
        words.recognitionLanguages = mine.filter { $0.hasPrefix("zh") } + mine.filter { !$0.hasPrefix("zh") } + ["en-US"]
        words.automaticallyDetectsLanguage = true
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([words, codes])
        let lines = (words.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.isEmpty ? (codes.results ?? []).compactMap { $0.payloadStringValue }.joined(separator: "\n") : lines.joined(separator: "\n")
    }
}

/// The files that came last to Downloads and the desktop.
enum Newest {
    static func list(_ folders: [URL], count: Int = 8) -> [[String: Any]] {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey, .isRegularFileKey]
        return folders.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? [] }
            .compactMap { url -> (URL, Date)? in
                // Still on its way.
                guard !["download", "crdownload", "part"].contains(url.pathExtension.lowercased()), let facts = try? url.resourceValues(forKeys: Set(keys)), facts.isRegularFile == true else { return nil }
                return (url, facts.addedToDirectoryDate ?? facts.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.1 > $1.1 }.prefix(count)
            .map { ["path": $0.0.path, "name": $0.0.lastPathComponent, "at": $0.1.timeIntervalSince1970 * 1000] }
    }
}

/// While the screen is off nobody can see anything, so Sill stops looking around until it is on again.
@MainActor
enum Rest {
    private(set) static var on = false
    static func start() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { on = true } }
        center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { on = false } }
    }
}
