// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ApplicationServices

/// Ordinary chats in the Claude app tell nobody when they are done. The app's page does, in what it offers to screen readers: the sidebar marks a chat
/// as running or as awaiting an answer, a line in the open chat says that Claude is responding or has finished, and a Stop button is there while it works.
/// Only these marks, the names of a few buttons and the chats' names and addresses are read, never a message. Needs the Accessibility permission.
@MainActor
enum ClaudeApp {
    /// What one look at a page found. A page that gave nothing at all, which happens while it redraws, says nothing about Claude.
    struct Look: Equatable {
        var line = "", stop = false, asks = false, blind = false
        /// A Skip button alone: a question, if Claude was at work until now.
        var skip = false
        /// Two views of the same chat. Work or a question in either one counts, "finished" only when neither has any.
        func and(_ other: Look) -> Look {
            if blind { return other }
            if other.blind { return self }
            return Look(line: [line, other.line].contains("working") ? "working" : line.isEmpty ? other.line : line, stop: stop || other.stop, asks: asks || other.asks, skip: skip || other.skip)
        }
    }
    struct Page { var url = "", title = "", look = Look() }
    /// One chat over time.
    struct Chat: Equatable {
        var state = ""
        private var first: Date?, quiet: Date?
        /// Claude has been seen responding since the last message. Until then "finished" is about the answer before.
        private var began = false
        /// Right after a chat opens, the page can still show the one before it.
        static let settling = 1.5
        /// "Finished" has to last this long, and a missing Stop button without that word a good deal longer: it also goes away for a moment after a message is sent.
        static let sure = 2.5, unsure = 10.0

