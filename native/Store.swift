// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Everything the app remembers, kept as one JSON file in Application Support.
@MainActor
final class Store {
    static let shared = Store()
    let folder: URL
    private let file: URL
    private(set) var state: [String: Any] = [:]

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = SelfTest.folder?.appendingPathComponent("Data", isDirectory: true) ?? base.appendingPathComponent("Sill", isDirectory: true)
        file = folder.appendingPathComponent("state.json")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: file) {
            if let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                state = saved
            } else {
                // Keep an unreadable file rather than overwriting it: it holds notes and the restore point.
                let aside = folder.appendingPathComponent("state-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: file, to: aside)
            }
        }
    }

    func patch(_ changes: [String: Any]) {
        for (key, value) in changes {
            if value is NSNull { state.removeValue(forKey: key) } else { state[key] = value }
        }
        save()
    }

    private func save() {
        guard let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: file, options: .atomic)
    }

    func dict(_ key: String) -> [String: Any] { state[key] as? [String: Any] ?? [:] }
}

func jsonString(_ value: Any) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
          let text = String(data: data, encoding: .utf8) else { return "null" }
    return text
}
