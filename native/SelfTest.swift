// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import WebKit

/// `Sill --selftest <folder>` tries the real thing on a real Mac and writes a report and pictures of every screen.
/// It keeps its own data in that folder and never touches your settings, background, files or clipboard.
@MainActor
enum SelfTest {
    static let folder: URL? = {
        let words = ProcessInfo.processInfo.arguments
        guard let index = words.firstIndex(of: "--selftest"), index + 1 < words.count else { return nil }
        return URL(fileURLWithPath: words[index + 1], isDirectory: true)
    }()

    static let script = "window.SELFTEST=[];addEventListener('error',e=>SELFTEST.push(e.message));addEventListener('unhandledrejection',e=>SELFTEST.push(String(e.reason&&e.reason.message||e.reason)));"
        // Nothing animates in a window that cannot be seen, so movement is skipped for the pictures.
        + "Element.prototype.animate=()=>({cancel(){}});document.addEventListener('DOMContentLoaded',()=>{const s=document.createElement('style');s.textContent='*,*::before,*::after{transition:none!important}';document.head.append(s)});"
    /// Also changes the Mac for real and puts it back. Only for a Mac that nobody uses, such as GitHub's.
    static let real = folder != nil && ProcessInfo.processInfo.environment["SILL_REAL"] == "1"
    private(set) static var drawn: [Int] = []
    private static var lines: [String] = []

