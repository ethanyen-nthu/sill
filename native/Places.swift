// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The first look into Desktop, Documents or Downloads makes macOS ask, and whoever looks waits until someone answers.
/// That look happens out of the way, so the island, the side panel and the window go on working meanwhile.
@MainActor
enum Places {
    static func needed(_ command: String, _ args: [String: Any]) -> [String] {
        switch command {
        case "tidyPlan", "tidy": return [args["place"] as? String == "downloads" ? "Downloads" : "Desktop"]
        case "tidyWeekly": return [Store.shared.dict("weekly")["place"] as? String == "desktop" ? "Desktop" : "Downloads"]
        case "countFolders", "matchFolders": return (args["places"] as? [String] ?? []).compactMap { Folders.places[$0] }
        case "newest": return ["Downloads", "Desktop"]
        case "allowFiles": return ["Desktop", "Documents", "Downloads"]
        default: return []
        }
    }

    static func ask(_ names: [String], then: @escaping @MainActor () -> Void) {
        guard !names.isEmpty, SelfTest.folder == nil else { then(); return }
        let home = NSHomeDirectory()
        DispatchQueue.global(qos: .userInitiated).async {
            for name in names { _ = try? FileManager.default.contentsOfDirectory(atPath: home + "/" + name) }
            DispatchQueue.main.async { MainActor.assumeIsolated { then() } }
        }
    }
}
