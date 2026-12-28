// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Apple Shortcuts as buttons in the island. macOS brings a small tool that lists and runs them.
@MainActor
enum Shortcuts {
    private(set) static var names: [String] = []

    /// Answers with what is known and looks again for next time.
    static func list() -> [String] {
        start(["list"]) { _, text in
            let now = text.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
            if now != names { names = now; App.shared.broadcast("shortcuts", now) }
        }
        return names
    }

    static func run(_ name: String) {
        start(["run", name]) { code, _ in if code != 0 { App.shared.island?.notice("zap", "“\(name)” did not finish") } }
    }

    private static func start(_ words: [String], then done: @escaping @MainActor (Int32, String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let job = Process(), pipe = Pipe()
            job.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            job.arguments = words
            job.standardOutput = pipe
            job.standardError = FileHandle.nullDevice
            guard (try? job.run()) != nil else { return }
            let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            job.waitUntilExit()
            let code = job.terminationStatus
            DispatchQueue.main.async { done(code, text) }
        }
    }
}
