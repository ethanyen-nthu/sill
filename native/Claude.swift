// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Knows when Claude Code is working, waiting for an answer or done, through the hooks Claude Code offers for this.
/// Nothing is connected until someone presses Connect, and Disconnect takes every line out again.
@MainActor
enum Claude {
    struct Session { var project = "", state = "", since = Date(), host = "", tokens = 0, size = 0, transcript = "" }
    private(set) static var sessions: [String: Session] = [:]
    private static var usage: [String: Any] = [:]
    private static var usageAt = Date.distantPast
    private static var timer: Timer?

    static var folder: URL { Store.shared.folder.appendingPathComponent("claude", isDirectory: true) }
    private static var script: URL { folder.appendingPathComponent("listen.sh") }
    private static var usageFile: URL { folder.appendingPathComponent("usage.json") }
    private static var settingsFile: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json").resolvingSymlinksInPath() }
    private static var command: String { quoted(script.path) }
    static func quoted(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    // MARK: Connecting

    /// Which moments to hear about, and what each one means here.
    static let moments: [(event: String, matcher: String?, means: String)] = [
        ("UserPromptSubmit", nil, "prompt"), ("PostToolUse", nil, "tool"), ("PreToolUse", "AskUserQuestion|ExitPlanMode", "ask"), ("PermissionRequest", nil, "ask"),
        ("Notification", "permission_prompt|elicitation_dialog|agent_needs_input", "ask"), ("Elicitation", nil, "ask"), ("Stop", nil, "done"), ("StopFailure", nil, "fail"), ("SessionEnd", nil, "end"),
    ]

    static func adding(_ command: String, to settings: [String: Any]) -> [String: Any] {
        var out = removing(command, from: settings), hooks = out["hooks"] as? [String: Any] ?? [:]
        for moment in moments {
            var group: [String: Any] = ["hooks": [["type": "command", "command": "\(command) \(moment.means)", "async": true, "timeout": 10] as [String: Any]]]
            if let matcher = moment.matcher { group["matcher"] = matcher }
            hooks[moment.event] = (hooks[moment.event] as? [Any] ?? []) + [group]
        }
        out["hooks"] = hooks
        return out
    }

    /// Takes out Sill's own lines only. Everyone else's hooks stay as they were.
    static func removing(_ command: String, from settings: [String: Any]) -> [String: Any] {
        var out = settings
        guard var hooks = settings["hooks"] as? [String: Any] else { return out }
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let kept = groups.compactMap { group -> [String: Any]? in
                guard let list = group["hooks"] as? [[String: Any]] else { return group }
                let others = list.filter { !(($0["command"] as? String)?.hasPrefix(command) ?? false) }
                if others.count == list.count { return group }
                var group = group
                group["hooks"] = others
                return others.isEmpty ? nil : group
            }
            if kept.isEmpty, !groups.isEmpty { hooks.removeValue(forKey: event) } else { hooks[event] = kept }
        }
        if hooks.isEmpty { out.removeValue(forKey: "hooks") } else { out["hooks"] = hooks }
        return out
    }

