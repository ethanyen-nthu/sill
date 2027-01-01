// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import EventKit

/// The next few calendar events, for the Up Next gadget. Read only, and only after you allow it.
@MainActor
enum Agenda {
    private static let store = EKEventStore()

    static var allowed: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) { return status == .fullAccess }
        return status == .authorized
    }

    static func ask() {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .denied || status == .restricted {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
            return
        }
        if #available(macOS 14.0, *) { store.requestFullAccessToEvents { _, _ in } } else { store.requestAccess(to: .event) { _, _ in } }
    }

    static func read() -> [String: Any] {
        guard allowed else { return ["allowed": false] }
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now
        let found = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { $0.status != .canceled }
            .sorted { $0.startDate < $1.startDate }
            .prefix(4)
        return ["allowed": true, "items": found.map { event -> [String: Any] in
            ["title": event.title ?? "Event", "start": event.startDate.timeIntervalSince1970 * 1000, "end": event.endDate.timeIntervalSince1970 * 1000,
             "allDay": event.isAllDay, "color": hex(event.calendar?.color), "place": event.location ?? ""]
        }]
    }

    private static func hex(_ color: NSColor?) -> String {
        guard let color = color?.usingColorSpace(.sRGB) else { return "#8c8c8c" }
        return String(format: "#%02x%02x%02x", Int(color.redComponent * 255), Int(color.greenComponent * 255), Int(color.blueComponent * 255))
    }
}

/// Draws backgrounds without the main window, for looks applied from the side panel and for a fresh one each day.
@MainActor
enum Studio {
    private static var host: WebHost?
    private static var window: NSWindow?
    private static var timer: Timer?

    static func start() {
        let timer = Timer(timeInterval: 60, repeats: true) { _ in MainActor.assumeIsolated { freshen() } }
        timer.tolerance = 20
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        freshen()
    }

    static func apply(look id: String) { Backdrop.hand(to: Backdrop.owner == "fresh" ? "fresh" : "me"); add("look:" + id) }
    /// Another display, or a background that has to be drawn again.
    static func again() { add("again") }
    /// Icons and folders take the color of a background that changed by itself.
    static func follow() {
        let state = Store.shared.state
        guard (state["icons"] as? [String: Any])?["match"] as? Bool ?? false || (state["tint"] as? [String: Any])?["match"] as? Bool ?? false else { return }
        add("match")
    }

    /// "fresh" draws another variation now, "everything" matches icons and folders too.
    static func once(_ job: String) { if ["fresh", "rotate", "everything"].contains(job) { add(job) } }

    /// One job at a time, in the order they came.
    private static var jobs: [String] = []
    private static func add(_ job: String) {
        guard SelfTest.folder == nil || SelfTest.real || job.hasPrefix("look:") else { return }
        if !jobs.contains(job) { jobs.append(job) }
        next()
    }
    private static func next() {
        guard host == nil, !jobs.isEmpty else { return }
        run(jobs.removeFirst())
    }

    static func isDue(every: String, last: Date, now: Date) -> Bool {
        switch every {
        case "hour": return !Calendar.current.isDate(last, equalTo: now, toGranularity: .hour)
        case "day": return !Calendar.current.isDate(last, inSameDayAs: now)
        default: return false
        }
    }

    private static func freshen() {
        let state = Store.shared.state
        let owner = Backdrop.owner
        guard owner == "fresh" || owner == "rotate", host == nil else { return }
        let every = ["hour", "day"].contains(state["fresh"] as? String ?? "") ? state["fresh"] as? String ?? "day" : "day"
        // A picture has no variations.
        if owner == "fresh" { guard let background = state["background"] as? [String: Any], background["kind"] as? String != "photo" else { return } }
        guard let last = (state["freshened"] as? NSNumber)?.doubleValue else {
            Store.shared.patch(["freshened": Date().timeIntervalSince1970])
            return
        }
        guard isDue(every: every, last: Date(timeIntervalSince1970: last), now: Date()) else { return }
        Store.shared.patch(["freshened": Date().timeIntervalSince1970])
        add(owner)
    }

    private static func run(_ job: String) {
        let host = WebHost(page: "studio.html", id: job, clear: true)
        // A page only gets the graphics chip while its window is on screen, so it has one that cannot be seen.
        let window = QuietPanel(size: NSSize(width: 40, height: 40))
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.contentView = host.holder
        window.ignoresMouseEvents = true
        window.alphaValue = 0
        window.orderFrontRegardless()
        host.window = window
        self.host = host
        self.window = window
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { if self.host === host { done() } }
    }

    static func done() {
        host?.close()
        host = nil
        window = nil
        next()
    }
}
