// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// macOS does not show an ordinary app's windows over another app's full screen, and Sill is an ordinary app while its main window is open.
/// A layer of its own, above all Spaces, holds the island, the side panel and the like, so they are there wherever you are.
@MainActor
enum Above {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, UnsafeRawPointer?) -> UInt64
    private typealias Level = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, UnsafeRawPointer) -> Int32
    private typealias Move = @convention(c) (Int32, UnsafeRawPointer, UnsafeRawPointer) -> Int32
    private typealias Active = @convention(c) (Int32) -> UInt64
    private typealias Kind = @convention(c) (Int32, UInt64) -> Int32
    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func find<T>(_ name: String, _ kind: T.Type) -> T? { library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: kind) } }
    private static let connection = find("SLSMainConnectionID", Connection.self)?() ?? 0
    private static let add = find("SLSAddWindowsToSpaces", Move.self), remove = find("SLSRemoveWindowsFromSpaces", Move.self)

    /// A list with one number in it, the way these functions want it.
    private static func list(_ number: UInt64, _ use: (UnsafeRawPointer) -> Void) {
        let list = NSArray(array: [NSNumber(value: number)])
        withExtendedLifetime(list) { use(UnsafeRawPointer(Unmanaged.passUnretained(list).toOpaque())) }
    }

    /// Above every desktop and full-screen app, and well below the lock screen.
    private static let space: UInt64 = {
        guard connection != 0, add != nil, remove != nil, let create = find("SLSSpaceCreate", Create.self), let level = find("SLSSpaceSetAbsoluteLevel", Level.self), let show = find("SLSShowSpaces", Show.self) else { return 0 }
        let space = create(connection, 1, nil)
        guard space != 0 else { return 0 }
        _ = level(connection, space, 50)
        list(space) { _ = show(connection, $0) }
        return space
    }()
    static var works: Bool { space != 0 }

    /// The Space in front, and whether it is a desktop and not an app in full screen. Nil where macOS does not say.
    static var front: (id: UInt64, desktop: Bool)? {
        guard connection != 0, let active = find("SLSGetActiveSpace", Active.self), let kind = find("SLSSpaceGetType", Kind.self) else { return nil }
        let id = active(connection)
        return id == 0 ? nil : (id, kind(connection, id) == 0)
    }

    static func lift(_ window: NSWindow) { move(window, add) }
    static func lower(_ window: NSWindow) { move(window, remove) }
    private static func move(_ window: NSWindow, _ how: Move?) {
        guard let how, space != 0, window.windowNumber > 0 else { return }
        list(UInt64(window.windowNumber)) { windows in list(space) { _ = how(connection, windows, $0) } }
    }
}
