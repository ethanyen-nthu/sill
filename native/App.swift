// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ServiceManagement

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.delegate = App.shared
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static let shared = App()
    var desk: Desk?
    var panel: SidePanel?
    var island: Island?
    private var settings: WebHost?
    private var statusItem: NSStatusItem?
    private var awake: NSObjectProtocol?
    var isAwake: Bool { awake != nil }
    private var chime: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let folder = SelfTest.folder { SelfTest.run(into: folder); return }
        buildMenus()
        Store.shared.patch(["timer": NSNull()])
        desk = Desk()
        panel = SidePanel()
        island = Island()
        desk?.sync()
        reloadHotkeys()
        Backdrop.start()
        DayNight.start()
        Wallpaper.start()
        Wallpaper.tidyPhotos()
        Tidy.start()
        Routines.start()
        Rest.start()
        Clipboard.sync()
        Focus.start()
        Breaks.sync()
        StandBy.sync()
        Claude.sync()
        ClaudeApp.sync()
        Studio.start()
        Icons.start()

        Tiler.lastApp = NSWorkspace.shared.frontmostApplication
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(appChanged(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(spaceChanged(_:)), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged(_:)), name: NSApplication.didChangeScreenParametersNotification, object: nil)

        // Opened at login, it stays quiet. The first time, and when you open it yourself, it shows its window.
        let openedAtLogin = NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: 0x70726474)?.enumCodeValue == 0x6C676974
        if !openedAtLogin { openSettings() }
    }

    /// Quitting must not leave apps hidden or the screen dimmed.
    func applicationWillTerminate(_ notification: Notification) { Focus.showAll() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { openSettings(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: State shared with the pages

    /// `open -a Sill --args --look "Late Bus"` applies a look, for scripts and Shortcuts.
    private var wantedLook: String? {
        let words = ProcessInfo.processInfo.arguments
        guard let index = words.firstIndex(of: "--look"), index + 1 < words.count else { return nil }
        return words[index + 1]
    }

    func snapshot() -> [String: Any] {
        var state = Store.shared.state
        state.removeValue(forKey: "originals")
        for key in ["freshened", "backgroundFiles", "schedule", "phase", "tidied", "tidiedFolders", "tidiedAt", "beforeMatch", "routineBefore", "routineFired"] { state.removeValue(forKey: key) }
        let screens = NSScreen.screens.map { screen -> [String: Any] in
            ["notch": Double(Island.notch(of: screen)?.width ?? 0), "id": screen.idString, "width": Double(screen.frame.width), "height": Double(screen.frame.height),
             "scale": Double(screen.backingScaleFactor), "name": screen.localizedName,
             "menuBar": Double(max(0, screen.frame.maxY - screen.visibleFrame.maxY))]
        }
        return ["version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "", "state": state, "screens": screens, "mac": macSnapshot(), "dock": Launcher.dock(),
                "looks": LookFiles.included(), "lyricBar": LyricBar.place?.path ?? "", "claude": Claude.snapshot(), "wanted": wantedLook ?? NSNull()]
    }

    private func macSnapshot() -> [String: Any] {
        var mac = MacSettings.current()
        mac["awake"] = awake != nil
        mac["clean"] = CleanDesktop.on
        mac["focus"] = Focus.on
        mac["focusEnds"] = Focus.ends.map { $0.timeIntervalSince1970 * 1000 } ?? 0
        mac["displayHolder"] = Breaks.holder ?? ""
        mac["loginItem"] = SMAppService.mainApp.status == .enabled
        mac["windowsAllowed"] = Tiler.allowed
        mac["canTintAll"] = Icons.canTintAll
        mac["canUnmatch"] = Store.shared.state["beforeMatch"] is [String: Any]
        mac["canRestore"] = Store.shared.state["originals"] != nil
        return mac
    }

    func change(_ changes: [String: Any], except sender: WebHost? = nil) {
        guard !changes.isEmpty else { return }
        Store.shared.patch(changes)
        if changes["claude"] != nil { ClaudeApp.sync(); ClaudeUsage.sync(Claude.connected || ClaudeApp.wanted); Claude.settingsChanged() }
        if changes["makeRoom"] != nil || changes["gadgets"] != nil || changes["positions"] != nil || changes["gadgetsHidden"] != nil { desk?.sync() }
        if ["panelKey", "windowKeys", "windowLetters", "windowModifier", "keys", "workspaces", "routines"].contains(where: { changes[$0] != nil }) { reloadHotkeys() }
        if changes["clipboard"] != nil { Clipboard.sync() }
        if changes["focus"] != nil { Focus.settingsChanged() }
        if changes["breaks"] != nil { Breaks.sync() }
        if changes["standBy"] != nil { StandBy.sync() }
        if changes["island"] != nil { island?.sync() }
        broadcast("state", changes, except: sender)
    }

    /// Puts away whatever is open over the desktop, before something else happens there.
    func tuck() {
        panel?.hide()
        island?.hide()
    }

    /// The page that made a change already shows it. Hearing it back could undo what is being typed or dragged.
    func broadcast(_ event: String, _ payload: Any, except sender: WebHost? = nil) {
        desk?.broadcast(event, payload, except: sender)
        for page in [panel?.host, island?.host, settings] where page != nil && page !== sender { page?.send(event, payload) }
    }

    /// The Dock and appearance take a moment to change, so read them again shortly after.
    func refreshMacSoon() {
        broadcast("mac", macSnapshot())
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.broadcast("mac", self.macSnapshot()) }
    }

    private var waiting = false

    /// Tells the pages as soon as the switch is turned on, for up to five minutes after asking.
    func waitForPermission(tries: Int = 150) {
        if tries == 150 { guard !waiting else { return }; waiting = true }
        guard tries > 0, !Tiler.allowed else {
            waiting = false
            broadcast("mac", macSnapshot())
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.waitForPermission(tries: tries - 1) }
    }

    private func reloadHotkeys() { Hotkeys.reload() }

    func setAwake(_ on: Bool) {
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = on ? ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Keep awake is on in Sill") : nil
        refreshMacSoon()
    }

    /// Runs here and not in the gadget, because macOS pauses pages that are covered by other windows.
    func setTimer(minutes: Double?) {
        chime?.invalidate()
        chime = nil
        defer { island?.tell() }
        guard let minutes, minutes > 0, minutes <= 600 else { change(["timer": NSNull()]); return }
        island?.glow("timer", nil)
        let end = Date().addingTimeInterval(minutes * 60)
        change(["timer": ["end": end.timeIntervalSince1970 * 1000, "minutes": minutes]])
        let timer = Timer(fire: end, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated {
                NSSound(named: "Glass")?.play()
                App.shared.change(["timer": NSNull()])
                App.shared.island?.tell()
                // Until someone looks.
                App.shared.island?.glow("timer", "#ffd60a")
                App.shared.island?.notice("timer", "Your \(Int(minutes)) minutes are up")
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        chime = timer
    }

    // MARK: Things macOS tells us

    @objc private func appChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        let previous = Tiler.lastApp
        Tiler.lastApp = app
        Focus.appChanged(from: previous, to: app)
        Claude.appChanged(to: app)
        island?.appChanged(to: app)
    }

    @objc private func spaceChanged(_ note: Notification) { Wallpaper.spaceChanged() }

    @objc private func screensChanged(_ note: Notification) {
        desk?.layout()
        Wallpaper.screensChanged()
        Routines.screensChanged()
        settings?.send("screens", snapshot()["screens"] ?? [])
    }

    // MARK: Main window and menus

    @objc func openSettings() {
        if settings == nil {
            let host = WebHost(page: "index.html", id: "settings", clear: false)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 780),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = "Sill"
            window.isReleasedWhenClosed = false
            // The page fills the whole window. The empty toolbar gives the close buttons their roomier Mac position.
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.toolbar = NSToolbar(identifier: "main")
            window.toolbarStyle = .unified
            window.titlebarSeparatorStyle = .none
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(srgbRed: 0.075, green: 0.07, blue: 0.068, alpha: 1)
            window.contentMinSize = NSSize(width: 1040, height: 660)
            window.contentView = host.holder
            window.delegate = self
            window.center()
            host.window = window
            settings = host
        }
        NSApp.setActivationPolicy(.regular)
        settings?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        refreshMacSoon()
    }

    func windowDidBecomeKey(_ notification: Notification) { settings?.send("mac", macSnapshot()) }

    func windowWillClose(_ notification: Notification) {
        guard settings != nil else { return }
        Hotkeys.paused = false
        settings?.window = nil
        settings?.close()
        settings = nil
        NSApp.setActivationPolicy(.accessory)
    }

    @objc private func openReleases() { open("https://github.com/ethanyen-nthu/sill/releases") }
    @objc private func openLooks() { open("https://github.com/ethanyen-nthu/sill/tree/main/looks") }
    private func open(_ address: String) { if let url = URL(string: address) { NSWorkspace.shared.open(url) } }

    @objc private func switchMode() { do { try DayNight.switchOver(to: nil) } catch { island?.notice("daynight", error.localizedDescription) } }
    @objc private func copyText() { Reader.start() }
    @objc private func newBackground() { Studio.once("fresh") }
    @objc private func toggleFocus() { Focus.set(!Focus.on) }
    @objc private func hideOthers() { Focus.hideOthers() }
    @objc private func pickColor() { Picker.pick() }
    @objc private func standBy() { StandBy.show() }
    @objc private func takeBreak() { Breaks.show() }
    @objc private func toggleClean() { CleanDesktop.toggle() }
    @objc private func openIsland() { island?.toggle() }
    @objc private func togglePanel() { panel?.toggle() }
    @objc private func toggleGadgets() {
        let hidden = Store.shared.state["gadgetsHidden"] as? Bool ?? false
        change(["gadgetsHidden": !hidden])
    }

    private func item(_ title: String, _ action: Selector, _ key: String = "", mine: Bool = false) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if mine { item.target = self }
        return item
    }

    private func buildMenus() {
        let bar = NSMenu()
        // Without an Edit menu, copy and paste shortcuts would not work in notes and search.
        let menus: [(String, [NSMenuItem])] = [
            ("Sill", [item("About Sill", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
                      item("Check for Updates…", #selector(openReleases), mine: true),
                      item("More Looks…", #selector(openLooks), mine: true),
                      item("Hide Sill", #selector(NSApplication.hide(_:)), "h"),
                      item("Quit Sill", #selector(NSApplication.terminate(_:)), "q")]),
            ("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "Z"),
                      item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                      item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")]),
            ("Window", [item("Close", #selector(NSWindow.performClose(_:)), "w"),
                        item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")]),
        ]
        for (title, items) in menus {
            let holder = NSMenuItem()
            let menu = NSMenu(title: title)
            items.forEach { menu.addItem($0) }
            holder.submenu = menu
            bar.addItem(holder)
        }
        NSApp.mainMenu = bar

        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "window.shade.open", accessibilityDescription: "Sill")
            ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: "Sill")
        let menu = NSMenu()
        menu.addItem(item("Customize…", #selector(openSettings), mine: true))
        menu.addItem(item("Side Panel", #selector(togglePanel), mine: true))
        menu.addItem(item("Island", #selector(openIsland), mine: true))
        menu.addItem(item("Switch Work and Free Time", #selector(switchMode), mine: true))
        menu.addItem(item("New Background", #selector(newBackground), mine: true))
        menu.addItem(.separator())
        menu.addItem(item("Copy Text from Screen", #selector(copyText), mine: true))
        menu.addItem(item("Focus", #selector(toggleFocus), mine: true))
        menu.addItem(item("Hide Other Apps", #selector(hideOthers), mine: true))
        menu.addItem(item("Pick a Color", #selector(pickColor), mine: true))
        menu.addItem(item("Take a Break", #selector(takeBreak), mine: true))
        menu.addItem(item("Stand By", #selector(standBy), mine: true))
        menu.addItem(item("Clean Desktop", #selector(toggleClean), mine: true))
        menu.addItem(item("Show or Hide Gadgets", #selector(toggleGadgets), mine: true))
        menu.addItem(.separator())
        menu.addItem(item("Quit Sill", #selector(NSApplication.terminate(_:)), "q"))
        status.menu = menu
        statusItem = status
    }
}
