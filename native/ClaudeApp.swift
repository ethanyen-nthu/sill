// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices

/// Ordinary chats in the Claude app tell nobody when they are done. Its Stop button does: it is there exactly while Claude works.
/// Only the names of a few buttons, the chat's title and its address are read, never a message. Needs the Accessibility permission.
@MainActor
enum ClaudeApp {
    struct Page: Equatable { var url = "", title = "", buttons: [String] = [] }
    private struct Chat { var state = "", quiet = 0 }
    static let bundle = "com.anthropic.claudefordesktop"
    private static let queue = DispatchQueue(label: "sill.claude-app", qos: .utility)
    private static var timer: Timer?
    private static var busy = false
    private static var woken: pid_t = 0
    private static var chats: [String: Chat] = [:]
    /// What the last look found, in a few words, for the Claude page in Sill.
    private(set) static var status = ""

    static var wanted: Bool { Store.shared.dict("claude")["chats"] as? Bool ?? false }

    static func sync() {
        timer?.invalidate()
        timer = nil
        guard wanted else {
            if woken != 0 { wake(woken, false); woken = 0 }
            for id in chats.keys { Claude.leave(id) }
            chats = [:]
            status = ""
            return
        }
        let timer = Timer(timeInterval: 1.5, repeats: true) { _ in MainActor.assumeIsolated { look() } }
        timer.tolerance = 0.4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        look()
    }

    /// The app only describes its page to those who ask for it.
    private static func wake(_ pid: pid_t, _ on: Bool) {
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXManualAccessibility" as CFString, (on ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef)
    }

    private static func look() {
        guard !busy else { return }
        guard Tiler.allowed else { say("Needs Accessibility, under Windows"); return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { woken = 0; say("The Claude app is closed"); return }
        let pid = app.processIdentifier
        if woken != pid { wake(pid, true); woken = pid; say("Getting to know the Claude app"); return }
        busy = true
        queue.async {
            let (pages, note) = read(pid)
            DispatchQueue.main.async { busy = false; heard(pages, note) }
        }
    }

    private static func say(_ text: String) { if text != status { status = text; Claude.tell() } }

    // MARK: Reading

    nonisolated private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }
    nonisolated private static func text(_ element: AXUIElement, _ name: String) -> String { value(element, name) as? String ?? "" }

    /// The web pages inside the app's windows. Their contents are not walked through.
    nonisolated private static func pages(in element: AXUIElement, depth: Int = 0) -> [AXUIElement] {
        if text(element, "AXRole") == "AXWebArea" { return [element] }
        guard depth < 14 else { return [] }
        return (value(element, "AXChildren") as? [AXUIElement] ?? []).flatMap { pages(in: $0, depth: depth + 1) }
    }

    nonisolated private static func read(_ pid: pid_t) -> ([Page], String) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        var out: [Page] = [], count = 0
        for window in value(app, "AXWindows") as? [AXUIElement] ?? [] {
            for page in pages(in: window) {
                let ask: [String: Any] = ["AXSearchKey": "AXButtonSearchKey", "AXDirection": "AXDirectionNext", "AXResultsLimit": 400]
                var found: CFTypeRef?
                AXUIElementCopyParameterizedAttributeValue(page, "AXUIElementsForSearchPredicate" as CFString, ask as CFTypeRef, &found)
                let buttons = found as? [AXUIElement] ?? []
                count += buttons.count
                let names = buttons.map { b -> String in let name = text(b, "AXDescription"); return name.isEmpty ? text(b, "AXTitle") : name }
                out.append(Page(url: (value(page, "AXURL") as? URL)?.absoluteString ?? "", title: text(page, "AXTitle"), buttons: names.filter(telling)))
            }
        }
        return (out, "\(out.count) pages, \(count) buttons: " + out.map { $0.buttons.joined(separator: " | ") }.joined(separator: " || "))
    }

    /// Only buttons that say what Claude is doing are kept. Everything else, chat names in the sidebar included, is dropped at once.
    nonisolated static func telling(_ name: String) -> Bool {
        let name = name.lowercased()
        return name.count < 40 && ["stop", "allow", "deny", "approve", "send", "submit", "skip", "decline", "停止", "允許", "拒絕"].contains { name.hasPrefix($0) }
    }

    private static func heard(_ pages: [Page], _ note: String) { if wanted { say(note) } }
}
