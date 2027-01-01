// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

private let clock: ISO8601DateFormatter = {
    let clock = ISO8601DateFormatter()
    clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return clock
}()

/// What a session's file says it is doing.
struct ClaudeReading: Equatable { var state = "", project = "", host = "", wants = "", tokens = 0, at = Date.distantPast }

/// The Claude app does not always run hooks. Claude Code also keeps a file for each session, and its last lines say the same.
@MainActor
enum ClaudeFiles {
    private static var files: [String: (path: String, date: Date, reading: ClaudeReading)] = [:]
    private(set) static var first = true
    /// Newer versions write down when a tool really starts. Only then does a quiet tool mean that Claude waits for permission.
    private static var marksStarts = false
    private static var projects: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects", isDirectory: true) }

    static func reset() {
        files = [:]
        first = true
    }

    /// Reads the end of a session's file, newest line first.
    static func glean(_ lines: String, now: Date = Date(), marksStarts: Bool = true) -> ClaudeReading? {
        var out = ClaudeReading(), started = false, settled = false
        for line in lines.split(separator: "\n").reversed() {
            if !settled, line.contains("\"call-started\"") { started = true; continue }
            guard line.contains("\"type\":\"user\"") || line.contains("\"type\":\"assistant\""),
                  let entry = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let kind = entry["type"] as? String, kind == "user" || kind == "assistant",
                  !(entry["isSidechain"] as? Bool ?? false), !(entry["isMeta"] as? Bool ?? false),
                  let message = entry["message"] as? [String: Any] else { continue }
            let parts = message["content"] as? [[String: Any]] ?? []
            if !settled {
                settled = true
                out.at = (entry["timestamp"] as? String).flatMap { clock.date(from: $0) } ?? now
                out.project = ((entry["cwd"] as? String ?? "") as NSString).lastPathComponent
                if (entry["entrypoint"] as? String)?.contains("desktop") == true { out.host = "com.anthropic.claudefordesktop" }
                if kind == "user" {
                    let words = message["content"] as? String ?? parts.compactMap { $0["text"] as? String }.joined()
                    out.state = words.contains("[Request interrupted by user") ? "idle" : "working"
                } else if entry["isApiErrorMessage"] as? Bool ?? false {
                    out.state = "stopped"
                } else if let use = parts.last(where: { $0["type"] as? String == "tool_use" }) {
                    let tool = use["name"] as? String ?? "", question = ["AskUserQuestion", "ExitPlanMode"].contains(tool)
                    out.state = question || (marksStarts && !started && now.timeIntervalSince(out.at) > 6) ? "asking" : "working"
                    if out.state == "asking" { out.wants = tool == "ExitPlanMode" ? "Its plan is ready" : question ? "It has a question" : "It wants to use \(tool)" }
                } else {
                    out.state = ["end_turn", "stop_sequence", "max_tokens", "refusal"].contains(message["stop_reason"] as? String ?? "") ? "done" : "working"
                }
            }
            if kind == "assistant", let used = message["usage"] as? [String: Any] {
                out.tokens = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"].reduce(0) { $0 + (used[$1] as? Int ?? 0) }
                if out.tokens > 0 { break }
            }
        }
        return settled ? out : nil
    }

