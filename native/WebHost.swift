// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import WebKit

/// Lets the first click on a gadget count, even when another app is in front.
final class ClickThroughWebView: WKWebView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Files in and out, for the island's shelf

    /// Set on a page that takes files.
    var takesFiles: (([String]) -> Void)? { didSet { if takesFiles != nil { registerForDraggedTypes([.fileURL]) } } }
    var dragging: ((Bool) -> Void)? {
        didSet {
            source.ended = { [weak self] in
                self?.letGo()
                self?.dragging?(false)
            }
        }
    }

    /// WebKit never saw the button go up, because the drag took over. It hears so afterwards: any sooner spoils the drag.
    /// The spot is far outside the page, so it does not count as a click on the file.
    private func letGo() {
        guard let window, let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -500, y: -500), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0) else { return }
        super.mouseUp(with: up)
    }

    /// The file under the pointer. A drag that starts on it carries the real file.
    var dragFile: String?
    private var pressed: NSEvent?
    private let source = FileSource()

    private func files(_ info: NSDraggingInfo) -> [String] {
        // Something dragged off the shelf is not a new file.
        guard takesFiles != nil, info.draggingSource as? FileSource !== source else { return [] }
        let found = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return found.map { $0.path }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard takesFiles != nil else { return super.draggingEntered(sender) }
        return files(sender).isEmpty ? [] : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard takesFiles != nil else { return super.draggingUpdated(sender) }
        return files(sender).isEmpty ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let takesFiles else { return super.performDragOperation(sender) }
        let found = files(sender)
        if !found.isEmpty { takesFiles(found) }
        return !found.isEmpty
    }

    override func mouseDown(with event: NSEvent) {
        pressed = event
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let path = dragFile, let start = pressed, FileManager.default.fileExists(atPath: path) else { super.mouseDragged(with: event); return }
        guard hypot(event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y) > 4 else { return }
        pressed = nil
        dragFile = nil
        let icon = NSWorkspace.shared.icon(forFile: path), spot = convert(event.locationInWindow, from: nil)
        let item = NSDraggingItem(pasteboardWriter: URL(fileURLWithPath: path) as NSURL)
        item.setDraggingFrame(NSRect(x: spot.x - 24, y: spot.y - 24, width: 48, height: 48), contents: icon)
        dragging?(true)
        beginDraggingSession(with: [item], event: start, source: source)
    }
}

/// Lets a shelf file be copied, moved or opened wherever it is dropped.
@MainActor
private final class FileSource: NSObject, NSDraggingSource {
    var ended: (() -> Void)?
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { [.copy, .move, .generic, .link] }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { ended?() }
}

/// A result that arrives after the request has returned.
struct Later { let start: (@escaping @MainActor (Any) -> Void) -> Void }

/// One of Sill's own bundled pages, and the messages between it and the app.
@MainActor
final class WebHost: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let view: ClickThroughWebView
    let id: String
    weak var window: NSWindow?
    /// Holds the page, with real Mac glass behind it when the page asks for it.
    let holder: NSView
    private let glass = NSVisualEffectView()

    init(page: String, id: String, clear: Bool) {
        self.id = id
        let configuration = WKWebViewConfiguration()
        let script = WKUserScript(source: "window.SILL_ID = \(jsonString(id));", injectionTime: .atDocumentStart, forMainFrameOnly: true)
        configuration.userContentController.addUserScript(script)
        if SelfTest.folder != nil {
            configuration.userContentController.addUserScript(WKUserScript(source: SelfTest.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        view = ClickThroughWebView(frame: NSRect(x: 0, y: 0, width: 300, height: 200), configuration: configuration)
        holder = NSView(frame: view.frame)
        super.init()
        view.autoresizingMask = [.width, .height]
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.isHidden = true
        glass.autoresizingMask = [.width, .height]
        glass.frame = holder.bounds.insetBy(dx: 14, dy: 14)
        holder.addSubview(glass)
        holder.addSubview(view)
        configuration.userContentController.add(self, name: "sill")
        view.navigationDelegate = self
        if clear {
            view.setValue(false, forKey: "drawsBackground")
            view.underPageBackgroundColor = .clear
            // macOS counts windows at desktop level as covered, and WebKit then stops drawing them.
            if view.responds(to: Selector(("_setWindowOcclusionDetectionEnabled:"))) {
                view.setValue(false, forKey: "windowOcclusionDetectionEnabled")
            }
        }
        view.allowsMagnification = false
        view.allowsBackForwardNavigationGestures = false
        if let folder = Bundle.main.resourceURL?.appendingPathComponent("ui", isDirectory: true) {
            view.loadFileURL(folder.appendingPathComponent(page), allowingReadAccessTo: folder)
        }
    }

    func setGlass(_ on: Bool, dark: Bool, radius: CGFloat) {
        glass.isHidden = !on
        guard on else { return }
        glass.material = dark ? .hudWindow : .popover
        glass.appearance = NSAppearance(named: dark ? .vibrantDark : .vibrantLight)
        let corner = max(1, radius), side = corner * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.set()
            NSBezierPath(roundedRect: rect, xRadius: corner, yRadius: corner).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: corner, left: corner, bottom: corner, right: corner)
        mask.resizingMode = .stretch
        glass.maskImage = mask
    }

    /// macOS may stop a page to free memory. Without this it would stay blank.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    func close() {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "sill")
        window?.orderOut(nil)
        window?.close()
        window = nil
    }

    func send(_ event: String, _ payload: Any) {
        view.evaluateJavaScript("typeof Sill === 'undefined' || Sill.receive(\(jsonString(event)), \(jsonString(payload)))", completionHandler: nil)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let command = body["cmd"] as? String,
              let ticket = body["ticket"] as? NSNumber else { return }
        let arguments = body["args"] as? [String: Any] ?? [:]
        Places.ask(Places.needed(command, arguments)) { [weak self] in self?.perform(command, arguments, ticket) }
    }

    private func perform(_ command: String, _ arguments: [String: Any], _ ticket: NSNumber) {
        do {
            let result = try Commands.run(command, arguments, from: self)
            if let later = result as? Later { later.start { [weak self] value in self?.answer(ticket, ok: true, value) } }
            else { answer(ticket, ok: true, result ?? NSNull()) }
        } catch {
            answer(ticket, ok: false, error.localizedDescription)
        }
    }

    private func answer(_ ticket: NSNumber, ok: Bool, _ value: Any) {
        view.evaluateJavaScript("Sill.answer(\(ticket.intValue), \(ok), \(jsonString(value)))", completionHandler: nil)
    }
}