        /// Takes in one look, and says whether there is something to tell.
        mutating func see(_ look: Look, at now: Date = Date()) -> Bool {
            guard !look.blind else { return false }
            guard let first else { self.first = now; return false }
            guard now.timeIntervalSince(first) >= Chat.settling else { return false }
            let before = state, asks = look.asks || look.skip && !look.stop && ["working", "asking"].contains(state)
            if asks || look.stop || look.line == "working" {
                quiet = nil
                if look.line == "working" { began = true } else if !["working", "asking"].contains(state) { began = false }
                state = asks ? "asking" : "working"
            } else if ["working", "asking"].contains(state) {
                let since = quiet ?? now
                quiet = since
                if now.timeIntervalSince(since) >= (began && look.line == "done" ? Chat.sure : Chat.unsure) {
                    // A question that was closed without an answer is over, but nothing was finished.
                    state = state == "asking" ? "idle" : "done"
                    began = false
                    quiet = nil
                }
            } else if state.isEmpty { state = "idle" }
            return state != before && !(before.isEmpty && state == "idle")
        }
    }
    static let bundle = "com.anthropic.claudefordesktop"
    private static let queue = DispatchQueue(label: "sill.claude-app", qos: .utility)
    private static var timer: Timer?
    private static var busy = false
    private static var woken: pid_t = 0
    private static var chats: [String: Chat] = [:]
    /// Looks since a chat was last there. The list is empty for a moment while it redraws.
    private static var missed: [String: Int] = [:]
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
            missed = [:]
            status = ""
            return
        }
        let timer = Timer(timeInterval: 1, repeats: true) { _ in MainActor.assumeIsolated { look() } }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        look()
    }

    /// The app only describes its page to those who ask for it.
    private static func wake(_ pid: pid_t, _ on: Bool) {
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXManualAccessibility" as CFString, (on ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef)
    }

    private static var beat = 0
    /// How many seconds from one look to the next: every second while something happens, or while someone is in Claude.
    static func pause(active: Bool, states: [String]) -> Int { active || states.contains { $0 == "working" || $0 == "asking" } ? 1 : 3 }

    private static func look() {
        guard !busy, !Rest.on else { return }
        beat += 1
        if woken != 0, beat % pause(active: NSWorkspace.shared.frontmostApplication?.processIdentifier == woken, states: chats.values.map { $0.state }) != 0 { return }
        guard Tiler.allowed else { say("Needs Accessibility, under Windows"); return }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { woken = 0; say("The Claude app is closed"); return }
        let pid = app.processIdentifier
        if woken != pid { wake(pid, true); woken = pid; say("Getting to know the Claude app"); return }
        busy = true
        let behind = !app.isActive
        queue.async {
            let pages = read(pid, behind: behind)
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

    /// Kept between looks, so that a chat at rest costs a few questions a second and not hundreds. Only used on the queue.
    private struct Memory { var line: AXUIElement?, misses = 0, looks = 0, buttons: [String] = [], blind = false }
    nonisolated(unsafe) private static var memories: [String: Memory] = [:]

    nonisolated private static func search(_ page: AXUIElement, _ key: String, _ limit: Int) -> [AXUIElement] {
        let ask: [String: Any] = ["AXSearchKey": key, "AXDirection": "AXDirectionNext", "AXResultsLimit": limit]
        var found: CFTypeRef?
        AXUIElementCopyParameterizedAttributeValue(page, "AXUIElementsForSearchPredicate" as CFString, ask as CFTypeRef, &found)
        return found as? [AXUIElement] ?? []
    }

    /// What the line for screen readers says. Any other live text on the page is passed over.
    nonisolated static func meaning(of line: String) -> String { line == "Claude is responding" ? "working" : line == "Claude finished the response" ? "done" : "" }

    nonisolated private static func says(_ region: AXUIElement) -> String {
        for part in value(region, "AXChildren") as? [AXUIElement] ?? [] {
            let words = text(part, "AXValue"), said = meaning(of: words.isEmpty ? text(part, "AXTitle") : words)
            if !said.isEmpty { return said }
        }
        return ""
    }

    nonisolated private static func look(at page: AXUIElement, _ url: String) -> Look {
        var memory = memories[url] ?? Memory(), line = memory.line.map(says) ?? ""
        if line.isEmpty {
            // Searched for again each time it is lost, and now and then on a page that never had one.
            memory.line = nil
            if memory.misses < 5 || memory.misses % 5 == 0 {
                for region in search(page, "AXLiveRegionSearchKey", 200) { line = says(region); if !line.isEmpty { memory.line = region; break } }
            }
            memory.misses = line.isEmpty ? memory.misses + 1 : 0
        }
        // At rest the line alone shows when Claude starts, so the buttons are only looked over now and then.
        if line != "done" || !memory.buttons.isEmpty || memory.blind || memory.looks % 5 == 0 {
            let buttons = search(page, "AXButtonSearchKey", 1000)
            memory.blind = buttons.isEmpty
            memory.buttons = buttons.map { b in let name = text(b, "AXDescription"); return name.isEmpty ? text(b, "AXTitle") : name }.filter(telling)
        }
        memory.looks += 1
        memories[url] = memory
        let state = meaning(memory.buttons)
        return Look(line: line, stop: state == "working", asks: state == "asking", blind: memory.blind && line.isEmpty, skip: memory.buttons.contains { $0.lowercased() == "skip" })
    }

    /// The words the sidebar adds after a chat's name. Nil when the label does not start with the name.
    nonisolated static func mark(_ label: String, name: String) -> Look? {
        guard !name.isEmpty, label.hasPrefix(name) else { return nil }
        let words = label.dropFirst(name.count).trimmingCharacters(in: .whitespaces).lowercased()
        return Look(line: words.hasPrefix("running") ? "working" : "done", asks: ["awaiting", "waiting", "needs"].contains { words.hasPrefix($0) })
    }

    nonisolated(unsafe) private static var beside: [Page] = [], turns = 0

    /// Every chat in the sidebar. Looked over every other time, which is soon enough for a chat nobody is watching.
    nonisolated private static func sidebar(of page: AXUIElement) -> [Page] {
        search(page, "AXLinkSearchKey", 120).compactMap { link in
            guard let url = value(link, "AXURL") as? URL, url.path.hasPrefix("/chat/") else { return nil }
            let label = text(link, "AXDescription")
            for part in value(link, "AXChildren") as? [AXUIElement] ?? [] {
                let name = text(part, "AXValue")
                if let look = mark(label, name: name) { return Page(url: url.absoluteString, title: name, look: look) }
            }
            return nil
        }
    }

    nonisolated(unsafe) private static var windows: [AXUIElement] = [], windowsOf: pid_t = 0

    /// The app's windows. macOS only lists those on the Space in front, but the main one can still be asked from any other.
    nonisolated private static func windows(of app: AXUIElement, _ pid: pid_t) -> [AXUIElement] {
        if pid != windowsOf { windows = []; windowsOf = pid }
        windows = windows.filter { !text($0, "AXRole").isEmpty }
        var here = value(app, "AXWindows") as? [AXUIElement] ?? []
        for name in ["AXMainWindow", "AXFocusedWindow"] {
            if let one = value(app, name), CFGetTypeID(one) == AXUIElementGetTypeID() { here.append(one as! AXUIElement) }
        }
        for window in here where !windows.contains(where: { CFEqual($0, window) }) { windows.append(window) }
        return windows
    }

    /// Whether the app has a window at all, on any Space.
    private static func hasWindow(_ pid: pid_t) -> Bool {
        (CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).contains {
            $0["kCGWindowOwnerPID"] as? Int == Int(pid) && $0["kCGWindowLayer"] as? Int == 0 && (($0["kCGWindowBounds"] as? [String: Any])?["Height"] as? Double ?? 0) > 300
        }
    }

    /// While no part of its window shows, the app stops describing what changes on its page, unless it is asked to do something there.
    /// Scrolling to the first button, which sits in the fixed top corner, moves nothing and is enough.
    nonisolated private static func stir(_ page: AXUIElement) {
        if let calm = search(page, "AXButtonSearchKey", 1).first { AXUIElementPerformAction(calm, "AXScrollToVisible" as CFString) }
    }

    nonisolated private static func read(_ pid: pid_t, behind: Bool) -> [Page] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        var out: [Page] = [], side: [Page] = []
        turns += 1
        let all = windows(of: app, pid)
        for window in all {
            for page in pages(in: window) {
                // The window's own frame is a page too, without the address of a chat.
                let url = (value(page, "AXURL") as? URL)?.absoluteString ?? ""
                guard url.hasPrefix("http") else { continue }
                if behind, turns % 2 == 1 { stir(page) }
                out.append(Page(url: url, title: text(page, "AXTitle"), look: look(at: page, url)))
                if turns % 2 == 0 { side += sidebar(of: page) }
            }
        }
        memories = memories.filter { old in out.contains { $0.url == old.key } }
        if turns % 2 == 0 { beside = side }
        return out.isEmpty ? [] : out + beside
    }

    /// Only buttons that say what Claude is doing are kept. Everything else, chat names in the sidebar included, is dropped at once.
    nonisolated static func telling(_ name: String) -> Bool {
        let name = name.lowercased()
        return name.count < 40 && (stops.contains(name) || yes.contains { name.hasPrefix($0) } || no.contains { name.hasPrefix($0) } || name == "skip")
    }
    nonisolated private static let stops: Set<String> = ["stop response", "stop generating", "停止回應", "停止响应", "停止生成", "応答を停止"]
    nonisolated private static let yes = ["allow", "approve", "always allow", "允許", "允许", "許可"]
    nonisolated private static let no = ["deny", "decline", "don't allow", "don’t allow", "reject", "拒絕", "拒绝"]

    /// A question has both a yes and a no. One of them alone could be anything.
    nonisolated static func meaning(_ buttons: [String]) -> String {
        let names = buttons.map { $0.lowercased() }
        if names.contains(where: { n in yes.contains { n.hasPrefix($0) } }), names.contains(where: { n in no.contains { n.hasPrefix($0) } }) { return "asking" }
        return names.contains { stops.contains($0) } ? "working" : ""
    }

    private static func heard(_ pages: [Page]) {
        guard wanted else { return }
        // Out of sight on another Space is not gone.
        if pages.isEmpty, hasWindow(woken) { say("Look at Claude once, so Sill can find it"); return }
        var now: [String: Page] = [:]
        for page in pages {
            let id = "chat " + (URL(string: page.url)?.path ?? page.url)
            if let other = now[id] { now[id] = Page(url: page.url, title: page.title.isEmpty ? other.title : page.title, look: other.look.and(page.look)) } else { now[id] = page }
        }
        for (id, page) in now {
            var chat = chats[id] ?? Chat()
            let news = chat.see(page.look)
            chats[id] = chat
            if news { Claude.chat(id, title(page.title), chat.state) }
        }
        // With the sidebar closed, only the open chat can be followed.
        for id in chats.keys { missed[id] = now[id] == nil ? (missed[id] ?? 0) + 1 : nil }
        for id in chats.keys where missed[id] ?? 0 > 9 {
            let state = chats.removeValue(forKey: id)?.state
            missed[id] = nil
            // An end that nobody has seen yet keeps its light.
            if state != "done" { Claude.leave(id) }
        }
        let states = chats.values.map { $0.state }
        say(pages.isEmpty ? "No Claude window is open" : states.contains("asking") ? "Claude needs you" : states.contains("working") ? "Claude is working" : now.count > 1 ? "Watching \(now.count) chats" : "Watching the open chat")
    }

    static func title(_ text: String) -> String {
        let name = text.replacingOccurrences(of: #"\s*[-–|\\]\s*Claude$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return name == "Claude" ? "" : name
    }
}
