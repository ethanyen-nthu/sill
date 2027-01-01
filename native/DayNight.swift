// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Who decides what the background is. Only ever one of these, so two of them cannot fight over it.
@MainActor
enum Backdrop {
    /// "me" stays as it is, "fresh" draws new variations, "rotate" goes through the saved ones, "daynight" and "modes" swap two looks.
    static let owners = ["me", "fresh", "rotate", "daynight", "modes"]
    static var owner: String { Store.shared.state["auto"] as? String ?? "me" }

    /// Settings from before 3.1 could have two of them on. The swap by time was the one that showed.
    static func start() {
        let store = Store.shared
        guard store.state["auto"] == nil else { return }
        store.patch(["auto": earlier(store.state)])
    }

    static func earlier(_ state: [String: Any]) -> String {
        if state["schedule"] is [String: Any] { return "daynight" }
        return ["hour", "day"].contains(state["fresh"] as? String ?? "") ? "fresh" : "me"
    }

    static func hand(to owner: String) {
        guard owners.contains(owner) else { return }
        var changes: [String: Any] = ["auto": owner]
        if owner != "daynight", owner != "modes" { changes["schedule"] = NSNull(); changes["phase"] = NSNull(); changes["mode"] = NSNull() }
        if owner != "daynight" { changes["dayNight"] = Store.shared.dict("dayNight").merging(["on": false]) { $1 } }
        if owner == "fresh" || owner == "rotate" { changes["freshened"] = Date().timeIntervalSince1970 }
        App.shared.change(changes)
    }
}

/// Swaps between two prepared looks: day and night, or work and free time. The pictures are drawn ahead, so a change costs nothing.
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

    static func turnOff() { if ["daynight", "modes"].contains(Backdrop.owner) { Backdrop.hand(to: "me") } }

    static func names(_ kind: String) -> [String] { kind == "modes" ? ["work", "free"] : ["day", "night"] }

    /// `plan` has both looks with their pictures. Work and free time can go without times, and then only change by hand.
    static func turnOn(_ plan: [String: Any]) throws {
        let kind = plan["kind"] as? String == "modes" ? "modes" : "daynight"
        var schedule: [String: Any] = ["kind": kind]
        if kind == "daynight" || plan["timed"] as? Bool ?? true {
            guard let first = minutes(plan["dayAt"]), let second = minutes(plan["nightAt"]), first != second else { throw Problem(text: "Choose two different times") }
            schedule["dayAt"] = first
            schedule["nightAt"] = second
        }
        if kind == "modes" {
            let days = (plan["days"] as? [NSNumber] ?? []).map { $0.intValue }.filter { (0...6).contains($0) }
            if schedule["dayAt"] != nil, days.isEmpty { throw Problem(text: "Choose at least one day for work") }
            schedule["days"] = days
        }
        var keep: Set<String> = []
        for name in names(kind) {
            guard var part = plan[name] as? [String: Any], let images = part["images"] as? [[String: Any]] else { throw Problem(text: "No picture was made") }
            let files = try Wallpaper.store(images, prefix: "scheduled-\(name)")
            guard !files.isEmpty else { throw Problem(text: "No picture was made") }
            part.removeValue(forKey: "images")
            part["files"] = files
            schedule[name] = part
            keep.formUnion(files.values)
        }
        Store.shared.patch(["schedule": schedule, "phase": NSNull()])
        Backdrop.hand(to: kind)
        if schedule["dayAt"] == nil { swap(to: names(kind)[0]) } else { check() }
        Wallpaper.clear(prefix: "scheduled-", keeping: keep.union(Store.shared.dict("backgroundFiles").values.compactMap { $0 as? String }))
    }

    /// Which of the two it should be at this minute. Days count from 0 for Sunday. Work that runs past midnight belongs to the day it began.
    static func slot(_ schedule: [String: Any], minute now: Int, weekday: Int) -> String? {
        guard let first = (schedule["dayAt"] as? NSNumber)?.intValue, let second = (schedule["nightAt"] as? NSNumber)?.intValue else { return nil }
        let kind = schedule["kind"] as? String ?? "daynight", names = names(kind)
        let inside = first < second ? now >= first && now < second : now >= first || now < second
        guard inside, kind == "modes", let days = (schedule["days"] as? [NSNumber])?.map({ $0.intValue }) else { return names[inside ? 0 : 1] }
        let began = first > second && now < second ? (weekday + 6) % 7 : weekday
        return names[days.contains(began) ? 0 : 1]
    }

    private static func check() {
        let schedule = Store.shared.dict("schedule")
        let clock = Calendar.current.dateComponents([.hour, .minute, .weekday], from: Date())
        guard let slot = slot(schedule, minute: (clock.hour ?? 0) * 60 + (clock.minute ?? 0), weekday: (clock.weekday ?? 1) - 1) else { return }
        // Only at a change, so a switch by hand stays until the next one.
        guard Store.shared.state["phase"] as? String != slot else { return }
        Store.shared.patch(["phase": slot])
        swap(to: slot)
    }

    /// By time, or with one click.
    static func swap(to name: String) {
        guard let part = Store.shared.dict("schedule")[name] as? [String: Any] else { return }
        if let files = part["files"] as? [String: String] { Wallpaper.use(files) }
        var changes: [String: Any] = ["mode": name]
        for key in ["look", "background", "style", "gadgets", "positions", "clock"] where part[key] != nil { changes[key] = part[key] }
        App.shared.change(changes)
        MacSettings.set(part["mac"] as? [String: Any] ?? [:])
        App.shared.refreshMacSoon()
        Studio.follow()
    }

    static func switchOver(to name: String?) throws {
        let schedule = Store.shared.dict("schedule"), names = names(schedule["kind"] as? String ?? "daynight")
        guard schedule[names[0]] != nil else { throw Problem(text: "Choose your two looks under Background first") }
        let now = Store.shared.state["mode"] as? String
        let wanted = name.flatMap { names.contains($0) ? $0 : nil } ?? (now == names[0] ? names[1] : names[0])
        if wanted != now { swap(to: wanted) }
    }

    /// "07:30" as minutes after midnight.
    private static func minutes(_ value: Any?) -> Int? {
        let parts = (value as? String ?? "").split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }
}
