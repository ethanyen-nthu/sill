// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// What Spotify or Music is playing. Asked only while the gadget is on and the player is already open,
/// so nothing is launched and macOS asks for permission only when it is needed.
@MainActor
enum NowPlaying {
    private static var latest: [String: Any] = [:]
    private static var lastAsked = Date.distantPast
    private static var busy = false
    private static var artKey = ""
    private static var art = ""

    private static var player: String? {
        let open = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        if open.contains("com.spotify.client") { return "Spotify" }
        return open.contains("com.apple.Music") ? "Music" : nil
    }

    /// Answers at once with the last known track and looks up a newer one for next time.
    static func read() -> [String: Any] {
        guard let player else { latest = [:]; return latest }
        guard !busy, Date().timeIntervalSince(lastAsked) > 1.5 else { return latest }
        busy = true
        lastAsked = Date()
        let picture = player == "Spotify" ? "artwork url of current track" : "\"\""
        let script = """
        tell application "\(player)"
          if player state is stopped then return ""
          set gap to character id 31
          return (name of current track) & gap & (artist of current track) & gap & (player state as string) & gap & \(picture)
        end tell
        """
        ask(script) { text in
            busy = false
            let parts = text.components(separatedBy: "\u{1F}")
            guard parts.count == 4 else { latest = [:]; return }
            let key = parts[0] + "\u{1F}" + parts[1]
            if player == "Spotify" { art = parts[3].trimmingCharacters(in: .whitespacesAndNewlines) }
            else if key != artKey { art = ""; readMusicArt() }
            artKey = key
            latest = ["title": parts[0], "artist": parts[1], "playing": parts[2] == "playing", "art": art]
        }
        return latest
    }

    /// The next look asks again, however soon it is.
    static func refresh() { lastAsked = .distantPast; _ = read() }

    static func press(_ action: String) {
        let commands = ["playpause": "playpause", "next": "next track", "previous": "previous track"]
        guard let player, let command = commands[action] else { return }
        lastAsked = .distantPast
        ask("tell application \"\(player)\" to \(command)") { _ in }
    }

    private static func readMusicArt() {
        let file = Store.shared.folder.appendingPathComponent("artwork").path
        let script = """
        tell application "Music" to set picture to raw data of artwork 1 of current track
        set place to open for access (POSIX file "\(file)") with write permission
        set eof place to 0
        write picture to place
        close access place
        return "ok"
        """
        ask(script) { text in
            guard text.hasPrefix("ok"), let image = NSImage(contentsOfFile: file),
                  let data = Pictures.encode(image, width: 300, height: 300, type: .jpeg) else { return }
            art = "data:image/jpeg;base64," + data.base64EncodedString()
        }
    }

    private static func ask(_ script: String, then done: @escaping @MainActor (String) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            var text = ""
            if (try? process.run()) != nil {
                text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                process.waitUntilExit()
            }
            let answer = text.hasSuffix("\n") ? String(text.dropLast()) : text
            DispatchQueue.main.async { done(answer) }
        }
    }
}
