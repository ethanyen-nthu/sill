// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// One timer for everything that follows the pointer. It is quick while the pointer moves and nearly stops when it rests.
@MainActor
enum Pointer {
    private static var watchers: [String: () -> Void] = [:]
    /// Whoever has something open under the pointer keeps it quick.
    private static var eager: Set<String> = []
    private static var timer: Timer?
    private static var last = NSPoint.zero
    private static var moved = Date.distantPast
    static let quick = 0.08, slow = 0.32

    static func follow(_ id: String, _ work: @escaping () -> Void) {
        watchers[id] = work
        if timer == nil { next(after: quick) }
    }

    static func leave(_ id: String) {
        watchers.removeValue(forKey: id)
        eager.remove(id)
        if watchers.isEmpty { timer?.invalidate(); timer = nil }
    }

    static func hurry(_ id: String, _ on: Bool) {
        if on { eager.insert(id); if timer != nil { next(after: quick) } } else { eager.remove(id) }
    }

    static func pause(sinceMove: Double, eager: Bool) -> Double { eager || sinceMove < 2 ? quick : slow }

    private static func next(after pause: Double) {
        timer?.invalidate()
        let timer = Timer(timeInterval: pause, repeats: false) { _ in MainActor.assumeIsolated { tick() } }
        timer.tolerance = pause / 3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func tick() {
        let now = NSEvent.mouseLocation
        if now != last { last = now; moved = Date() }
        for work in Array(watchers.values) { work() }
        if watchers.isEmpty { timer = nil } else { next(after: pause(sinceMove: Date().timeIntervalSince(moved), eager: !eager.isEmpty)) }
    }
}

/// Tells when something is put into a folder, instead of looking again and again.
@MainActor
final class FolderWatch {
    private var source: DispatchSourceFileSystemObject?

    init?(_ folder: URL, _ work: @escaping @MainActor () -> Void) {
        let handle = open(folder.path, O_EVTONLY)
        guard handle >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: handle, eventMask: .write, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { work() } }
        source.setCancelHandler { close(handle) }
        source.resume()
        self.source = source
    }

    func stop() { source?.cancel(); source = nil }
}
