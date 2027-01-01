// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// The 5-hour and weekly limits, asked from Claude Code itself. It answers from your account without starting a chat, so this uses none of them.
/// Sill never sees your sign-in: Claude Code uses its own.
@MainActor
enum ClaudeUsage {
    /// Why there are no numbers, in plain words.
    private(set) static var problem = ""
    private static var asked = Date.distantPast
    private static var busy = false
    private static var timer: Timer?

    static func sync(_ wanted: Bool) {
        timer?.invalidate()
        timer = nil
        guard wanted else { return }
        let timer = Timer(timeInterval: 300, repeats: true) { _ in MainActor.assumeIsolated { refresh() } }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    static func refresh(after seconds: Double = 120) {
        guard timer != nil, !busy, Date().timeIntervalSince(asked) > seconds else { return }
        busy = true
        asked = Date()
        let folder = Claude.folder
        DispatchQueue.global(qos: .utility).async {
            let found = ask(in: folder)
            DispatchQueue.main.async {
                busy = false
                problem = found.problem
                if let numbers = found.numbers { Claude.limits(numbers) } else { Claude.tell() }
            }
        }
    }

    nonisolated static func places(home: String) -> [String] {
        let files = FileManager.default
        func newest(_ folder: String, _ rest: String) -> [String] {
            ((try? files.contentsOfDirectory(atPath: folder)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(folder)/\($0)/\(rest)" }
        }
        return ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.npm-global/bin/claude", "\(home)/.bun/bin/claude", "\(home)/.volta/bin/claude"]
            + newest("\(home)/.nvm/versions/node", "bin/claude")
            + newest("\(home)/Library/Application Support/Claude/claude-code", "claude.app/Contents/MacOS/claude") + newest("\(home)/Library/Application Support/Claude/claude-code", "claude")
    }

    nonisolated private static func ask(in folder: URL) -> (numbers: [String: [String: Double]]?, problem: String) {
        let home = NSHomeDirectory()
        guard let claude = places(home: home).first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return (nil, "Needs Claude Code on this Mac") }
        let task = Process(), into = Pipe(), from = Pipe()
        task.executableURL = URL(fileURLWithPath: claude)
        // No hooks, tools or saved session: only the question.
        task.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--no-session-persistence", "--setting-sources", "", "--strict-mcp-config"]
        var world = ProcessInfo.processInfo.environment
        world["PATH"] = [(claude as NSString).deletingLastPathComponent, "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")
        task.environment = world
        task.currentDirectoryURL = folder
        task.standardInput = into
        task.standardOutput = from
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return (nil, "Claude Code did not start") }
        let late = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 40, execute: late)
        try? into.fileHandleForWriting.write(contentsOf: Data(#"{"type":"control_request","request_id":"sill","request":{"subtype":"get_usage","skip_behaviors":true}}"#.utf8) + [10])
        var text = Data(), answer: [String: Any]?
        while answer == nil {
            let more = from.fileHandleForReading.availableData
            if more.isEmpty { break }
            text.append(more)
            while let end = text.firstIndex(of: 10) {
                let line = text[text.startIndex..<end]
                text = Data(text[(end + 1)...])
                if let found = reply(Data(line)) { answer = found }
            }
        }
        try? into.fileHandleForWriting.close()
        late.cancel()
        if task.isRunning { task.terminate() }
        guard let answer else { return (nil, "Claude Code is too old to say, or did not answer") }
        guard let numbers = numbers(answer) else { return (nil, answer["rate_limits_available"] as? Bool ?? false ? "No limits yet" : "Sign in to Claude Code with your plan") }
        return (numbers, "")
    }

    nonisolated static func reply(_ line: Data) -> [String: Any]? {
        guard let said = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], said["type"] as? String == "control_response", let outer = said["response"] as? [String: Any], outer["request_id"] as? String == "sill" else { return nil }
        return outer["response"] as? [String: Any] ?? [:]
    }

    /// Here "utilization" always runs from 0 to 100.
    nonisolated static func numbers(_ answer: [String: Any]) -> [String: [String: Double]]? {
        guard let limits = answer["rate_limits"] as? [String: Any] else { return nil }
        var out: [String: [String: Double]] = [:]
        for name in ["five_hour", "seven_day"] {
            guard let one = limits[name] as? [String: Any], let used = (one["utilization"] ?? one["used_percentage"]) as? NSNumber else { continue }
            out[name] = ["used_percentage": used.doubleValue]
            if let at = ClaudeFiles.moment(one["resets_at"]) { out[name]?["resets_at"] = at }
        }
        return out.isEmpty ? nil : out
    }
}
