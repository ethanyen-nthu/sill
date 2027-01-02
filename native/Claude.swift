// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Knows when Claude Code is working, waiting for an answer or done, through the hooks Claude Code offers for this.
/// Nothing is connected until someone presses Connect, and Disconnect takes every line out again.
@MainActor
enum Claude {
    struct Session {
        var project = "", state = "", since = Date(), host = "", tokens = 0, size = 0, transcript = ""
        /// When the last hook spoke. Newer lines in the session's own file count for more.
        var told = Date.distantPast
        /// What it is waiting for, when only the file says so.
        var wants = ""
    }
    /// A question from Claude Code that can be answered here. Claude shows the same question itself, and the first answer counts.
    struct Permit { var session = "", project = "", tool = "", detail = "", whole = true, input = NSDictionary(), since = Date() }
    private(set) static var permits: [String: Permit] = [:]
    private static var heardAt = Date.distantPast
    private static var byHook = false
    private static var ended: [String: Date] = [:]
    private static var beat = 0
    private(set) static var sessions: [String: Session] = [:]
    private static var usage: [String: Any] = [:]
    private static var usageAt = Date.distantPast
    private static var timer: Timer?
    private static var inbox: FolderWatch?

    static var folder: URL { Store.shared.folder.appendingPathComponent("claude", isDirectory: true) }
    private static var script: URL { folder.appendingPathComponent("listen.sh") }
    private static var usageFile: URL { folder.appendingPathComponent("usage.json") }
    private static var settingsFile: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json").resolvingSymlinksInPath() }
    private static var command: String { quoted(script.path) }
    static func quoted(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    // MARK: Connecting

    /// Which moments to hear about, and what each one means here.
    static let moments: [(event: String, matcher: String?, means: String)] = [
        ("UserPromptSubmit", nil, "prompt"), ("PostToolUse", nil, "tool"), ("PreToolUse", "AskUserQuestion|ExitPlanMode", "ask"), ("PermissionRequest", nil, "permit"),
        ("Notification", "permission_prompt|elicitation_dialog|agent_needs_input", "ask"), ("Elicitation", nil, "ask"), ("Stop", nil, "done"), ("StopFailure", nil, "fail"), ("SessionEnd", nil, "end"),
    ]

    static func adding(_ command: String, to settings: [String: Any]) -> [String: Any] {
        var out = removing(command, from: settings), hooks = out["hooks"] as? [String: Any] ?? [:]
        for moment in moments {
            // Only the permission question waits for an answer. Everything else runs beside Claude and never slows it down.
            let waits = moment.means == "permit"
            var line: [String: Any] = ["type": "command", "command": "\(command) \(moment.means)", "timeout": waits ? 600 : 10]
            if !waits { line["async"] = true }
            var group: [String: Any] = ["hooks": [line]]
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
            for id in permits.keys { drop(id) }
            App.shared.island?.glow("claude", nil)
            App.shared.island?.live("claude", nil)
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
        # Sill leaves its process number here while it is open.
        sill=0; read -r sill 2>/dev/null < "$inbox/open"
        [ "${sill:-0}" -gt 1 ] 2>/dev/null && kill -0 "$sill" 2>/dev/null || exit 0
        umask 077
        case "$1" in
          tool) [ -e "$inbox/asking" ] || exit 0 ;;
          ask|permit) : > "$inbox/asking" ;;
        esac
        [ "$1" = permit ] && : > "$inbox/$$.hold"
        { printf '%s\\n' "$__CFBundleIdentifier"; /bin/cat; } > "$inbox/$$.part" && /bin/mv "$inbox/$$.part" "$inbox/$$.$1"
        [ "$1" = permit ] || exit 0
        # Claude shows its own question meanwhile. Sill takes the .hold file away once that has been answered.
        count=0
        while [ -e "$inbox/$$.hold" ] && [ $count -lt 1900 ]; do
          if [ -e "$inbox/$$.answer" ]; then /bin/cat "$inbox/$$.answer"; exit 0; fi
          count=$((count + 1))
          kill -0 "$sill" 2>/dev/null || exit 0
          kill -0 $PPID 2>/dev/null || exit 0
          /bin/sleep 0.3
        done
        exit 0

        """
    }

    static func prepare() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try listener(inbox: folder.path).write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        try "\(ProcessInfo.processInfo.processIdentifier)\n".write(to: folder.appendingPathComponent("open"), atomically: true, encoding: .utf8)
    }

    static func sync() {
        ClaudeUsage.sync(connected || ClaudeApp.wanted)
        timer?.invalidate()
        timer = nil
        inbox?.stop()
        inbox = nil
        guard connected else { tell(); return }
        // Whatever arrived while Sill was closed is old news.
        for file in waiting() { try? FileManager.default.removeItem(at: file) }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("asking"))
        sweep(olderThan: 0)
        try? prepare()
        // A newer Sill may listen to more. Only someone who already connected gets the new lines.
        if let now = try? settings() {
            let wanted = adding(command, to: now)
            if !NSDictionary(dictionary: wanted).isEqual(to: now) { try? write(wanted) }
        }
        ClaudeFiles.reset()
        // Hooks are heard the moment they arrive. The slower timer is for the sessions' own files.
        inbox = FolderWatch(folder) { read() }
        let timer = Timer(timeInterval: 2, repeats: true) { _ in MainActor.assumeIsolated { check() } }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        check()
        tell()
    }

    private static let kinds: Set<String> = ["prompt", "tool", "ask", "permit", "done", "fail", "end", "status", "part"]
    private static func waiting() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []).filter { kinds.contains($0.pathExtension) }
    }
    /// Answers and waiting marks nobody came back for.
    private static func sweep(olderThan age: Double) {
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where ["hold", "answer"].contains(file.pathExtension) && Date().timeIntervalSince(date(file)) >= age { try? FileManager.default.removeItem(at: file) }
    }
    private static func date(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }

    private static func check() {
        guard !Rest.on else { return }
        read()
        beat += 1
        if ClaudeFiles.look(all: beat % 5 == 1) { tell() }
        if beat % 45 == 2 {
            sweep(olderThan: 900)
            ClaudeFiles.findLimits(newerThan: usageAt) { at, data in
                guard connected, at > usageAt else { return }
                try? data.write(to: usageFile, options: .atomic)
                try? FileManager.default.setAttributes([.modificationDate: at], ofItemAtPath: usageFile.path)
            }
        }
    }

    static func read() {
        var news = false
        for (file, _) in waiting().filter({ $0.pathExtension != "part" }).map({ ($0, date($0)) }).sorted(by: { $0.1 < $1.1 }) {
            let data = try? Data(contentsOf: file)
            try? FileManager.default.removeItem(at: file)
            guard let data, let cut = data.firstIndex(of: 10), let said = (try? JSONSerialization.jsonObject(with: data[(cut + 1)...])) as? [String: Any] else { continue }
            if file.pathExtension == "permit" { asked(file.deletingPathExtension().lastPathComponent, said) }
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
        case "ask", "permit": return "asking"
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
        heardAt = Date()
        byHook = true
        switch means {
        case "tool": for (key, permit) in permits where permit.session == id && permit.tool == said["tool_name"] as? String && permit.input.isEqual(said["tool_input"]) { drop(key) }
        case "ask", "permit": break
        default: for (key, permit) in permits where permit.session == id { drop(key) }
        }
        guard let state = next(before, means) else { sessions.removeValue(forKey: id); ended[id] = Date(); light(); return }
        session.told = Date()
        session.wants = ""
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
        if state != before || means == "done" { announce(session, limit: said["error"] as? String == "rate_limit") }
    }

    static let sounds = ["Glass", "Ping", "Pop", "Purr", "Submarine", "Tink"]
    private static var said = (state: "", host: "", at: Date.distantPast)

    private static func announce(_ session: Session, limit: Bool = false) {
        let state = session.state
        guard ["asking", "done", "stopped"].contains(state) else { return }
        // A session in the Claude app can be noticed in two ways. Once is enough.
        if said.state == state, said.host == session.host, Date().timeIntervalSince(said.at) < 4 { return }
        said = (state, session.host, Date())
        if let sound = Store.shared.dict("claude")["sound"] as? String, Claude.sounds.contains(sound) { NSSound(named: sound)?.play() }
        guard Store.shared.dict("claude")["words"] as? Bool ?? true else { return }
        let name = session.project.isEmpty ? "" : " in \(session.project)"
        App.shared.island?.notice("claude", state == "done" ? "Claude is done\(name)" : state == "asking" ? "Claude needs you\(name)" : limit ? "Claude reached a limit" : "Claude stopped\(name)")
    }

    /// Takes in what a session's own file says. True when something changed.
    static func settle(_ id: String, _ reading: ClaudeReading, _ path: String, old: Bool) -> Bool {
        if let over = ended[id] {
            if reading.at <= over.addingTimeInterval(2) { return false }
            ended.removeValue(forKey: id)
        }
        var session = sessions[id] ?? Session()
        let before = session.state
        // Sessions from before Sill opened are listed, not announced.
        let past = old || (before.isEmpty && Date().timeIntervalSince(reading.at) > 60)
        session.transcript = path
        if reading.tokens > 0 { session.tokens = reading.tokens }
        if !reading.project.isEmpty { session.project = reading.project }
        if session.host.isEmpty { session.host = reading.host }
        // What a hook said a moment ago is fresher than the file, and a finished turn is told once.
        if reading.at > session.told.addingTimeInterval(1), !(before == "idle" && reading.state == "done" && reading.at <= session.since) {
            session.state = past && (["done", "stopped"].contains(reading.state) || Date().timeIntervalSince(reading.at) > 1800) ? "idle" : reading.state
            session.wants = reading.wants
            if session.state != before { session.since = reading.at }
            if reading.state != "asking" { for (key, permit) in permits where permit.session == id { drop(key) } }
        }
        heardAt = max(heardAt, reading.at)
        sessions[id] = session
        if session.state != before {
            light()
            if !past { announce(session) }
        }
        return true
    }

    /// Nothing written for half an hour: it is not working any more.
    static func forget(_ id: String) -> Bool {
        guard sessions[id]?.state == "working" else { return false }
        sessions[id]?.state = "idle"
        return true
    }

    // MARK: Answering

    private static func asked(_ id: String, _ said: [String: Any]) {
        guard Store.shared.dict("claude")["answer"] as? Bool ?? true, let session = said["session_id"] as? String, let tool = said["tool_name"] as? String else { drop(id); return }
        let input = said["tool_input"] as? [String: Any] ?? [:], (detail, whole) = describe(tool, input)
        permits[id] = Permit(session: session, project: ((said["cwd"] as? String ?? "") as NSString).lastPathComponent, tool: tool, detail: detail, whole: whole, input: input as NSDictionary)
    }

    /// Everything Claude wants to do, word for word. Nothing is left out without saying so, and then it cannot be allowed from here.
    static func describe(_ tool: String, _ input: [String: Any], room: Int = 6000) -> (String, Bool) {
        var text = ""
        if tool == "Bash", input.keys.allSatisfy({ ["command", "description", "timeout"].contains($0) }) { text = input["command"] as? String ?? "" }
        if text.isEmpty {
            let keys = input.keys.sorted { ($0.contains("path") ? 0 : 1, $0) < ($1.contains("path") ? 0 : 1, $1) }
            text = keys.map { key in
                if let words = input[key] as? String { return "\(key): \(words)" }
                let value = input[key] ?? "", data = JSONSerialization.isValidJSONObject(value) ? try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]) : nil
                return "\(key): " + (data.map { String(decoding: $0, as: UTF8.self) } ?? "\(value)")
            }.joined(separator: "\n")
        }
        return text.count <= room ? (text, true) : (String(text.prefix(room)), false)
    }

    static func reply(_ allow: Bool) -> String {
        let decision: [String: Any] = allow ? ["behavior": "allow"] : ["behavior": "deny", "message": "The user said no from Sill."]
        let data = try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision] as [String: Any]], options: .sortedKeys)
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    static func answer(_ id: String, _ allow: Bool) throws {
        let gone = Problem(text: "Claude is no longer asking that")
        guard let permit = permits[id], permit.whole || !allow else { throw gone }
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("\(id).hold").path) else { drop(id); tell(); throw gone }
        let part = folder.appendingPathComponent("\(id).part")
        try reply(allow).write(to: part, atomically: false, encoding: .utf8)
        try FileManager.default.moveItem(at: part, to: folder.appendingPathComponent("\(id).answer"))
        permits.removeValue(forKey: id)
        if !permits.values.contains(where: { $0.session == permit.session }) {
            sessions[permit.session]?.state = "working"
            sessions[permit.session]?.told = Date()
            sessions[permit.session]?.since = Date()
        }
        light()
        tell()
        // The script has read it long before then.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            for kind in ["hold", "answer"] { try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(id).\(kind)")) }
        }
    }

    /// Answered somewhere else, or over. The waiting script then ends without a word.
    private static func drop(_ id: String) {
        permits.removeValue(forKey: id)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(id).hold"))
    }

    // MARK: Context

    /// How full the conversation is: the size of what the last reply had to read.
    static func tokens(in path: String) -> Int? {
        path.hasSuffix(".jsonl") ? tokens(lines: ClaudeFiles.tail(path, 400_000)) : nil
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

    /// Limits that Claude Code has just handed over.
    static func limits(_ numbers: [String: [String: Double]]) {
        usage = numbers
        usageAt = Date()
        tell()
        App.shared.island?.liveChanged()
    }

    /// The 5-hour limit in a few letters, for beside the notch.
    static var used: String {
        guard let five = usage["five_hour"] as? [String: Any] ?? (usage["five_hour"] as? [String: Double]), let part = (five["used_percentage"] as? NSNumber)?.doubleValue else { return "" }
        if let ends = (five["resets_at"] as? NSNumber)?.doubleValue, ends < Date().timeIntervalSince1970 { return "" }
        return "\(Int(part.rounded()))%"
    }

    static func settingsChanged() { light() }

    // MARK: Showing it

    private static func color(_ key: String, _ standard: String) -> String? {
        let choices = Store.shared.dict("claude")
        return choices["\(key)Glow"] as? Bool ?? true ? choices["\(key)Color"] as? String ?? standard : nil
    }

    /// The end of a short glow. Something newly finished starts it again.
    private static var fading: DispatchWorkItem?, fadingFor = ""

    private static func light() {
        let states = sessions.values.map { $0.state }
        if !states.contains("asking") { try? FileManager.default.removeItem(at: folder.appendingPathComponent("asking")) }
        let wanted = states.contains("asking") || states.contains("stopped") ? color("ask", "#ff9f0a") : states.contains("done") ? color("done", "#30d158") : nil
        App.shared.island?.glow("claude", wanted, rank: 2)
        let now = ["asking", "stopped", "done", "working"].first { states.contains($0) }
        App.shared.island?.live("claude", Store.shared.dict("claude")["beside"] as? Bool ?? true ? now : nil)
        // Someone who is already looking at Claude needs no lasting reminder. A question stays until it is answered.
        let brief = Store.shared.dict("claude")["stay"] as? String == "brief" || isFront
        let over = sessions.filter { ["done", "stopped"].contains($0.value.state) }.map { $0.key }.sorted().joined(separator: "\n")
        guard wanted != nil, brief, !states.contains("asking") else { fading?.cancel(); fading = nil; fadingFor = ""; return }
        // What other sessions do meanwhile neither shortens nor stretches it.
        guard over != fadingFor || fading == nil else { return }
        fading?.cancel()
        let fade = DispatchWorkItem { fading = nil; fadingFor = ""; seen() }
        fading = fade
        fadingFor = over
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: fade)
    }

    private static var isFront: Bool { sessions.values.contains { !$0.host.isEmpty && $0.host == Tiler.lastApp?.bundleIdentifier } }

    /// Finished work has been noticed, so its glow can go. Questions keep theirs.
    static func seen() {
        var changed = false
        for (id, session) in sessions where ["done", "stopped"].contains(session.state) { sessions[id]?.state = "idle"; changed = true }
        if changed { light(); tell() }
    }

    /// News about an ordinary chat in the Claude app.
    static func chat(_ id: String, _ title: String, _ state: String) {
        var session = sessions[id] ?? Session()
        session.project = title
        session.host = ClaudeApp.bundle
        session.state = state
        session.wants = state == "asking" ? "It is waiting for your answer" : ""
        session.since = Date()
        session.told = Date()
        heardAt = Date()
        sessions[id] = session
        light()
        announce(session)
        tell()
        if state == "done" { ClaudeUsage.refresh() }
    }

    /// A chat that is no longer watched.
    static func leave(_ id: String) { sessions.removeValue(forKey: id); light(); tell() }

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
        ["sessions": sessions.map { id, s in ["id": id, "project": s.project, "state": s.state, "since": s.since.timeIntervalSince1970 * 1000, "tokens": s.tokens, "size": s.size, "wants": s.wants] as [String: Any] }
            .sorted { ($0["since"] as? Double ?? 0) > ($1["since"] as? Double ?? 0) },
         "asks": permits.sorted { $0.value.since < $1.value.since }.map { id, p in ["id": id, "session": p.session, "project": p.project, "tool": p.tool, "detail": p.detail, "whole": p.whole] as [String: Any] },
         "appStatus": ClaudeApp.status, "heard": heardAt == .distantPast ? 0 : heardAt.timeIntervalSince1970 * 1000, "byHook": byHook,
         "usage": usage, "usageProblem": ClaudeUsage.problem, "usageAt": usageAt == .distantPast ? 0 : usageAt.timeIntervalSince1970 * 1000, "path": place?.path ?? "", "usageFile": (usageFile.path as NSString).abbreviatingWithTildeInPath]
    }

    static func tell() { App.shared.broadcast("claude", snapshot()) }
}
