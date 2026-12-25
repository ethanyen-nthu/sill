// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Swaps between two prepared looks at set times. The pictures are drawn ahead, so a change costs nothing.
@MainActor
enum DayNight {
    private static var timer: Timer?

    static func start() {
        check()
        let timer = Timer(timeInterval: 30, repeats: true) { _ in MainActor.assumeIsolated { check() } }
        timer.tolerance = 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    static func turnOff() { Store.shared.patch(["schedule": NSNull(), "phase": NSNull()]) }

    static func turnOn(_ plan: [String: Any]) throws {
        guard let dayAt = minutes(plan["dayAt"]), let nightAt = minutes(plan["nightAt"]), dayAt != nightAt else {
            throw Problem(text: "Choose two different times")
        }
        var schedule: [String: Any] = ["dayAt": dayAt, "nightAt": nightAt]
        var keep: Set<String> = []
        for name in ["day", "night"] {
            guard var part = plan[name] as? [String: Any], let images = part["images"] as? [[String: Any]] else { throw Problem(text: "No picture was made") }
            let files = try Wallpaper.store(images, prefix: "scheduled-\(name)")
            part.removeValue(forKey: "images")
            part["files"] = files
            schedule[name] = part
            keep.formUnion(files.values)
        }
        Store.shared.patch(["schedule": schedule, "phase": NSNull()])
        check()
        Wallpaper.clear(prefix: "scheduled-", keeping: keep)
    }

    private static func check() {
        let schedule = Store.shared.dict("schedule")
        guard let dayAt = schedule["dayAt"] as? Int, let nightAt = schedule["nightAt"] as? Int else { return }
        let clock = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let now = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
        let isDay = dayAt < nightAt ? (now >= dayAt && now < nightAt) : (now >= dayAt || now < nightAt)
        let phase = isDay ? "day" : "night"
        // Only at a change, so a look you pick by hand stays until the next one.
        guard Store.shared.state["phase"] as? String != phase, let part = schedule[phase] as? [String: Any] else { return }
        Store.shared.patch(["phase": phase])
        if let files = part["files"] as? [String: String] { Wallpaper.use(files) }
        var changes: [String: Any] = [:]
        for key in ["look", "background", "style"] { changes[key] = part[key] }
        App.shared.change(changes)
        MacSettings.set(part["mac"] as? [String: Any] ?? [:])
        App.shared.refreshMacSoon()
    }

    /// "07:30" as minutes after midnight.
    private static func minutes(_ value: Any?) -> Int? {
        let parts = (value as? String ?? "").split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }
}