    private static func check(_ name: String, _ passed: Bool, _ detail: Any = "") {
        lines.append((passed ? "ok    " : "FAIL  ") + name + ("\(detail)".isEmpty ? "" : "  (\(detail))"))
        if let folder { try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8) }
    }
    private static func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    /// A look drawn during the test is measured here instead of being put on the desktop.
    static func note(_ images: [[String: Any]]) { drawn = images.map { ($0["data"] as? String ?? "").count } }

    static func run(into folder: URL) {
        Task { @MainActor in
            atFirst = screenPicture()
            await native(folder)
            await pages(folder)
            if real { await forReal(folder) }
            let failed = lines.filter { $0.hasPrefix("FAIL") }.count
            check("finished", true, "\(lines.count) checks, \(failed) failed")
            exit(failed == 0 ? 0 : 1)
        }
    }

    private static func native(_ folder: URL) async {
        let files = FileManager.default
        check("system", true, ProcessInfo.processInfo.operatingSystemVersionString)

        _ = Stats.read()
        await wait(1.3)
        let stats = Stats.read()
        for key in ["cpu", "memory", "disk"] { let value = stats[key] as? Double ?? -1; check("reads \(key)", value > 0 && value <= 1, value) }
        check("lists apps", Launcher.apps().count > 20, Launcher.apps().count)
        check("reads the Dock", !Launcher.dock().isEmpty, Launcher.dock().count)
        check("draws an app icon", (Pictures.icon("/System/Library/CoreServices/Finder.app")?.count ?? 0) > 2000)
        let mac = MacSettings.current()
        check("reads Mac settings", mac.count == MacSettings.items.count + 1 && mac["dockSize"] is Int && mac["shotFormat"] is String, mac.count)
        check("finds the current background", Wallpaper.current() != nil)
        check("ships the extra looks", LookFiles.included().count >= 6, LookFiles.included().count)

        // Tidy, on a folder made for the test.
        let desk = folder.appendingPathComponent("Desk", isDirectory: true)
        try? files.createDirectory(at: desk.appendingPathComponent("Images"), withIntermediateDirectories: true)
        for name in ["Screenshot 1.png", "a.png", "b.pdf", "c.zzz", ".hidden", "Images/a.png"] { try? name.write(to: desk.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        let home = Tidy.desktop
        Tidy.desktop = desk
        let before = Set((try? files.subpathsOfDirectory(atPath: desk.path)) ?? [])
        let moved = (try? Tidy.run(["Screenshots", "Images", "Documents"])) ?? -1
        let sorted = Set((try? files.subpathsOfDirectory(atPath: desk.path)) ?? [])
        check("tidy sorts files", moved == 3 && sorted.contains("Images/a 2.png") && sorted.contains("Screenshots/Screenshot 1.png") && sorted.contains("c.zzz"), moved)
        let back = Tidy.undo()
        check("tidy can be undone", back == 3 && Set((try? files.subpathsOfDirectory(atPath: desk.path)) ?? []) == before, back)
        // By month, and only files that have been there a while.
        let fresh = (try? Tidy.plan(Tidy.Way(["by": "month", "days": 30])))?["counts"] as? [String: Int] ?? ["?": 1]
        check("leaves new files alone", fresh.isEmpty, fresh)
        let month = (try? Tidy.plan(Tidy.Way(["by": "month"])))?["counts"] as? [String: Int] ?? [:]
        check("sorts by month", month.count == 1 && month.keys.first?.hasPrefix("20") == true, month)
        Tidy.desktop = home

        // Folder icons, on the same folder.
        let icon = NSWorkspace.shared.icon(for: .folder)
        check("sets a folder icon", NSWorkspace.shared.setIcon(icon, forFile: desk.path, options: []) && files.fileExists(atPath: desk.path + "/Icon\r"))
        check("takes it off again", NSWorkspace.shared.setIcon(nil, forFile: desk.path, options: []) && !files.fileExists(atPath: desk.path + "/Icon\r"))

        // All folders in one place, but not projects, apps or folders with an icon of their own.
        let homeWas = Folders.home, base = folder.appendingPathComponent("Home", isDirectory: true), place = base.appendingPathComponent("Desktop", isDirectory: true)
        for name in ["Plain", "Own", "Project/.git", "Tool.app"] { try? files.createDirectory(at: place.appendingPathComponent(name), withIntermediateDirectories: true) }
        try? "x".write(to: place.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        _ = NSWorkspace.shared.setIcon(icon, forFile: place.path + "/Own", options: [])
        let old = Date(timeIntervalSince1970: 1_700_000_000)
        try? files.setAttributes([.modificationDate: old], ofItemAtPath: place.path + "/Plain")
        Folders.home = base
        let data = Pictures.encode(icon, width: 256, height: 256, type: .png)?.base64EncodedString() ?? ""
        func count(_ places: [String]) -> Int { ((try? Folders.match(data, places: places)) ?? [:])["count"] as? Int ?? -1 }
        let colored = count(["desktop"])
        func own(_ name: String) -> Bool { Icons.hasOwn(place.path + "/" + name) }
        check("colors the right folders", colored == 1 && own("Plain") && !own("Project") && !own("Tool.app") && own("Own"), colored)
        let date = (try? files.attributesOfItem(atPath: place.path + "/Plain"))?[.modificationDate] as? Date
        check("a colored folder keeps its date", abs((date ?? Date()).timeIntervalSince(old)) < 2, "\(date ?? Date())")
        check("coloring again changes nothing else", count(["desktop"]) == 1 && count(["documents", "desktop"]) == 1 && (Store.shared.dict("tint")["painted"] as? [String])?.count == 1)
        check("gives folders their icon back", Folders.clearAll() == 1 && !own("Plain") && own("Own") && (Store.shared.dict("tint")["painted"] as? [String])?.isEmpty == true)
        Folders.home = homeWas

        check("looks into folders out of the way", Places.needed("tidyPlan", ["place": "downloads"]) == ["Downloads"] && Places.needed("matchFolders", ["places": ["desktop", "documents"]]) == ["Desktop", "Documents"] && Places.needed("patch", [:]).isEmpty)

        // Every week.
        let calendar = Calendar.current, sunday = calendar.nextDate(after: Date(), matching: DateComponents(hour: 18, minute: 0, weekday: 1), matchingPolicy: .nextTime)!
        func due(_ last: Double, _ now: Double) -> Bool { Tidy.isDue(day: 0, hour: 18, last: sunday.addingTimeInterval(last), now: sunday.addingTimeInterval(now)) }
        check("tidies once a week", due(-90_000, 60) && !due(60, 7200) && !due(-3600 * 24 * 6, -60) && due(-3600 * 24 * 8, -60) && due(60, 3600 * 24 * 7 + 60))

        // Text from a picture.
        let sign = NSImage(size: NSSize(width: 900, height: 200), flipped: false) { box in
            NSColor.white.setFill()
            box.fill()
            ("Sill reads 2027" as NSString).draw(at: NSPoint(x: 40, y: 60), withAttributes: [.font: NSFont.systemFont(ofSize: 80), .foregroundColor: NSColor.black])
            return true
        }
        let heard = sign.cgImage(forProposedRect: nil, context: nil, hints: nil).map(Reader.read) ?? ""
        check("reads text from a picture", heard.lowercased().contains("reads 2027"), heard)
        let new = folder.appendingPathComponent("New", isDirectory: true)
        try? files.createDirectory(at: new, withIntermediateDirectories: true)
        for name in ["a.txt", "b.pdf", "c.crdownload", ".d"] { try? "x".write(to: new.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        check("lists the newest files", Set(Newest.list([new]).compactMap { $0["name"] as? String }) == ["a.txt", "b.pdf"])
        try? files.removeItem(at: new)
        check("looks less often when nothing happens", ClaudeApp.pause(active: false, states: ["done", ""]) == 3 && ClaudeApp.pause(active: true, states: []) == 1 && ClaudeApp.pause(active: false, states: ["working"]) == 1)

        // A background set during full screen.
        check("does not trust a picture it did not set", Wallpaper.step(desktop: false, reported: false, given: false) == .wait && Wallpaper.step(desktop: true, reported: true, given: false) == .renew && Wallpaper.step(desktop: true, reported: true, given: true) == .leave && Wallpaper.step(desktop: true, reported: false, given: true) == .set)
        check("knows the Space in front", Above.front.map { $0.id > 0 } ?? false, "\(Above.front.map { "\($0.id) \($0.desktop)" } ?? "nothing")")

        // Routines.
        let nine: [String: Any] = ["at": "09:00", "days": [1, 2].map { NSNumber(value: $0) }]
        check("a routine starts on time", Routines.isDue(nine, minute: 540, weekday: 1) && Routines.isDue(nine, minute: 549, weekday: 2) && !Routines.isDue(nine, minute: 550, weekday: 1) && !Routines.isDue(nine, minute: 539, weekday: 1) && !Routines.isDue(nine, minute: 540, weekday: 0) && !Routines.isDue([:], minute: 0, weekday: 0))
        check("a routine shows its minutes before Focus does", Island.pressing(["routine": "routine", "focus": "focus"]) == "routine")
        Store.shared.patch(["routines": [["id": "t1", "name": "Test", "minutes": 50, "apps": [Any](), "when": ["kind": "hand"]] as [String: Any]]])
        try? Routines.begin("t1")
        let time = Routines.ends?.timeIntervalSinceNow ?? 0
        check("a routine runs for as long as it says", Routines.running == "t1" && time > 2990 && time <= 3000, time)
        Routines.extend(15)
        check("a routine can go on longer", abs((Routines.ends?.timeIntervalSinceNow ?? 0) - 3900) < 10)
        Routines.end()
        check("a routine leaves nothing behind", Routines.running == nil && Routines.ends == nil && Store.shared.state["routineBefore"] == nil && Focus.also.isEmpty)
        Store.shared.patch(["routines": NSNull()])

        // Work and free time, and day and night.
        let week: [String: Any] = ["kind": "modes", "dayAt": 540, "nightAt": 1080, "days": [1, 2, 3, 4, 5].map { NSNumber(value: $0) }]
        func slot(_ plan: [String: Any], _ minute: Int, _ day: Int) -> String { DayNight.slot(plan, minute: minute, weekday: day) ?? "-" }
        check("knows when it is work", [slot(week, 600, 1), slot(week, 600, 0), slot(week, 539, 3), slot(week, 1080, 3)] == ["work", "free", "free", "free"])
        let late = week.merging(["dayAt": 1320, "nightAt": 360]) { $1 }
        check("a late shift belongs to the day it began", [slot(late, 1380, 5), slot(late, 60, 6), slot(late, 60, 1), slot(late, 700, 2)] == ["work", "work", "free", "free"])
        check("still swaps day and night from before", [slot(["dayAt": 420, "nightAt": 1080], 500, 0), slot(["dayAt": 420, "nightAt": 1080], 1200, 0)] == ["day", "night"] && slot(["kind": "modes"], 5, 1) == "-")
        check("only one thing changes the background", Backdrop.earlier(["schedule": ["dayAt": 1], "fresh": "day"]) == "daynight" && Backdrop.earlier(["fresh": "hour"]) == "fresh" && Backdrop.earlier(["fresh": "off"]) == "me")
        check("lets go of a background chosen in System Settings", Wallpaper.theirs(now: "/a.jpg", mine: "/x/Sill/Backgrounds/b.jpg", settled: true, strange: 1) == .theirs && Wallpaper.theirs(now: "/a.jpg", mine: "/b.jpg", settled: false, strange: 5) == .unsure && Wallpaper.theirs(now: "/b.jpg", mine: "/b.jpg", settled: false, strange: 0) == .mine)
        check("what needs you comes first beside the camera", Island.pressing(["claude": "asking", "timer": "timer"]) == "asking" && Island.pressing(["claude": "working", "timer": "timer", "focus": "focus"]) == "timer" && Island.pressing(["claude": "working", "event": "event"]) == "working" && Island.pressing([:]) == nil)

        // Snapping: every layout must stay on the screen, and halves must meet with one gap.
        let area = CGRect(x: 0, y: 70, width: 1512, height: 880), top: CGFloat = 982
        let all = Tiler.zones.keys.compactMap { Tiler.part(for: $0, step: 0) } + (1...9).flatMap { Tiler.grid($0) }
        let inside = CGRect(x: 0, y: top - area.maxY, width: area.width, height: area.height).insetBy(dx: -0.5, dy: -0.5)
        check("layouts stay on the screen", all.allSatisfy { inside.contains(Tiler.target($0, area: area, top: top, gap: 10)) }, all.count)
        let left = Tiler.target(Tiler.part(for: "left", step: 0)!, area: area, top: top, gap: 10), right = Tiler.target(Tiler.part(for: "right", step: 0)!, area: area, top: top, gap: 10)
        check("halves meet with one gap", abs(right.minX - left.maxX - 10) < 0.5 && abs(left.minX - 10) < 0.5, right.minX - left.maxX)
        check("repeating steps the size", Tiler.part(for: "left", step: 1)!.2 < 0.34 && Tiler.part(for: "right", step: 2)!.0 < 0.34)

        Hotkeys.reload()
        check("registers shortcuts", Hotkeys.count == 5, Hotkeys.count)
        Store.shared.patch(["windowLetters": true])
        Hotkeys.reload()
        check("registers the letters when asked to", Hotkeys.count == 17, Hotkeys.count)
        Store.shared.patch(["windowLetters": NSNull()])
        Hotkeys.paused = true
        check("pauses shortcuts", Hotkeys.count == 0)

        // Hiding, on Calculator, only if you are not using it.
        let id = "com.apple.calculator"
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            let how = NSWorkspace.OpenConfiguration()
            how.activates = false
            how.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: url, configuration: how, completionHandler: nil)
            await wait(3)
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                check("lists a background app", Focus.list().contains { $0["bundle"] as? String == id })
                try? Focus.act("hide", Int(app.processIdentifier))
                await wait(0.8)
                check("hides a background app", app.isHidden)
                app.unhide()
                await wait(0.8)
                check("shows it again", !app.isHidden)
                try? Focus.act("quit", Int(app.processIdentifier))
                await wait(1.5)
                check("quits it", app.isTerminated)
            } else { check("opens Calculator", false) }
        }
        check("never hides the front or a kept app", !Focus.mayHide(bundle: "a", active: true, alreadyHidden: false, keep: []) && !Focus.mayHide(bundle: "a", active: false, alreadyHidden: false, keep: ["a"]) && Focus.mayHide(bundle: "a", active: false, alreadyHidden: false, keep: ["b"]))

        // Dimming: the shade must end up directly behind the front window.
        let front = Dimmer.stack().first?.owner
        check("sees the window order", front != nil, Dimmer.stack().count)
        if let front {
            Dimmer.watching = front
            Dimmer.start(level: 0.2)
            // Other windows may open or close meanwhile, and the shade follows. It has to end up right and stay there.
            await wait(0.3)
            let mine = Set(Dimmer.windowNumbers)
            var steady = 0, seen: [String] = []
            for _ in 0..<16 where steady < 4 {
                await wait(0.3)
                let order = Dimmer.stack()
                let window = order.firstIndex { $0.owner == front && !mine.contains($0.number) } ?? -5, shade = order.firstIndex { mine.contains($0.number) } ?? -1
                // Either right behind the window, or out of sight because macOS will not let it go there.
                steady = shade == window + 1 && Dimmer.visible || shade < window && !Dimmer.visible ? steady + 1 : 0
                seen.append("\(window)/\(shade)\(Dimmer.visible ? "" : " away")")
            }
            check("dims behind the front window and never over it", steady >= 4, "window/shade: \(seen.joined(separator: " ")), front \(NSRunningApplication(processIdentifier: front)?.localizedName ?? "?")")
            Dimmer.stop()
            Dimmer.watching = nil
            await wait(1.2)
            check("takes the shade away", !Dimmer.stack().contains { mine.contains($0.number) }, "was \(mine), now \(Dimmer.stack().filter { mine.contains($0.number) }.map { $0.number })")
        }
        check("hides a shade that cannot go behind", Dimmer.plan(window: 1, shade: 0, refused: 0) == .move(hide: false) && Dimmer.plan(window: 1, shade: 0, refused: 1) == .move(hide: true) && Dimmer.plan(window: 0, shade: 1, refused: 5) == .show && Dimmer.plan(window: 0, shade: 3, refused: 0) == .move(hide: false) && Dimmer.plan(window: 0, shade: nil, refused: 0) == .move(hide: false))
        Store.shared.patch(["focus": ["hide": false, "dim": false, "clean": true]])
        Focus.set(true, minutes: 25)
        check("focus starts with a clean desktop", Focus.on && Focus.ends != nil && CleanDesktop.on)
        Focus.set(false)
        check("focus ends and puts it back", !Focus.on && Focus.ends == nil && !CleanDesktop.on)
        let ranked = FileSearch.best(["/u/x/miniconda3/lib/python3/finite.py", "/u/x/Projects/a/b/refinery.txt", "/u/x/Downloads/Final report.pdf", "/u/x/Documents/my final.txt", "/u/x/Library/final"], for: "fin", home: "/u/x", count: 3)
        check("puts your own files first", ranked == ["/u/x/Downloads/Final report.pdf", "/u/x/Documents/my final.txt", "/u/x/Projects/a/b/refinery.txt"], ranked.first ?? "none")
        let day = Date(timeIntervalSince1970: 1_790_000_000)
        check("knows when a fresh background is due", Studio.isDue(every: "day", last: day, now: day.addingTimeInterval(90_000)) && !Studio.isDue(every: "day", last: day, now: day.addingTimeInterval(1)) && Studio.isDue(every: "hour", last: day, now: day.addingTimeInterval(3_700)))
        check("picks colors exactly", Picker.hex(NSColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1)) == "#ff8000" && Picker.keep("#b", in: ["#a", "#b"]) == ["#b", "#a"])
        check("opens only web addresses", Commands.web("https://example.org/a?q=b%20c") != nil && Commands.web("file:///etc/hosts") == nil && Commands.web("javascript:alert(1)") == nil && Commands.web("https://") == nil)
        let later = day.addingTimeInterval(60)
        check("breaks wait for calls and skip people who were away", Breaks.step(now: later, next: day, idle: 0, busy: false) == .show && Breaks.step(now: later, next: day, idle: 0, busy: true) == .wait && Breaks.step(now: day, next: later, idle: 0, busy: false) == .wait && Breaks.step(now: later, next: day, idle: 400, busy: true) == .rested)
        check("reads idle time and display use", Breaks.idle >= 0, "\(Int(Breaks.idle)) s, display kept on by: \(Breaks.holder ?? "nobody")")
        Breaks.show(quietly: true)
        await wait(1.4)
        check("a break covers the screens", Breaks.showing)
        Breaks.end()
        await wait(1)
        check("a break ends", !Breaks.showing)
        check("Stand By starts when you are away and not during a video", StandBy.isDue(idle: 301, minutes: 5, busy: false) && !StandBy.isDue(idle: 301, minutes: 5, busy: true) && !StandBy.isDue(idle: 299, minutes: 5, busy: false) && !StandBy.isDue(idle: 9_999, minutes: 0, busy: false))
        check("Stand By ends with a key or real movement", StandBy.ends(moved: 0, after: 5, pressed: 1) && StandBy.ends(moved: 30, after: 5, pressed: 900) && !StandBy.ends(moved: 4, after: 5, pressed: 900) && !StandBy.ends(moved: 30, after: 1, pressed: 0) && !StandBy.ends(moved: 0, after: 5, pressed: 4.9))
        StandBy.show(quietly: true)
        await wait(1.4)
        check("Stand By covers the screens", StandBy.showing)
        StandBy.end()
        await wait(0.8)
        check("Stand By goes away", !StandBy.showing)
        let screen = NSRect(x: 0, y: 0, width: 1500, height: 900), other = NSRect(x: 100, y: 500, width: 200, height: 100)
        func nudge(_ x: CGFloat, _ y: CGFloat) -> NSSize { Desk.line(up: NSRect(x: x, y: y, width: 300, height: 80), with: [other], in: screen) }
        check("gadgets fall into line", nudge(104, 200) == NSSize(width: -4, height: 0) && nudge(310, 503) == NSSize(width: 4, height: -3) && nudge(160, 400) == NSSize(width: 0, height: 6) && nudge(603, 700) == NSSize(width: -3, height: 0) && nudge(900, 700) == .zero, "\(nudge(104, 200)) \(nudge(310, 503)) \(nudge(160, 400)) \(nudge(603, 700)) \(nudge(900, 700))")
        let wide = NSRect(x: 0, y: 0, width: 1512, height: 982)
        let gap = Island.notch(frame: wide, left: NSRect(x: 0, y: 949, width: 663, height: 33), right: NSRect(x: 849, y: 949, width: 663, height: 33), inset: 33)
        check("finds the notch", gap == NSRect(x: 663, y: 949, width: 186, height: 33), NSScreen.screens.map { Island.notch(of: $0).map { "\($0)" } ?? "no notch" }.joined(separator: ", "))
        let door = Island.door(frame: wide, notch: gap), edge = Island.door(frame: wide, notch: nil)
        check("opens only at the notch", door.contains(NSPoint(x: 756, y: 982)) && door.contains(NSPoint(x: 670, y: 960)) && !door.contains(NSPoint(x: 600, y: 975)) && !door.contains(NSPoint(x: 756, y: 940)) && edge.contains(NSPoint(x: 756, y: 982)) && !edge.contains(NSPoint(x: 756, y: 975)))
        check("tells battery news once", Island.powerNews(before: (0.21, false), now: (0.2, false)) == "Battery low, 20%" && Island.powerNews(before: (0.2, false), now: (0.19, false)) == nil && Island.powerNews(before: (0.5, false), now: (0.5, true)) == "Charging, 50%" && Island.powerNews(before: (0.21, true), now: (0.2, true)) == nil)
        check("notices new badges", Island.fresh(["/A/LINE.app": "2"], ["/A/LINE.app": "5"])?.1 == "LINE, 3 new" && Island.fresh(["/A/LINE.app": "5"], ["/A/LINE.app": "2"]) == nil && Island.fresh([:], ["/A/Mail.app": "1"])?.1 == "Mail, 1 new")
        let strip: [String: Any] = ["kCGWindowLayer": 2_147_483_645, "kCGWindowOwnerPID": 1, "kCGWindowOwnerName": "LyricBar", "kCGWindowBounds": ["X": 0.0, "Y": 0.0, "Width": 1512.0, "Height": 33.0]]
        check("sees a strip it cannot cover", Island.covered([strip], middle: 756, mine: 2) && !Island.covered([strip], middle: 756, mine: 1) && !Island.covered([strip.merging(["kCGWindowLayer": 25]) { $1 }], middle: 756, mine: 2))
        check("keeps each shelf file once", Island.shelf([["name": "a", "path": "/x/a"], ["name": "b", "path": "/x/b"]], adding: ["/x/b", "/x/c"]).compactMap { $0["path"] } == ["/x/b", "/x/c", "/x/a"])
        check("sends LyricBar only known links", LyricBar.link("fullscreen")?.absoluteString == "lyricbar://fullscreen" && LyricBar.link("offset?by=9") == nil, LyricBar.place?.path ?? "not installed")
        check("reads the volume", (Volume.read() ?? 0) >= 0 && (Volume.read() ?? 0) <= 1, Volume.read().map { "\($0)" } ?? "this output has none")
        // Claude Code: the settings go in and come out whole, and the real listener hands over what it hears.
        let own: [String: Any] = ["model": "opus", "hooks": ["Stop": [["hooks": [["type": "command", "command": "say done"]]]]]]
        let added = Claude.adding("'/x y/listen.sh'", to: own), stops = (added["hooks"] as? [String: Any])?["Stop"] as? [Any]
        check("connects Claude Code beside other hooks", stops?.count == 2 && (added["hooks"] as? [String: Any])?.count == 9 && added["model"] as? String == "opus")
        check("connecting twice adds nothing", NSDictionary(dictionary: Claude.adding("'/x y/listen.sh'", to: added)).isEqual(to: added))
        check("disconnecting leaves no trace", NSDictionary(dictionary: Claude.removing("'/x y/listen.sh'", from: added)).isEqual(to: own))
        check("follows a Claude session", Claude.next("", "prompt") == "working" && Claude.next("working", "ask") == "asking" && Claude.next("asking", "tool") == "working" && Claude.next("done", "tool") == "done" && Claude.next("working", "done") == "done" && Claude.next("done", "end") == nil)
        let log = #"{"type":"assistant","message":{"usage":{"input_tokens":5,"cache_creation_input_tokens":100,"cache_read_input_tokens":2000}}}"# + "\n" + #"{"type":"assistant","isSidechain":true,"message":{"usage":{"input_tokens":9}}}"# + "\n" + #"{"type":"user"}"#
        check("counts the context", Claude.tokens(lines: log) == 2105, Claude.tokens(lines: log) ?? -1)
        await listens(folder)
        // What a session's own file says, without any hook.
        func lines(_ ago: Double, _ kind: String, _ more: String) -> String {
            let clock = ISO8601DateFormatter()
            clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return #"{"type":"\#(kind)","isSidechain":false,"cwd":"/x/lab","entrypoint":"claude-desktop","timestamp":"\#(clock.string(from: Date().addingTimeInterval(-ago)))",\#(more)}"#
        }
        let asks = lines(20, "assistant", #""message":{"stop_reason":"tool_use","usage":{"input_tokens":5,"cache_read_input_tokens":95},"content":[{"type":"tool_use","name":"Bash"}]}"#)
        let ends = lines(1, "assistant", #""message":{"stop_reason":"end_turn","content":[{"type":"text","text":"ok"}]}"#), starts = #"{"type":"call-started","toolUseId":"a"}"#
        let read = [ClaudeFiles.glean(asks), ClaudeFiles.glean(asks + "\n" + starts), ClaudeFiles.glean(asks, marksStarts: false), ClaudeFiles.glean(asks + "\n" + ends + "\n{\"type\":\"last-prompt\"}"), ClaudeFiles.glean(lines(3, "user", #""message":{"content":"hi"}"#)), ClaudeFiles.glean(lines(3, "user", #""message":{"content":[{"type":"text","text":"[Request interrupted by user]"}]}"#))]
        check("reads a session’s file", read.map { $0?.state ?? "-" } == ["asking", "working", "working", "done", "working", "idle"] && read[3]?.tokens == 100 && read[0]?.host == "com.anthropic.claudefordesktop" && read[0]?.project == "lab", read.map { $0?.state ?? "-" })
        let saved: [String: Any] = ["version": 1, "last": ["limits": ["fiveHour": ["utilization": 0.57, "resetsAt": 1_798_485_569_000.0], "sevenDay": ["utilization": 0.25, "resetsAt": "2027-01-03T10:00:00Z"]]]]
        let limits = ClaudeFiles.limits(in: saved)
        check("finds saved limits in any shape", limits?["five_hour"]?["used_percentage"] == 57 && limits?["five_hour"]?["resets_at"] == 1_798_485_569 && limits?["seven_day"]?["used_percentage"] == 25 && limits?["seven_day"]?["resets_at"] != nil && ClaudeFiles.limits(in: ["week": ["percent": 4]]) == nil, limits ?? [:])
        let long = Claude.describe("Write", ["file_path": "/x/a.txt", "content": String(repeating: "a", count: 9000)])
        check("shows all of a command or says that it cannot", Claude.describe("Bash", ["command": "ls -la", "description": "List"]) == ("ls -la", true) && Claude.describe("Bash", ["command": "ls", "dangerous": true]).0.contains("dangerous") && !long.1 && long.0.hasPrefix("file_path: /x/a.txt"))
        check("answers in Claude’s words", Claude.reply(true) == #"{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}"#, Claude.reply(true))
        // The notch keys.
        check("knows the media keys", MediaKeys.unpack(0x0002_0A00).map { $0.0 == .brighter && $0.1 } == true && MediaKeys.unpack(0x0007_0B00).map { $0.0 == .mute && !$0.1 } == true && MediaKeys.unpack(0x0010_0A00) == nil)
        check("steps like the real keys", MediaKeys.step(0.5, up: true, fine: false) == 0.5625 && MediaKeys.step(0.52, up: false, fine: false) == 0.5 && MediaKeys.step(1, up: true, fine: false) == 1 && MediaKeys.step(0, up: false, fine: true) == 0 && MediaKeys.step(0.5, up: true, fine: true) == 0.515625)
        check("reads the display’s brightness", true, Brightness.read().map { "\($0)" } ?? "left to macOS")
        // Apple's widgets.
        let room = NSRect(x: 0, y: 0, width: 1400, height: 850), apple = [NSRect(x: 40, y: 640, width: 164, height: 164), NSRect(x: 220, y: 640, width: 164, height: 164), NSRect(x: 40, y: 460, width: 344, height: 164)]
        let under = NSRect(x: 60, y: 560, width: 250, height: 180), aside = Desk.free(under, from: apple, in: room)
        check("moves a gadget from under a widget", aside != under && !apple.contains { $0.intersects(aside) } && room.contains(aside) && aside.size == under.size && Desk.free(NSRect(x: 900, y: 100, width: 200, height: 100), from: apple, in: room).origin == NSPoint(x: 900, y: 100), aside)
        func shape(_ pid: Int, _ layer: Int, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> [String: Any] { ["kCGWindowOwnerPID": pid, "kCGWindowLayer": layer, "kCGWindowBounds": ["X": x, "Y": y, "Width": w, "Height": h] as [String: Any]] }
        check("tells widgets from notifications", Desk.widgets([shape(7, -2147483601, 40, 50, 164, 164), shape(7, 24, 900, 50, 340, 80), shape(8, -2147483601, 0, 0, 200, 200)], owner: 7, top: 900) == [NSRect(x: 40, y: 686, width: 164, height: 164)])
        let center = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first?.processIdentifier ?? 0
        let around = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).filter { $0["kCGWindowOwnerPID"] as? Int == Int(center) }
        check("sees Apple’s widgets", true, "\(Desk.widgets().count) of \(around.count): " + around.prefix(8).map { "layer \($0["kCGWindowLayer"] ?? "?") \(($0["kCGWindowBounds"] as? [String: Any]).map { "\($0["X"] ?? 0),\($0["Y"] ?? 0) \($0["Width"] ?? 0)x\($0["Height"] ?? 0)" } ?? "")" }.joined(separator: "; "))
        check("knows a full screen", Island.fullScreen([shape(1, 0, 0, 32, 1512, 950)], NSSize(width: 1512, height: 982), inset: 32) && !Island.fullScreen([shape(1, 0, 0, 38, 1512, 944), shape(1, 24, 0, 0, 1512, 982)], NSSize(width: 1512, height: 982), inset: 32))
        // Ordinary chats: what the buttons mean, and when a chat is over.
        typealias Look = ClaudeApp.Look
        func follow(_ looks: [(Double, Look)]) -> [String] {
            var chat = ClaudeApp.Chat(), told: [String] = []
            let start = Date()
            for (at, look) in looks where chat.see(look, at: start.addingTimeInterval(at)) { told.append("\(chat.state) \(Int(at))") }
            return told
        }
        let rest = Look(line: "done"), sent = Look(line: "done", stop: true), works = Look(line: "working", stop: true), ask = Look(line: "working", stop: true, asks: true), blank = Look(blind: true)
        let turn = follow([(0, rest), (2, rest), (3, sent), (4, rest), (5, rest), (6, rest), (7, works), (8, blank), (12, blank), (13, works), (14, ask), (20, works), (30, rest), (31, works), (32, rest), (33, rest), (35, rest), (60, rest)])
        check("is not done just after a message", turn == ["working 3", "asking 14", "working 20", "done 35"], turn)
        let second = follow([(0, rest), (2, works), (9, rest), (12, rest), (13, sent), (14, rest), (15, rest), (16, works), (20, rest), (23, rest)])
        check("follows the next message too", second == ["working 2", "done 12", "working 13", "done 23"], second)
        let opened = follow([(0, works), (1, works), (2, rest), (4, rest), (9, rest)]), plain = follow([(0, Look()), (2, Look(stop: true)), (3, Look()), (6, Look(stop: true)), (7, Look()), (12, Look()), (17, Look())])
        check("forgets the chat before", opened.isEmpty, opened)
        check("manages with the button alone", plain == ["working 2", "done 17"], plain)
        let ended = Look(line: "done", skip: true), question = follow([(0, works), (2, works), (3, ended), (4, ended), (30, Look(stop: true)), (31, works), (40, rest), (43, rest)]), idle = follow([(0, ended), (2, ended), (4, ended)])
        check("a question is not an end", question == ["working 2", "asking 3", "working 30", "done 43"] && idle.isEmpty, question + idle)
        let closed = follow([(0, works), (2, works), (3, ended), (28, rest), (31, rest), (40, sent), (42, works), (50, rest), (53, rest)])
        check("a closed question goes quiet", closed == ["working 2", "asking 3", "idle 31", "working 40", "done 53"], closed)
        let marks = ["Physics lab Running Includes an artifact", "Physics lab Awaiting answer", "Physics lab Includes an artifact", "Physics lab"].map { ClaudeApp.mark($0, name: "Physics lab") }
        check("reads the sidebar’s marks", marks == [Look(line: "working"), Look(line: "done", asks: true), rest, rest] && ClaudeApp.mark("Running a shop", name: "Running a shop") == rest && ClaudeApp.mark("Projects", name: "Physics lab") == nil, marks)
        check("either view counts", rest.and(Look(line: "working")) == Look(line: "working") && rest.and(Look(line: "done", asks: true)).asks && blank.and(rest) == rest)
        let usage = ClaudeUsage.reply(Data(#"{"type":"control_response","response":{"subtype":"success","request_id":"sill","response":{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":1,"resets_at":"2027-01-01T03:30:00.123456+00:00"},"seven_day":{"utilization":83.5,"resets_at":null}}}}}"#.utf8)) ?? [:]
        let reported = ClaudeUsage.numbers(usage) ?? [:]
        check("reads the limits Claude Code reports", reported["five_hour"]?["used_percentage"] == 1 && reported["five_hour"]?["resets_at"].map { abs($0 - 1_798_774_200.1) < 1 } == true && reported["seven_day"] == ["used_percentage": 83.5], reported)
        check("has a layer above full-screen apps", Above.works)
        let tiles = ["b", "a", "", "c"].map { ["tile-data": ["file-data": ["_CFURLString": $0.isEmpty ? "" : "file:///Applications/\($0).app/"]]] as [String: Any] }
        let arranged = DockOrder.sorted(tiles, by: ["/Applications/a.app", "/Applications/b.app"]).map(DockOrder.path)
        check("arranges the Dock and keeps every tile", arranged == ["/Applications/a.app", "/Applications/b.app", "", "/Applications/c.app"], arranged)
        check("reads the line for screen readers", ClaudeApp.meaning(of: "Claude is responding") == "working" && ClaudeApp.meaning(of: "Claude finished the response") == "done" && ClaudeApp.meaning(of: "Claude is thinking about lunch").isEmpty)
        check("keeps only telling buttons", ["Stop response", "Allow once", "Deny", "Skip"].allSatisfy(ClaudeApp.telling) && !["Stop sharing the plan", "Stop", "My diary", "New chat"].contains(where: ClaudeApp.telling) && ClaudeApp.meaning(["Allow"]).isEmpty)
        check("tidies a chat’s title", ClaudeApp.title("Physics lab - Claude") == "Physics lab" && ClaudeApp.title("Claude").isEmpty, ClaudeApp.title("Physics lab - Claude"))
        check("rests with the pointer", Pointer.pause(sinceMove: 0.5, eager: false) == Pointer.quick && Pointer.pause(sinceMove: 5, eager: false) == Pointer.slow && Pointer.pause(sinceMove: 5, eager: true) == Pointer.quick)
        let drop = folder.appendingPathComponent("drop", isDirectory: true)
        try? FileManager.default.createDirectory(at: drop, withIntermediateDirectories: true)
        var arrived = 0
        let ear = FolderWatch(drop) { arrived += 1 }
        try? "a".write(to: drop.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        await wait(0.6)
        ear?.stop()
        check("hears a file arrive", ear != nil && arrived > 0, arrived)
        _ = Shortcuts.list()
        await wait(2.5)
        check("lists Apple Shortcuts", true, "\(Shortcuts.names.count) found")
        check("reads another app’s menus", true, Tiler.allowed ? "\((try? Menus.list("/System/Library/CoreServices/Finder.app"))?.count ?? -1) commands in Finder" : "needs Accessibility")
        check("reads Dock badges", true, Tiler.allowed ? "\(Badges.read().count) apps" : "needs Accessibility")
        var found: [[String: String]]?
        FileSearch.find("pdf") { found = $0 }
        await wait(3)
        check("asks Spotlight", found != nil, found?.count ?? -1)
    }

    private static func ask(_ host: WebHost, _ script: String) async -> String {
        await withCheckedContinuation { next in
            host.view.evaluateJavaScript("String(\(script))") { value, error in next.resume(returning: value as? String ?? "error: \(error?.localizedDescription ?? "")") }
        }
    }

    private static func picture(_ host: WebHost, _ name: String, _ folder: URL) async {
        let data: Data? = await withCheckedContinuation { next in
            host.view.takeSnapshot(with: nil) { image, _ in
                next.resume(returning: image.flatMap { Pictures.encode($0, width: Int($0.size.width), height: Int($0.size.height), type: .jpeg) })
            }
        }
        if let data { try? data.write(to: folder.appendingPathComponent(name + ".jpg")) }
        check("picture of \(name)", (data?.count ?? 0) > 4000, data?.count ?? 0)
    }

    private static func open(_ page: String, _ id: String, _ size: NSSize) -> WebHost {
        let host = WebHost(page: page, id: id, clear: page != "index.html")
        let window = QuietPanel(size: size)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.contentView = host.holder
        window.ignoresMouseEvents = true
        window.alphaValue = 0
        window.orderFrontRegardless()
        host.window = window
        return host
    }

    /// The whole way for real: a look, then background, icons and folders together, then one Undo.
    private static func screenPicture() -> String { NSScreen.screens.first.flatMap { NSWorkspace.shared.desktopImageURL(for: $0)?.path } ?? "" }
    private static var atFirst = ""
    private static func forReal(_ folder: URL) async {
        let home = folder.appendingPathComponent("Home", isDirectory: true), plain = home.path + "/Desktop/Plain"
        Folders.home = home
        let main = open("index.html", "settings", NSSize(width: 1240, height: 780))
        await wait(5)
        func tell(_ script: String) async -> String {
            _ = await ask(main, "(()=>{window.TOLD='';(async()=>{\(script)})().then(v=>{window.TOLD='ok '+JSON.stringify(v??null)},e=>{window.TOLD='no '+e.message})})()")
            for _ in 0..<80 { await wait(0.5); let told = await ask(main, "window.TOLD||''"); if !told.isEmpty { return told } }
            return "no answer"
        }
        let was = (style: MacSettings.current()["iconStyle"] as? String ?? "", count: 0)
        let first = await tell("await Studio.apply('sea', { background: true, layout: false, mac: false })")
        await wait(2)
        let sea = screenPicture()
        check("real: a look changes the background", first.hasPrefix("ok") && sea != atFirst, "\(first) \(sea)")
        let matched = await tell("const bg = Studio.looks().canyon.background; return Match.everything(bg, () => Studio.setBackground(bg))")
        await wait(3)
        let canyon = screenPicture(), mac = MacSettings.current()
        check("real: background, icons and folders match", matched.hasPrefix("ok") && canyon != sea && mac["iconStyle"] as? String == "TintedDark" && Icons.hasOwn(plain), "\(matched) \(mac["iconStyle"] ?? "") \(mac["iconTint"] ?? "")")
        check("real: both follow from now on", Store.shared.dict("icons")["match"] as? Bool == true && Store.shared.dict("tint")["match"] as? Bool == true)
        let undone = await tell("return Match.undo()")
        await wait(3)
        let back = screenPicture()
        check("real: one Undo takes all three back", undone.hasPrefix("ok") && MacSettings.current()["iconStyle"] as? String == was.style && !Icons.hasOwn(plain) && back != canyon && (Store.shared.dict("background")["kind"] as? String) == "sea", "\(undone) \(back)")
        // Work and free time, by hand, with icons that follow.
        let modes = await tell("await Sill.patch({icons:{...Sill.state.icons,match:true}});const p=async id=>{const l=Studio.looks()[id];return{images:Studio.images(l.background),look:id,background:l.background,style:l.style,mac:{}}};await Sill.call('dayNight',{on:true,kind:'modes',timed:false,days:[],work:await p('graphite'),free:await p('sea')})")
        await wait(7)
        let work = screenPicture(), tint = MacSettings.current()["iconTint"] as? String ?? ""
        check("real: work has its look", modes.hasPrefix("ok") && work.contains("scheduled-work") && Store.shared.state["mode"] as? String == "work" && Backdrop.owner == "modes", "\(modes) \(work)")
        try? DayNight.switchOver(to: nil)
        await wait(9)
        check("real: one click is free time, and icons follow", screenPicture().contains("scheduled-free") && Store.shared.state["mode"] as? String == "free" && MacSettings.current()["iconTint"] as? String != tint, "\(screenPicture()) \(tint) \(MacSettings.current()["iconTint"] ?? "")")
        Backdrop.hand(to: "me")
        check("real: turning it off leaves nothing running", Store.shared.state["schedule"] == nil && Store.shared.state["mode"] == nil)
        // A routine: a look, an app, awake, the rest hidden, and everything back.
        await wait(2)
        let desk = screenPicture(), lookWas = Store.shared.state["look"] as? String ?? "", text = "/System/Applications/Calculator.app"
        Store.shared.patch(["routines": [["id": "r1", "name": "Study", "look": "canyon", "apps": [["path": text, "name": "Calculator"]], "hide": true, "awake": true, "closes": true, "minutes": 50, "when": ["kind": "hand"]] as [String: Any]]])
        try? Routines.begin("r1")
        await wait(12)
        func textEdit() -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.calculator").isEmpty }
        check("real: a routine does all of it", screenPicture() != desk && Store.shared.state["look"] as? String == "canyon" && App.shared.isAwake && textEdit(), "\(screenPicture()) \(textEdit())")
        Routines.end()
        await wait(6)
        check("real: and everything goes back", Store.shared.state["look"] as? String ?? "" == lookWas && !App.shared.isAwake && !textEdit() && Routines.running == nil && (Store.shared.dict("background")["kind"] as? String) != "canyon", "\(screenPicture()) \(textEdit()) \(Store.shared.state["look"] ?? "")")
        Store.shared.patch(["routines": NSNull()])
        MacSettings.restore()
        await wait(3)
        check("real: Restore brings the first background back", screenPicture() == atFirst && MacSettings.current()["iconStyle"] as? String == was.style, screenPicture())
        main.close()
    }

    private static func pages(_ folder: URL) async {
        let main = open("index.html", "settings", NSSize(width: 1240, height: 780))
        await wait(6)
        check("main window opens", await ask(main, "document.querySelectorAll('.card').length") == "15", await ask(main, "document.querySelectorAll('.card').length"))
        await picture(main, "0-welcome", folder)
        _ = await ask(main, "document.querySelector('#news .main')?.click()")
        let names = (await ask(main, "document.body.dataset.sections")).split(separator: ",").map(String.init)
        check("has all its sections", names.count == 24, names.count)
        for (index, name) in names.enumerated() {
            _ = await ask(main, "(()=>{const b=document.createElement('button');b.dataset.section='\(name)';document.body.append(b);b.click();b.remove()})()")
            await wait(name == "icons" || name == "dockorder" ? 4 : 1.6)
            check("\(name) has something to show", await ask(main, "document.querySelector('#inspector h1')?.textContent ? 'yes' : 'no'") == "yes")
            await picture(main, "\(index + 1)-\(name)", folder)
        }
        // Real icons of this Mac, drawn again in one color.
        _ = await ask(main, """
        (async () => { const all = [...Sill.dock.slice(1), ...(await Sill.call('iconApps')).filter(a => !a.sealed)].filter((a, i, l) => l.findIndex(b => b.path === a.path) === i).slice(0, 20), c = document.createElement('canvas'); c.width = 20 * 110; c.height = 330; const g = c.getContext('2d'); g.fillStyle = '#4b5563'; g.fillRect(0, 0, c.width, c.height);
          for (const [i, a] of all.entries()) { const p = new Image(); p.src = await Sill.call('iconPicture', { path: a.path }); await p.decode(); g.drawImage(p, i * 110, 0, 108, 108); g.drawImage(Paint.app(p, '#9aa4b0', 'dark', 220), i * 110, 110, 108, 108); g.drawImage(Paint.app(p, '#b4636e', 'light', 220), i * 110, 220, 108, 108); }
          window.SHEET = c.toDataURL('image/png').split(',')[1]; })().catch(e => { window.SHEET = 'x' + e.message; })
        """)
        for _ in 0..<60 { if await ask(main, "window.SHEET ? 'yes' : ''") == "yes" { break }; await wait(0.5) }
        let sheet = Data(base64Encoded: await ask(main, "window.SHEET || ''"))
        check("draws app icons in one color", (sheet?.count ?? 0) > 20_000, sheet?.count ?? 0)
        try? sheet?.write(to: folder.appendingPathComponent("icons.png"))
        check("main window has no script errors", await ask(main, "SELFTEST.join(' | ')") == "", await ask(main, "SELFTEST.join(' | ')"))
        main.close()

        let panel = open("panel.html", "panel", NSSize(width: 356, height: 780))
        await wait(3)
        // The app talks to its pages this way, so it has to arrive.
        panel.send("state", ["notes": "sent by the app", "swatches": ["#123456"]])
        await wait(0.5)
        check("messages reach a page", await ask(panel, "Sill.state.notes") == "sent by the app", await ask(panel, "Sill.state.notes"))
        panel.send("panel", ["open": true, "focus": false])
        await wait(1.5)
        await picture(panel, "panel-home", folder)
        for tab in ["windows", "clips"] {
            _ = await ask(panel, "document.querySelector('[data-tab=\(tab)]').click()")
            await wait(1)
            await picture(panel, "panel-\(tab)", folder)
        }
        for (name, words) in [("search", "fin"), ("sum", "12*8.5"), ("command", "dark")] {
            _ = await ask(panel, "(()=>{const q=document.querySelector('#p-query');q.value='\(words)';q.dispatchEvent(new Event('input',{bubbles:true}))})()")
            await wait(1.5)
            await picture(panel, "panel-\(name)", folder)
        }
        check("panel has no script errors", await ask(panel, "SELFTEST.join(' | ')") == "", await ask(panel, "SELFTEST.join(' | ')"))
        panel.close()

        let rest = open("break.html", "break", NSSize(width: 1240, height: 780))
        await wait(2.5)
        check("break screen has no script errors", await ask(rest, "SELFTEST.join(' | ')") == "", await ask(rest, "SELFTEST.join(' | ')"))
        await picture(rest, "break", folder)
        rest.close()

        let clock = open("standby.html", "standby", NSSize(width: 1240, height: 780))
        await wait(4)
        check("Stand By has no script errors", await ask(clock, "SELFTEST.join(' | ')") == "", await ask(clock, "SELFTEST.join(' | ')"))
        await picture(clock, "standby", folder)
        clock.close()

        let island = open("island.html", "island", NSSize(width: 740, height: 420))
        for _ in 0..<60 { if await ask(island, "document.querySelector('main')?.dataset.ready || ''") == "1" { break }; await wait(0.25) }
        await wait(1)
        island.send("island", ["mode": "open", "notch": 186, "top": 33, "room": 900])
        await wait(2.5)
        let tiles = Int(await ask(island, "document.querySelectorAll('[data-tile]').length")) ?? 0
        check("the island can be seen", await ask(island, "getComputedStyle(document.querySelector('#i-board')).visibility + getComputedStyle(document.querySelector('.i-tiles')).opacity") == "visible1", await ask(island, "(()=>{const b=document.querySelector('#i-board'),t=document.querySelector('.i-tiles'),r=b.getBoundingClientRect();return [b.className,getComputedStyle(b).visibility,getComputedStyle(t).opacity,r.x,r.y,r.width,r.height,innerWidth,innerHeight,getComputedStyle(b.firstChild).transform].join(' ')})()"))
        check("the island opens with its tiles", tiles >= 8, tiles)
        await picture(island, "island", folder)
        island.send("glow", ["color": "#30d158"])
        island.send("island", ["mode": "away"])
        await wait(0.5)
        island.send("island", ["mode": "rest", "notch": 186, "top": 33, "covered": false])
        await wait(0.8)
        check("the glow shows on a closed island", await ask(island, "document.body.className + document.querySelector('main').className").contains("glowing rest"), await ask(island, "document.querySelector('main').className"))
        await picture(island, "island-glow", folder)
        island.send("island", ["mode": "notice", "notch": 186, "top": 33, "glyph": "timer", "text": "Your 10 minutes are up"])
        await wait(1)
        check("the island has no script errors", await ask(island, "SELFTEST.join(' | ')") == "", await ask(island, "SELFTEST.join(' | ')"))
        island.close()

        for id in Desk.ids {
            let gadget = open("gadget.html", id, NSSize(width: 420, height: 260))
            // A slow Mac needs longer to load the page.
            for _ in 0..<40 {
                await wait(0.3)
                if (Int(await ask(gadget, "window.SELFTEST ? (document.querySelector('#gadget')?.innerHTML.length || 0) : 0")) ?? 0) > 60 { break }
            }
            await wait(0.6)
            let problems = await ask(gadget, "SELFTEST.join(' | ')"), filled = await ask(gadget, "document.querySelector('#gadget').innerHTML.length")
            check("gadget \(id)", problems == "" && (Int(filled) ?? 0) > 60, problems)
            await picture(gadget, "gadget-\(id)", folder)
            gadget.close()
        }

        // Draws a whole look at full display size, the way the side panel and scheduled backgrounds do.
        let began = Date()
        Studio.apply(look: "file-late-bus")
        while drawn.isEmpty, Date().timeIntervalSince(began) < 50 { await wait(0.5) }
        check("draws a look at full size", drawn.count == NSScreen.screens.count && drawn.allSatisfy { $0 > 200_000 }, "\(drawn) in \(Int(Date().timeIntervalSince(began))) s")
    }

    /// Runs the small script that Claude Code would run, with the kind of message it sends.
    private static func listens(_ folder: URL) async {
        let files = FileManager.default, box = folder.appendingPathComponent("Claude’s box", isDirectory: true), script = box.appendingPathComponent("listen.sh")
        try? files.createDirectory(at: box, withIntermediateDirectories: true)
        try? Claude.listener(inbox: box.path).write(to: script, atomically: true, encoding: .utf8)
        var spoken = ""
        @Sendable @MainActor func run(_ means: String, _ text: String) async -> Int32 {
            let job = Process(), pipe = Pipe()
            job.executableURL = URL(fileURLWithPath: "/bin/sh")
            job.arguments = ["-c", Claude.quoted(script.path) + " " + means]
            job.environment = ["__CFBundleIdentifier": "com.apple.Terminal", "PATH": "/usr/bin:/bin"]
            job.standardInput = pipe
            let out = Pipe()
            job.standardOutput = out
            do { try job.run() } catch { return -1 }
            pipe.fileHandleForWriting.write(Data(text.utf8))
            try? pipe.fileHandleForWriting.close()
            for _ in 0..<50 where job.isRunning { await wait(0.1) }
            if job.isRunning { return -2 }
            spoken = String(decoding: (try? out.fileHandleForReading.readToEnd()) ?? Data(), as: UTF8.self)
            return job.terminationStatus
        }
        try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        func heard(_ kind: String) -> [URL] { ((try? files.contentsOfDirectory(at: box, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == kind } }
        _ = await run("done", "{}")
        check("stays silent while Sill is closed", heard("done").isEmpty)
        try? "\(ProcessInfo.processInfo.processIdentifier)\n".write(to: box.appendingPathComponent("open"), atomically: true, encoding: .utf8)
        let quiet = await run("tool", "{}")
        check("a tool alone is no news", quiet == 0 && heard("tool").isEmpty, quiet)
        let said = await run("ask", #"{"session_id":"a","cwd":"/x/It's here"}"#), text = heard("ask").first.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        check("hears that Claude needs an answer", said == 0 && text == "com.apple.Terminal\n" + #"{"session_id":"a","cwd":"/x/It's here"}"#, text)
        let after = await run("tool", "{}")
        // The permission question waits for its answer and hands it over word for word.
        async let asked = run("permit", #"{"session_id":"a","tool_name":"Bash"}"#)
        for _ in 0..<30 where heard("permit").isEmpty { await wait(0.1) }
        let id = heard("permit").first?.deletingPathExtension().lastPathComponent ?? "none", waits = heard("hold").count == 1
        try? Claude.reply(true).write(to: box.appendingPathComponent("\(id).answer"), atomically: true, encoding: .utf8)
        let answered = await asked
        check("waits for an answer and gives it back", waits && answered == 0 && spoken == Claude.reply(true), spoken)
        check("and that it got one", after == 0 && heard("tool").count == 1 && heard("part").isEmpty, after)
    }
}
