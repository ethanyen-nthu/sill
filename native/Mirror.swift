// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import AVFoundation

/// A quick look at yourself before a call, right under the camera. Nothing is recorded, and the camera is off as soon as it closes.
@MainActor
enum Mirror {
    private static var window: NSWindow?
    private static var session: AVCaptureSession?
    private static var closer: Any?
    static var showing: Bool { window != nil }
    static let size = NSSize(width: 320, height: 240)

    static func toggle() { if showing { hide() } else { ask() } }

    private static func ask() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: show()
        case .notDetermined: AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { if ok { show() } } }
        default: App.shared.island?.notice("mirror", "Allow the camera in System Settings, Privacy")
        }
    }

    private static func show() {
        guard !showing, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera) else { App.shared.island?.notice("mirror", "No camera found"); return }
        let session = AVCaptureSession()
        session.sessionPreset = .vga640x480
        guard session.canAddInput(input) else { return }
        session.addInput(input)
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.cornerRadius = 22
        layer.masksToBounds = true
        layer.backgroundColor = NSColor.black.cgColor
        // The way a mirror shows it.
        if let link = layer.connection, link.isVideoMirroringSupported { link.automaticallyAdjustsVideoMirroring = false; link.isVideoMirrored = true }
        let window = QuietPanel(size: size), view = NSView(frame: NSRect(origin: .zero, size: size))
        view.layer = layer
        view.wantsLayer = true
        window.contentView = view
        window.above = true
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let middle = Island.notch(of: screen)?.midX ?? screen.frame.midX
        window.setFrameOrigin(NSPoint(x: middle - size.width / 2, y: screen.visibleFrame.maxY - size.height - 8))
        window.orderFrontRegardless()
        self.window = window
        self.session = session
        // Starting a camera takes a moment, so it does not hold up the app.
        DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        // A click anywhere puts it away, and so does a minute.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard self.window === window else { return }
            closer = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { _ in MainActor.assumeIsolated { hide() } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { if self.window === window { hide() } }
    }

    static func hide() {
        window?.orderOut(nil)
        window = nil
        if let closer { NSEvent.removeMonitor(closer) }
        closer = nil
        if let session { DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() } }
        session = nil
    }
}