    static func tail(_ path: String, _ most: UInt64) -> String {
        guard let file = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? file.close() }
        let end = (try? file.seekToEnd()) ?? 0
        try? file.seek(toOffset: end > most ? end - most : 0)
        return String(decoding: (try? file.readToEnd()) ?? Data(), as: UTF8.self)
    }

    private static func date(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }

    /// Looks for sessions that changed. True when there is something new to show.
    static func look(all: Bool) -> Bool {
        let disk = FileManager.default, now = Date()
        if first || all {
            var found: [String: String] = [:]
            for place in (try? disk.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil)) ?? [] {
                for file in (try? disk.contentsOfDirectory(at: place, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
                where file.pathExtension == "jsonl" && now.timeIntervalSince(date(file)) < 43200 {
                    found[file.deletingPathExtension().lastPathComponent] = file.path
                }
            }
            files = files.filter { found[$0.key] != nil }
            for (id, path) in found where files[id] == nil { files[id] = (path, .distantPast, ClaudeReading()) }
        }
        var news = false
        for (id, file) in files {
            guard let at = (try? disk.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date else { continue }
            let quiet = now.timeIntervalSince(at)
            // A tool that waits for permission writes nothing more, so its file is looked at again as time passes.
            if at == file.date, !(file.reading.state == "working" && quiet < 30) {
                if file.reading.state == "working", quiet > 1800, Claude.forget(id) { news = true }
                continue
            }
            var text = tail(file.path, 150_000)
            if !marksStarts, text.contains("\"call-started\"") { marksStarts = true }
            var reading = glean(text, now: now, marksStarts: marksStarts)
            if reading == nil || (reading?.tokens == 0 && file.reading.tokens == 0) {
                text = tail(file.path, 1_500_000)
                reading = glean(text, now: now, marksStarts: marksStarts) ?? reading
            }
            files[id]?.date = at
            guard let reading, reading != file.reading else { continue }
            files[id]?.reading = reading
            if Claude.settle(id, reading, file.path, old: first) { news = true }
        }
        first = false
        return news
    }

    // MARK: Limits

    /// Finds the 5-hour and weekly numbers in whatever shape a status line or a mod saved them.
    /// A time as either seconds, milliseconds or words.
    nonisolated static func moment(_ value: Any?) -> Double? {
        if let at = (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap({ Double($0) }) { return at > 1e11 ? at / 1000 : at }
        guard let text = value as? String else { return nil }
        // Some clocks write more digits after the point than macOS reads.
        let short = text.replacingOccurrences(of: #"(\.\d{3})\d+"#, with: "$1", options: .regularExpression)
        return (clock.date(from: short) ?? ISO8601DateFormatter().date(from: short))?.timeIntervalSince1970
    }

    nonisolated static func limits(in value: Any, depth: Int = 0) -> [String: [String: Double]]? {
        guard depth < 6 else { return nil }
        if let list = value as? [Any] { return list.lazy.compactMap { limits(in: $0, depth: depth + 1) }.first }
        guard let map = value as? [String: Any] else { return nil }
        func plain(_ key: String) -> String { key.lowercased().filter { $0.isLetter || $0.isNumber } }
        func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap { Double($0) } }
        func read(_ value: Any?) -> [String: Double]? {
            guard let map = value as? [String: Any] else { return nil }
            var used: Double?, ends: Double?
            for (key, value) in map {
                let key = plain(key)
                if ["usedpercentage", "usedpercent", "percent", "percentage", "pct", "usedpct"].contains(key) { used = number(value) }
                if key == "utilization", let part = number(value) { used = part <= 1 ? (part * 1000).rounded() / 10 : part }
                if key.hasPrefix("reset") {
                    ends = moment(value)
                }
            }
            guard let used, used >= 0, used <= 1000 else { return nil }
            var out = ["used_percentage": used]
            if let ends, ends > 1e9 { out["resets_at"] = ends }
            return out
        }
        var out: [String: [String: Double]] = [:], sure = false
        for (key, value) in map {
            let name = plain(key)
            if ["fivehour", "fivehours", "5hour", "5h"].contains(name), let found = read(value) { out["five_hour"] = found; sure = true }
            if ["sevenday", "sevendays", "7day", "7d", "weekly", "week"].contains(name), let found = read(value) { out["seven_day"] = found }
        }
        // A lone "week" could be anything. Next to a 5-hour limit it is Claude's.
        if sure { return out }
        return map.values.lazy.compactMap { limits(in: $0, depth: depth + 1) }.first
    }

    /// Mods and plugins save what they know under Claude Code's plugin folder. Only the newest numbers are taken.
    static func findLimits(newerThan known: Date, then found: @escaping @MainActor (Date, Data) -> Void) {
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
        DispatchQueue.global(qos: .utility).async {
            var best: (at: Date, data: Data)?
            for place in ["plugins/data", "local-mods", "mods"] {
                guard let walk = FileManager.default.enumerator(at: home.appendingPathComponent(place), includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { continue }
                while let file = walk.nextObject() as? URL {
                    if walk.level > 6 || ["node_modules", ".git"].contains(file.lastPathComponent) { walk.skipDescendants(); continue }
                    guard file.pathExtension == "json", let facts = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                          let at = facts.contentModificationDate, at > known, at > best?.at ?? .distantPast, (facts.fileSize ?? 0) < 300_000,
                          let data = try? Data(contentsOf: file), let value = try? JSONSerialization.jsonObject(with: data), let numbers = limits(in: value),
                          let clean = try? JSONSerialization.data(withJSONObject: numbers) else { continue }
                    best = (at, clean)
                }
            }
            guard let best else { return }
            DispatchQueue.main.async { found(best.at, best.data) }
        }
    }
}