    private static func settings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsFile.path) else { return [:] }
        guard let data = try? Data(contentsOf: settingsFile), let found = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Problem(text: "Claude Code’s settings file could not be read, so Sill left it alone")
        }
        return found
    }

    private static func write(_ settings: [String: Any]) throws {
        let files = FileManager.default, data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try files.createDirectory(at: settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        let rights = (try? files.attributesOfItem(atPath: settingsFile.path))?[.posixPermissions]
        // The file as it was before Sill first touched it.
        let copy = folder.appendingPathComponent("claude-settings-before-sill.json")
        if !files.fileExists(atPath: copy.path), files.fileExists(atPath: settingsFile.path) { try files.copyItem(at: settingsFile, to: copy) }
        try data.write(to: settingsFile, options: .atomic)
        if let rights { try? files.setAttributes([.posixPermissions: rights], ofItemAtPath: settingsFile.path) }
    }

    static var connected: Bool { Store.shared.dict("claude")["on"] as? Bool ?? false }

    static func connect(_ on: Bool) throws {
        var now = try settings()
        if on {
            try prepare()
            now = adding(command, to: now)
        } else {
            now = removing(command, from: now)
            if (now["statusLine"] as? [String: Any])?["command"] as? String == "\(command) status" { now.removeValue(forKey: "statusLine") }
            sessions = [:]
            App.shared.island?.glow("claude", nil)
        }
        try write(now)
        save(on ? ["on": true] : ["on": false, "line": false])
        sync()
    }

    /// The terminal is the only place that hands out the limits, and only to its status line.
    static func line(_ on: Bool) throws {
        var now = try settings()
        let own = "\(command) status", there = (now["statusLine"] as? [String: Any])?["command"] as? String
        if on {
            guard there == nil || there == own else { throw Problem(text: "Claude Code already has a status line, so Sill left it alone") }
            try prepare()
            now["statusLine"] = ["type": "command", "command": own]
        } else if there == own { now.removeValue(forKey: "statusLine") }
        try write(now)
        save(["line": on])
    }

    private static func save(_ changes: [String: Any]) { App.shared.change(["claude": Store.shared.dict("claude").merging(changes) { $1 }]) }

    // MARK: Listening

    /// Hands over what Claude Code says and leaves. With Sill closed it does nothing at all.
    static func listener(inbox: String) -> String {
        """
        #!/bin/sh
        # Made by Sill. Tells it when Claude Code starts, finishes or needs an answer.
        inbox=\(quoted(inbox))
        [ -n "$SILL_TEST" ] || /usr/bin/pgrep -qx Sill || exit 0
        umask 077
        case "$1" in
          tool) [ -e "$inbox/asking" ] || exit 0 ;;
          ask) : > "$inbox/asking" ;;
        esac
        { printf '%s\\n' "$__CFBundleIdentifier"; /bin/cat; } > "$inbox/$$.part" && /bin/mv "$inbox/$$.part" "$inbox/$$.$1"
        exit 0

        """
    }

    static func prepare() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try listener(inbox: folder.path).write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    }

    static func sync() {
        timer?.invalidate()
        timer = nil
        guard connected else { tell(); return }
        // Whatever arrived while Sill was closed is old news.
        for file in waiting() { try? FileManager.default.removeItem(at: file) }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("asking"))
        try? prepare()
        let timer = Timer(timeInterval: 0.6, repeats: true) { _ in MainActor.assumeIsolated { read() } }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        read()
        tell()
    }

    private static let kinds: Set<String> = ["prompt", "tool", "ask", "done", "fail", "end", "status", "part"]
    private static func waiting() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []).filter { kinds.contains($0.pathExtension) }
    }
    private static func date(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }

    static func read() {
        var news = false
        for (file, _) in waiting().filter({ $0.pathExtension != "part" }).map({ ($0, date($0)) }).sorted(by: { $0.1 < $1.1 }) {
            let data = try? Data(contentsOf: file)
            try? FileManager.default.removeItem(at: file)
            guard let data, let cut = data.firstIndex(of: 10), let said = (try? JSONSerialization.jsonObject(with: data[(cut + 1)...])) as? [String: Any] else { continue }
            heard(file.pathExtension, said, host: String(decoding: data[..<cut], as: UTF8.self))
            news = true
        }
        var fresh = usageFile
        fresh.removeAllCachedResourceValues()
        let at = date(fresh)
        if at != usageAt, at != .distantPast {
            usageAt = at
            if let data = try? Data(contentsOf: usageFile), let said = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { usage = said; news = true }
        }
        if news { tell() }
    }

    /// What a session is doing after hearing something, or nil when it is over.
    static func next(_ now: String, _ means: String) -> String? {
        switch means {
        case "prompt": return "working"
        case "tool": return now == "asking" ? "working" : now.isEmpty ? "working" : now
        case "ask": return "asking"
        case "done": return "done"
        case "fail": return "stopped"
        case "end": return nil
        default: return now
        }
    }

    private static func heard(_ means: String, _ said: [String: Any], host: String) {
        guard let id = said["session_id"] as? String else { return }
        if means == "status" {
            if let limits = said["rate_limits"] as? [String: Any], !limits.isEmpty, let data = try? JSONSerialization.data(withJSONObject: limits) { try? data.write(to: usageFile, options: .atomic) }
            guard var session = sessions[id], let room = said["context_window"] as? [String: Any] else { return }
            session.tokens = room["total_input_tokens"] as? Int ?? session.tokens
            session.size = room["context_window_size"] as? Int ?? session.size
            sessions[id] = session
            return
        }
        var session = sessions[id] ?? Session()
        let before = session.state
        guard let state = next(before, means) else { sessions.removeValue(forKey: id); light(); return }
        session.state = state
        if state != before { session.since = Date() }
        if let place = said["cwd"] as? String { session.project = (place as NSString).lastPathComponent }
        if !host.isEmpty { session.host = host }
        if let path = said["transcript_path"] as? String { session.transcript = (path as NSString).expandingTildeInPath }
        if let size = (said["context_window"] as? [String: Any])?["context_window_size"] as? Int { session.size = size }
        if let count = tokens(in: session.transcript) { session.tokens = count }
        sessions[id] = session
        // Old sessions that never said goodbye.
        sessions = sessions.filter { Date().timeIntervalSince($0.value.since) < 86400 }
        light()
        guard state != before || means == "done", state != "working", Store.shared.dict("claude")["words"] as? Bool ?? true else { return }
        let name = session.project.isEmpty ? "" : " in \(session.project)"
        let limit = said["error"] as? String == "rate_limit"
        App.shared.island?.notice("claude", state == "done" ? "Claude is done\(name)" : state == "asking" ? "Claude needs you\(name)" : limit ? "Claude reached a limit" : "Claude stopped\(name)")
    }

    /// How full the conversation is: the size of what the last reply had to read.
    static func tokens(in path: String) -> Int? {
        guard path.hasSuffix(".jsonl"), let file = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? file.close() }
        let end = (try? file.seekToEnd()) ?? 0
        try? file.seek(toOffset: end > 400_000 ? end - 400_000 : 0)
        guard let data = try? file.readToEnd() else { return nil }
        return tokens(lines: String(decoding: data, as: UTF8.self))
    }

    static func tokens(lines: String) -> Int? {
        for line in lines.split(separator: "\n").reversed() where line.contains("\"usage\"") {
            guard let entry = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], entry["type"] as? String == "assistant", !(entry["isSidechain"] as? Bool ?? false),
                  let used = (entry["message"] as? [String: Any])?["usage"] as? [String: Any] else { continue }
            let sum = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + (used[$1] as? Int ?? 0) }
            if sum > 0 { return sum }
        }
        return nil
    }

    // MARK: Showing it

    private static func color(_ key: String, _ standard: String) -> String? {
        let choices = Store.shared.dict("claude")
        return choices["\(key)Glow"] as? Bool ?? true ? choices["\(key)Color"] as? String ?? standard : nil
    }

    private static func light() {
        let states = sessions.values.map { $0.state }
        if !states.contains("asking") { try? FileManager.default.removeItem(at: folder.appendingPathComponent("asking")) }
        let wanted = states.contains("asking") || states.contains("stopped") ? color("ask", "#ff9f0a") : states.contains("done") ? color("done", "#30d158") : nil
        App.shared.island?.glow("claude", wanted, rank: 2)
        // Someone who is already looking at Claude needs no lasting reminder. A question stays until it is answered.
        let brief = Store.shared.dict("claude")["stay"] as? String == "brief" || isFront
        if wanted != nil, brief, !states.contains("asking") { DispatchQueue.main.asyncAfter(deadline: .now() + 6) { seen() } }
    }

    private static var isFront: Bool { sessions.values.contains { !$0.host.isEmpty && $0.host == Tiler.lastApp?.bundleIdentifier } }

    /// Finished work has been noticed, so its glow can go. Questions keep theirs.
    static func seen() {
        var changed = false
        for (id, session) in sessions where ["done", "stopped"].contains(session.state) { sessions[id]?.state = "idle"; changed = true }
        if changed { light(); tell() }
    }

    static func appChanged(to app: NSRunningApplication) {
        if sessions.values.contains(where: { $0.host == app.bundleIdentifier }) { seen() }
    }

    /// Brings back the app where Claude Code is running.
    static func open() throws {
        let host = sessions.values.sorted { $0.since > $1.since }.first { !$0.host.isEmpty }?.host ?? "com.anthropic.claudefordesktop"
        guard let place = NSWorkspace.shared.urlForApplication(withBundleIdentifier: host) ?? place else { throw Problem(text: "Claude is not on this Mac") }
        NSWorkspace.shared.open(place)
    }

    static var place: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") }

    static func snapshot() -> [String: Any] {
        ["sessions": sessions.map { id, s in ["id": id, "project": s.project, "state": s.state, "since": s.since.timeIntervalSince1970 * 1000, "tokens": s.tokens, "size": s.size] as [String: Any] }
            .sorted { ($0["since"] as? Double ?? 0) > ($1["since"] as? Double ?? 0) },
         "usage": usage, "usageAt": usageAt == .distantPast ? 0 : usageAt.timeIntervalSince1970 * 1000, "path": place?.path ?? "", "usageFile": (usageFile.path as NSString).abbreviatingWithTildeInPath]
    }

    static func tell() { App.shared.broadcast("claude", snapshot()) }
}
