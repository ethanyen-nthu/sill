// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// The volume and brightness keys, shown in the notch instead of Apple's own pop-up. Needs the Accessibility permission.
/// Whatever Sill cannot set itself is left to macOS, pop-up included.
@MainActor
enum MediaKeys {
    enum Kind: Int { case up = 0, down = 1, brighter = 2, darker = 3, mute = 7 }
    private static var tap: CFMachPort?
    private static var before = 0.5

    static var wanted: Bool { Island.on && Store.shared.dict("island")["keys"] as? Bool ?? true }
    static var running: Bool { tap != nil }

    static func sync() {
        guard wanted, Tiler.allowed else {
            if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
            tap = nil
            return
        }
        guard tap == nil else { return }
        // 14 is the kind of event that keyboards send for these keys.
        guard let made = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(1 << 14), callback: { _, type, event, _ in
            let keep = MainActor.assumeIsolated { MediaKeys.heard(type, event) }
            return keep ? Unmanaged.passUnretained(event) : nil
        }, userInfo: nil) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, made, 0), .commonModes)
        CGEvent.tapEnable(tap: made, enable: true)
        tap = made
    }

    /// What is packed into such an event: which key, and whether it went down.
    static func unpack(_ data: Int) -> (Kind, Bool)? { Kind(rawValue: (data & 0xFFFF_0000) >> 16).map { ($0, (data & 0xFF00) >> 8 == 0x0A) } }

    /// One press is a sixteenth, or a quarter of that with ⇧⌥, as on every Mac.
    static func step(_ now: Double, up: Bool, fine: Bool) -> Double {
        let part = fine ? 64.0 : 16.0, next = up ? (now * part + 0.01).rounded(.down) + 1 : (now * part - 0.01).rounded(.up) - 1
        return min(max(next / part, 0), 1)
    }

    /// False when Sill took care of the key and macOS should not.
    private static func heard(_ type: CGEventType, _ event: CGEvent) -> Bool {
        // macOS turns a tap off when it was slow once.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let tap { CGEvent.tapEnable(tap: tap, enable: true) }; return true }
        guard let press = NSEvent(cgEvent: event), press.type == .systemDefined, press.subtype.rawValue == 8, let (kind, down) = unpack(press.data1) else { return true }
        let fine = press.modifierFlags.contains([.shift, .option])
        // ⌥ alone opens System Settings.
        if press.modifierFlags.contains(.option), !fine { return true }
        switch kind {
        case .up, .down, .mute:
            guard let now = Volume.read() else { return true }
            guard down else { return false }
            var next = 0.0
            if kind == .mute { if now > 0 { before = now } else { next = before } } else { next = step(now, up: kind == .up, fine: fine) }
            Volume.set(next)
            App.shared.island?.meter("volume", next)
        case .brighter, .darker:
            guard let now = Brightness.read() else { return true }
            guard down else { return false }
            let next = step(now, up: kind == .brighter, fine: fine)
            Brightness.set(next)
            App.shared.island?.meter("brightness", next)
        }
        return false
    }
}

/// The built-in display's brightness. macOS has no public way to set it, so without this one the keys stay with macOS.
@MainActor
enum Brightness {
    private typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (UInt32, Float) -> Int32
    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let get = library.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Get.self) }
    private static let put = library.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: Set.self) }
    private static var display: UInt32? {
        NSScreen.screens.lazy.compactMap { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }.first { CGDisplayIsBuiltin($0) != 0 }
    }

    static func read() -> Double? {
        guard let get, put != nil, let display else { return nil }
        var value: Float = 0
        return get(display, &value) == 0 && value >= 0 && value <= 1 ? Double(value) : nil
    }

    static func set(_ level: Double) { if let put, let display { _ = put(display, Float(min(max(level, 0), 1))) } }
}
