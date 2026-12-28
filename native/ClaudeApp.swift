// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices

/// Ordinary chats in the Claude app tell nobody when they are done. Its Stop button does: it is there exactly while Claude works.
/// Only the names of a few buttons, the chat's title and its address are read, never a message. Needs the Accessibility permission.
@MainActor
enum ClaudeApp {
    struct Page: Equatable { var url = "", title = "", buttons: [String] = [] }
    /// One chat over time. A single look without the Stop button can be the page redrawing itself, two mean that it is over.
    struct Chat: Equatable {
        var state = "", quiet = 0
        /// Takes in one look, and says whether there is something to tell.
        mutating func see(_ buttons: [String]) -> Bool {
            let now = ClaudeApp.meaning(buttons), before = state
            if !now.isEmpty { state = now; quiet = 0 } else {
                quiet += 1
                if state.isEmpty { state = "idle" } else if ["working", "asking"].contains(state), quiet > 1 { state = "done" }
            }
            return state != before && !(before.isEmpty && state == "idle")
        }
    }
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
            let pages = read(pid)
            DispatchQueue.main.async { busy = false; heard(pages) }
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

    nonisolated private static func read(_ pid: pid_t) -> [Page] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        var out: [Page] = []
        for window in value(app, "AXWindows") as? [AXUIElement] ?? [] {
            for page in pages(in: window) {
                let ask: [String: Any] = ["AXSearchKey": "AXButtonSearchKey", "AXDirection": "AXDirectionNext", "AXResultsLimit": 400]
                var found: CFTypeRef?
                AXUIElementCopyParameterizedAttributeValue(page, "AXUIElementsForSearchPredicate" as CFString, ask as CFTypeRef, &found)
                let buttons = found as? [AXUIElement] ?? []
                let names = buttons.map { b -> String in let name = text(b, "AXDescription"); return name.isEmpty ? text(b, "AXTitle") : name }
                out.append(Page(url: (value(page, "AXURL") as? URL)?.absoluteString ?? "", title: text(page, "AXTitle"), buttons: names.filter(telling)))
            }
        }
        return out
    }

    /// Only buttons that say what Claude is doing are kept. Everything else, chat names in the sidebar included, is dropped at once.
    nonisolated static func telling(_ name: String) -> Bool {
        let name = name.lowercased()
        return name.count < 40 && (stops.contains(name) || yes.contains { name.hasPrefix($0) } || no.contains { name.hasPrefix($0) } || ["skip", "submit"].contains(name))
    }
    nonisolated private static let stops: Set<String> = ["stop response", "stop generating", "停止回應", "停止响应", "停止生成", "応答を停止"]
    nonisolated private static let yes = ["allow", "approve", "always allow", "允許", "允许", "許可"]
    nonisolated private static let no = ["deny", "decline", "don't allow", "don’t allow", "reject", "拒絕", "拒绝"]

    /// A question has both a yes and a no. One of them alone could be anything.
    nonisolated static func meaning(_ buttons: [String]) -> String {
        let names = buttons.map { $0.lowercased() }
        if names.contains(where: { n in yes.contains { n.hasPrefix($0) } }), names.contains(where: { n in no.contains { n.hasPrefix($0) } }) { return "asking" }
        if names.contains("skip"), names.contains("submit") { return "asking" }
        return names.contains { stops.contains($0) } ? "working" : ""
    }

    private static func heard(_ pages: [Page]) {
        guard wanted else { return }
        // The window's own frame is a page too, without a title or an address of a chat.
        let open = pages.filter { $0.url.hasPrefix("http") }
        var now: Set<String> = []
        for page in open {
            let id = "chat " + (URL(string: page.url)?.path ?? page.url)
            guard now.insert(id).inserted else { continue }
            var chat = chats[id] ?? Chat()
            let news = chat.see(page.buttons)
            chats[id] = chat
            if news { Claude.chat(id, title(page.title), chat.state) }
        }
        // Someone who opens another chat cannot be told about this one any more. Coming back shows them what happened.
        for id in chats.keys where !now.contains(id) { chats.removeValue(forKey: id); Claude.leave(id) }
        let states = chats.values.map { $0.state }
        say(open.isEmpty ? "No Claude window is open" : states.contains("asking") ? "Claude needs you" : states.contains("working") ? "Claude is working" : "Watching the open chat")
    }

    static func title(_ text: String) -> String {
        let name = text.replacingOccurrences(of: #"\s*[-–|\\]\s*Claude$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return name == "Claude" ? "" : name
    }
}
