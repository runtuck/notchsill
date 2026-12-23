// Snapshot builds only (./build.sh snapshot): renders the real views with demo data to PNGs, offscreen, for the README
// screenshots and the release video. Never part of a release build.

#if SNAPSHOT
import AppKit
import SwiftUI

struct Wallpaper: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.99, green: 0.66, blue: 0.36), Color(red: 0.80, green: 0.34, blue: 0.45), Color(red: 0.30, green: 0.18, blue: 0.45)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// One still of the notch. In the app the same shape and content are layers (Islands.swift).
struct StillNotch: View {
    let hub: Hub
    let model: IslandModel

    var body: some View {
        let p = Layout.pose(model.screen, model.activity, open: model.open, hover: model.hovering)
        let shape = NotchShape(flare: p.flare, radius: p.radius)
        ZStack(alignment: .top) {
            shape.fill(.black).shadow(color: .black.opacity(model.open ? 0.45 : 0), radius: 11, y: 5)
            Group { if model.open { OpenStage(hub: hub, model: model) } else { ClosedStage(hub: hub, model: model) } }.clipShape(shape)
            Capsule().fill(Theme.accent).frame(width: 30, height: 3).opacity(p.light).padding(.top, p.height - 6.5)
        }
        .frame(width: p.width, height: p.height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

@MainActor
enum Snapshot {
    /// The notch display Notchsill was measured on, and a display without one.
    static let laptop = ScreenInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1800, height: 1169), notch: CGRect(x: 789, y: 1131, width: 221, height: 38), menuBarHeight: 39)
    static let external = ScreenInfo(id: 2, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), notch: nil, menuBarHeight: 30)

    static let songs: [(String, String, [NSColor])] = [
        ("Slow Morning", "The Windowsills", [.init(srgbRed: 1, green: 0.62, blue: 0.30, alpha: 1), .init(srgbRed: 0.86, green: 0.25, blue: 0.42, alpha: 1)]),
        ("Paper Planes at Noon", "Ada & the Kites", [.init(srgbRed: 0.35, green: 0.78, blue: 0.95, alpha: 1), .init(srgbRed: 0.24, green: 0.32, blue: 0.86, alpha: 1)]),
        ("Night Bus Home", "Late Service", [.init(srgbRed: 0.62, green: 0.42, blue: 0.98, alpha: 1), .init(srgbRed: 0.16, green: 0.10, blue: 0.42, alpha: 1)]),
    ]

    /// A made-up album cover: a sun over hills.
    static func cover(_ i: Int) -> NSImage {
        let c = songs[i].2
        return NSImage(size: NSSize(width: 480, height: 480), flipped: false) { r in
            NSGradient(colors: c)!.draw(in: r, angle: -70)
            NSColor.white.withAlphaComponent(0.92).setFill()
            NSBezierPath(ovalIn: NSRect(x: [150, 250, 90][i], y: [170, 230, 250][i], width: [180, 120, 110][i], height: [180, 120, 110][i])).fill()
            for (k, a) in [0.30, 0.55].enumerated() {
                let hill = NSBezierPath()
                hill.move(to: .zero)
                hill.curve(to: NSPoint(x: 480, y: 90 - Double(k) * 30), controlPoint1: NSPoint(x: 130, y: 260 - Double(k) * 90), controlPoint2: NSPoint(x: 300, y: 10 + Double(k) * 120))
                hill.line(to: NSPoint(x: 480, y: 0))
                hill.close()
                c[1].blended(withFraction: a, of: .black)!.setFill()
                hill.fill()
            }
            return true
        }
    }

    static func track(_ i: Int, at: Double = 74, playing: Bool = true) -> Track {
        Track(title: songs[i].0, artist: songs[i].1, album: "Demo", app: "", playing: playing, duration: 214, elapsed: at, stamp: Date(), rate: 1)
    }

    static func file(_ symbol: String, _ color: NSColor, _ paper: Bool) -> NSImage {
        NSImage(size: NSSize(width: 128, height: 128), flipped: false) { r in
            let page = paper ? NSRect(x: 18, y: 4, width: 92, height: 120) : NSRect(x: 2, y: 16, width: 124, height: 96)
            (paper ? NSColor.white : color).setFill()
            NSBezierPath(roundedRect: page, xRadius: 10, yRadius: 10).fill()
            let conf = NSImage.SymbolConfiguration(pointSize: 44, weight: .semibold).applying(.init(paletteColors: [paper ? color : .white]))
            if let s = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(conf) {
                s.draw(in: NSRect(x: page.midX - s.size.width / 2, y: page.midY - s.size.height / 2, width: s.size.width, height: s.size.height))
            }
            return true
        }
    }

    static let files: [(String, NSImage)] = [
        ("Hero shot.png", file("photo.fill", .systemTeal, false)), ("Contract.pdf", file("doc.text.fill", .systemRed, true)),
        ("Teaser.mov", file("play.fill", .systemIndigo, false)), ("Budget.csv", file("chart.bar.fill", .systemGreen, true)),
    ]

    /// A drawn stand-in for the camera picture: nobody's face.
    static let face = NSImage(size: NSSize(width: 512, height: 288), flipped: false) { r in
        NSGradient(colors: [.init(srgbRed: 0.98, green: 0.80, blue: 0.58, alpha: 1), .init(srgbRed: 0.55, green: 0.50, blue: 0.72, alpha: 1)])!.draw(in: r, angle: -60)
        func oval(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: NSColor) { c.setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: y, width: w, height: h)).fill() }
        let skin = NSColor(srgbRed: 0.80, green: 0.55, blue: 0.40, alpha: 1), hair = NSColor(srgbRed: 0.16, green: 0.11, blue: 0.12, alpha: 1), shirt = NSColor(srgbRed: 0.13, green: 0.36, blue: 0.42, alpha: 1)
        oval(176, 92, 160, 176, hair)
        oval(116, -130, 280, 220, shirt)
        skin.setFill()
        NSBezierPath(roundedRect: NSRect(x: 234, y: 66, width: 44, height: 60), xRadius: 18, yRadius: 18).fill()
        oval(194, 92, 124, 148, skin)
        oval(190, 196, 132, 62, hair)
        oval(226, 164, 12, 15, .black)
        oval(274, 164, 12, 15, .black)
        NSColor.white.setStroke()
        let smile = NSBezierPath()
        smile.move(to: NSPoint(x: 232, y: 132))
        smile.curve(to: NSPoint(x: 280, y: 132), controlPoint1: NSPoint(x: 244, y: 114), controlPoint2: NSPoint(x: 268, y: 114))
        smile.lineWidth = 5
        smile.lineCapStyle = .round
        smile.stroke()
        return true
    }

    static func run() {
        NSApp.applicationIconImage = NSImage(contentsOfFile: "Source/icon.png")
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["NOTCHSILL_SNAPSHOT_DIR"] ?? "docs/snapshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("notchsill-snap-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = Store(folder: tmp)
        store.settings.onboarded = true
        store.settings.calendar = true
        store.settings.levels = true
        let hub = Hub(store: store)
        let nine = Calendar.current.date(bySettingHour: 9, minute: 56, second: 0, of: Date())!
        func e(_ t: String, _ from: Double, _ len: Double, _ c: [Double], _ j: String? = nil) -> DayEvent {
            DayEvent(id: t, title: t, start: nine.addingTimeInterval(from * 60), end: nine.addingTimeInterval((from + len) * 60), allDay: false, color: c, join: j.flatMap(URL.init))
        }
        let events = [e("Design review", 4, 30, [1, 0.45, 0.35], "https://meet.google.com/abc-defg-hij"), e("Lunch with Sam", 124, 60, [0.3, 0.7, 1]), e("Ship it", 304, 30, [0.4, 0.85, 0.5])]
        hub.calendar.demo(events, now: nine)
        hub.audio.demo([.init(id: 1, name: "MacBook Pro Speakers", symbol: "laptopcomputer"), .init(id: 2, name: "Headphones", symbol: "headphones")], current: 1)

        // The layers the video moves: content only, on a clear background, at 3x.
        let layers = out.appendingPathComponent("layers", isDirectory: true)
        try? FileManager.default.createDirectory(at: layers, withIntermediateDirectories: true)
        func open(_ name: String, _ s: ScreenInfo = laptop) {
            let size = Layout.openSize(s, width: store.settings.width.points)
            render(OpenView(hub: hub, screen: s).frame(width: size.width, height: size.height), width: size.width, dark: true, scale: 3, to: layers.appendingPathComponent("\(name).png"))
        }
        func closed(_ name: String, _ a: Activity, _ s: ScreenInfo = laptop) {
            let size = Layout.closedSize(s, a)
            render(ClosedView(hub: hub, screen: s, activity: a).frame(width: size.width, height: size.height), width: size.width, dark: true, scale: 3, to: layers.appendingPathComponent("\(name).png"))
        }
        for i in songs.indices {
            hub.player.demo(track(i), art: cover(i))
            open("home-\(i)")
            closed("media-\(i)", .media)
            closed("media-ext-\(i)", .media, external)
            write(cover(i), to: layers.appendingPathComponent("cover-\(i).png"))
        }
        // The same panel with other choices from Settings.
        store.settings.coverColors = false
        for (name, accent, width) in [("blue", Accent.blue, PanelWidth.regular), ("green", .green, .wide), ("pink", .pink, .compact)] {
            store.settings.accent = accent
            store.settings.width = width
            hub.player.demo(track(0), art: cover(0))
            open("look-\(name)")
        }
        store.settings.accent = .amber
        store.settings.width = .regular
        store.settings.coverColors = true
        hub.player.demo(track(0, playing: false), art: cover(0))
        open("home-paused")
        store.settings.calendar = false
        for (i, at) in [74.0, 150].enumerated() { hub.player.demo(track(0, at: at), art: cover(0)); open("music-\(i)") }
        hub.player.demo(track(1), art: cover(1))
        open("music-next")
        store.settings.calendar = true
        closed("event", .event)
        closed("event-ext", .event, external)
        store.settings.restLeft = .date
        store.settings.restRight = .time
        closed("rest-ext", .rest, external)
        store.settings.restLeft = .nothing
        store.settings.restRight = .nothing
        closed("drop", .dropHint)
        for step in 4 ... 12 {
            hub.levels.demo(LevelState(kind: .volume, value: Double(step) / 16))
            closed("volume-\(step)", .level(.volume))
            if step == 8 { closed("volume-ext", .level(.volume), external) }
            hub.levels.demo(LevelState(kind: .brightness, value: Double(step) / 16))
            closed("brightness-\(step)", .level(.brightness))
        }
        hub.levels.demo(nil)
        hub.show(.shelf)
        open("shelf-empty")
        hub.dropTarget = true
        open("shelf-target")
        hub.overAirDrop = true
        open("shelf-airdrop")
        hub.dropTarget = false
        hub.overAirDrop = false
        for n in 1 ... files.count { hub.shelf.demo(Array(files.prefix(n))); open("shelf-\(n)") }
        hub.dropTarget = true
        hub.overAirDrop = true
        open("shelf-4-airdrop")
        hub.dropTarget = false
        hub.overAirDrop = false
        for (n, f) in files.enumerated() { write(f.1, scale: 2, to: layers.appendingPathComponent("file-\(n).png")) }
        hub.mirror.demoImage = face
        hub.mirror.start()
        hub.show(.mirror)
        open("mirror")

        hub.show(.timer)
        open("timer-choose")
        var c = Countdown(minutes: 25, now: Date())
        c.end = Date().addingTimeInterval(1122)
        hub.timer.demo(c)
        open("timer-running")
        closed("timer", .timer)
        closed("timer-ext", .timer, external)
        c.toggle(at: Date())
        hub.timer.demo(c)
        open("timer-paused")
        hub.timer.demo(nil, done: true)
        open("timer-done")
        closed("timer-up", .timerDone)
        closed("timer-up-ext", .timerDone, external)
        hub.timer.demo(nil)
        for (name, p) in [("plugged", Ping.plugged(64)), ("low", .low(20)), ("headphones", .headphones(name: "AirPods Pro", symbol: "airpods"))] {
            hub.alerts.show(p)
            closed("ping-\(name)", .ping)
            closed("ping-\(name)-ext", .ping, external)
        }
        store.settings.clips = true
        hub.show(.clips)
        open("clips-empty")
        func clip(_ k: Clip.Kind, _ t: String, _ app: String, _ i: NSImage? = nil) -> Clip { Clip(kind: k, text: t, payload: [], thumb: i, app: app) }
        let clips = [clip(.text, "See you at the pier at 6, bring the blue umbrella", "Messages"), clip(.text, "https://github.com/runtuck/notchsill", "Safari"),
                     clip(.image, "Image, 1200 × 800", "Preview", cover(1)), clip(.file, "Contract.pdf", "Finder", files[1].1), clip(.text, "#FFB23E", "Notes")]
        hub.clips.demo(clips)
        open("clips")
        hub.clips.demo(clips, copied: clips[1].id)
        open("clips-copied")
        store.settings.clips = false

        // README pictures: the real panel on a drawn desktop.
        store.settings.calendar = true
        hub.show(.home)
        hub.player.demo(track(0), art: cover(0))
        func scene(_ name: String, height: CGFloat, open: Bool, _ activity: Activity = .media, hover: Bool = false) {
            let model = IslandModel(screen: laptop)
            model.open = open
            model.hovering = hover
            model.activity = activity
            model.shown = activity
            model.mounted = open
            render(StillNotch(hub: hub, model: model).frame(width: 900, height: height).background(Wallpaper()), width: 900, dark: true, to: out.appendingPathComponent("\(name).png"))
        }
        scene("screenshot-home", height: 270, open: true)
        scene("screenshot-hover", height: 90, open: false, .none, hover: true)
        scene("screenshot-music", height: 90, open: false)
        scene("screenshot-event", height: 90, open: false, .event)
        hub.levels.demo(LevelState(kind: .volume, value: 0.62))
        scene("screenshot-volume", height: 90, open: false, .level(.volume))
        hub.levels.demo(nil)
        hub.show(.shelf)
        hub.shelf.demo(files)
        scene("screenshot-shelf", height: 270, open: true)

        hub.timer.demo(c)
        c.toggle(at: Date())
        hub.timer.demo(c)
        scene("screenshot-timer", height: 90, open: false, .timer)
        hub.timer.demo(nil)
        hub.alerts.show(.headphones(name: "AirPods Pro", symbol: "airpods"))
        scene("screenshot-headphones", height: 90, open: false, .ping)
        store.settings.clips = true
        hub.show(.clips)
        hub.clips.demo(clips)
        scene("screenshot-clipboard", height: 270, open: true)

        if ProcessInfo.processInfo.environment["NOTCHSILL_CLICKS"] != nil { clicks(hub); copies(); rings(hub); return }
        if ProcessInfo.processInfo.environment["NOTCHSILL_ROUTES"] != nil { routes(hub); return }
        if ProcessInfo.processInfo.environment["NOTCHSILL_FULL"] != nil { fullScreen(hub); return }
        if let film = ProcessInfo.processInfo.environment["NOTCHSILL_FILM_DIR"] {
            hub.show(.home)
            self.film(hub, to: URL(fileURLWithPath: film, isDirectory: true))
        }

        // The windows.
        let actions = AppActions(hub: hub, updater: Updater(store: store))
        for dark in [false, true] {
            let sfx = dark ? "-dark" : ""
            for (page, height) in [(SettingsView.Page.contents, 1900.0), (.look, 800), (.behavior, 860), (.general, 560)] {
                render(SettingsView(app: actions, updater: actions.updater, page: page).frame(height: height), width: 540, dark: dark, to: out.appendingPathComponent("settings-\(page.rawValue.lowercased())\(sfx).png"))
            }
            render(WelcomeView(app: actions, hasNotch: true, openSettings: {}, close: {}).background(Color(nsColor: .windowBackgroundColor)), width: 480, dark: dark,
                   to: out.appendingPathComponent("welcome\(sfx).png"))
        }
        write(StatusIcon.image(dot: false), scale: 6, to: out.appendingPathComponent("status.png"))
        print("snapshots in \(out.path)")
    }

    /// Film strips of the real panel, drawn from its real layers, far off screen: opening, closing and pointing at it.
    /// Clicks every part of the notch and the tabs, in a window that is off every screen, through the same path as real clicks.
    static func clicks(_ hub: Hub) {
        let owner = Islands(hub: hub)
        var tried = 0, dead: [String] = []
        for (name, s) in [("notch", laptop), ("top", external)] {
            let screen = ScreenInfo(id: s.id, frame: s.frame.offsetBy(dx: -30000, dy: 0), notch: s.notch?.offsetBy(dx: -30000, dy: 0), menuBarHeight: s.menuBarHeight)
            let i = Island(screen: screen, hub: hub, owner: owner)
            i.show()
            var time = ProcessInfo.processInfo.systemUptime
            func click(_ p: CGPoint, count: Int = 1, after: Double = 1) {
                time += after
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    let e = NSEvent.mouseEvent(with: type, location: i.panel.convertPoint(fromScreen: p), modifierFlags: [], timestamp: time, windowNumber: i.panel.windowNumber,
                                               context: nil, eventNumber: tried, clickCount: count, pressure: type == .leftMouseDown ? 1 : 0)!
                    i.panel.sendEvent(e)
                }
                tried += 1
            }
            func settle() { for _ in 0 ..< 300 { i.advance(1.0 / 120) } }
            func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
            let top = screen.frame.maxY
            for lit in [false, true] {
                for count in [1, 2] {
                    let r = i.shapeOnScreen
                    for dy in stride(from: 0.0, to: min(r.height, 38) - 1, by: 3) {
                        for x in stride(from: r.minX + 1, through: r.maxX - 1, by: 18) {
                            i.model.hovering = lit
                            i.restyle(); settle()
                            // As a second click comes in real life: after a first one, in the same place.
                            if count == 2 { click(CGPoint(x: x, y: top - dy)); i.close(); settle(); i.model.hovering = lit; i.restyle(); settle() }
                            click(CGPoint(x: x, y: top - dy), count: count)
                            if !i.model.open { dead.append("\(name) open lit=\(lit) count=\(count) x=\(Int(x - Layout.centerX(screen))) y=\(dy)") }
                            i.close(); settle()
                        }
                    }
                }
            }
            // Open: the notch closes it, all the way up.
            let n = i.notchOnScreen
            for dy in [0.0, 1, 10, 30] {
                for x in [n.minX + 2, n.midX, n.maxX - 2] {
                    i.open(); settle()
                    click(CGPoint(x: x, y: top - dy))
                    if i.model.open { dead.append("\(name) close x=\(Int(x - n.midX)) y=\(dy)"); i.close() }
                    settle()
                }
            }
            // A double click opens it once, and a third click a moment later closes it.
            i.model.hovering = true
            i.restyle(); settle()
            click(CGPoint(x: n.midX, y: top - 10)); click(CGPoint(x: n.midX, y: top - 10), count: 2, after: 0.42)
            if !i.model.open { dead.append("\(name) a double click closed what it opened") }
            click(CGPoint(x: n.midX, y: top - 10), count: 3, after: 0.6)
            if i.model.open { dead.append("\(name) a later click did nothing"); i.close() }
            settle()
            // The tabs answer from the top edge of the screen down.
            // Held open, because the real pointer is somewhere else.
            owner.preview(true, near: nil)
            i.open(); settle(); wait(0.3)
            let left = i.shapeOnScreen.minX
            for dy in [0.0, 1, 4, 12, 24, 33] where dy < Layout.strip(screen) {
                for (tab, x) in [(HubTab.shelf, 72.0), (.home, 28), (.mirror, 113), (.timer, 150), (.clips, 186)] {
                    hub.tab = tab == .home ? .shelf : .home
                    wait(0.05)
                    click(CGPoint(x: left + x, y: top - dy)); wait(0.05)
                    if hub.tab != tab { dead.append("\(name) tab \(tab.rawValue) y=\(dy) stayed on \(hub.tab.rawValue)") }
                }
            }
            i.close(); settle(); i.discard()
        }
        print("clicks \(tried), ignored \(dead.count)")
        for (k, v) in Dictionary(grouping: dead, by: { $0.replacingOccurrences(of: #"x=-?\d+ "#, with: "", options: .regularExpression) }).sorted(by: { $0.key < $1.key }) { print("  ignored:", k, "(\(v.count) spots)") }
    }

    /// What each connected display would show right now with a timer running or music on, from the app's own code. Draws nothing.
    static func fullScreen(_ hub: Hub) {
        for screen in Islands.screens() {
            let i = Island(screen: ScreenInfo(id: screen.id, frame: screen.frame, notch: screen.notch, menuBarHeight: screen.menuBarHeight), hub: hub, owner: Islands(hub: hub))
            i.update(screen: screen)
            i.update(activity: .timer)
            print(screen.notch == nil ? "no notch:" : "notch:", screen.fullScreen ? "full screen, apps found: \(screen.fullScreenApps.count)" : "desktop",
                  "| timer:", i.model.activity, "| music from there:", Layout.activity(.media, on: screen, over: .live, player: screen.fullScreenApps.first),
                  "| music from elsewhere:", Layout.activity(.media, on: screen, over: .live, player: "example.player"),
                  "| only when pointed at:", Layout.activity(.timer, on: screen, over: .quiet))
            i.discard()
        }
    }

    /// Asks macOS which spots of the real panel it would send a click to, while it is at rest, lit, open and on its way back.
    /// `clicks` can't see this: it hands clicks to the window itself. On the connected displays, behind the wallpaper.
    static func routes(_ hub: Hub) {
        let owner = Islands(hub: hub)
        hub.store.settings.haptics = false
        var wrong = 0, asked = 0
        defer { Island.pointer = { NSEvent.mouseLocation } }
        for screen in Islands.screens() {
            let name = screen.notch == nil ? "no notch" : "notch", x = Layout.centerX(screen), top = screen.frame.maxY
            Island.pointer = { CGPoint(x: x, y: top - 500) }
            let i = Island(screen: screen, hub: hub, owner: owner)
            i.panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 5)
            i.show()
            func run(_ t: Double) { for _ in 0 ..< Int(t * 60) { RunLoop.main.run(until: Date().addingTimeInterval(1.0 / 60)); i.advance(1.0 / 60) } }
            func gets(_ p: CGPoint) -> Bool {
                var n = 0
                for _ in 0 ..< 300 {
                    n = NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: n)
                    if n == 0 || n == i.panel.windowNumber { break }
                }
                return n != 0
            }
            /// `takes`: whether the panel should get clicks here. Only what is well inside or outside counts, not the rounded corners.
            func check(_ state: String, takes: Bool = true) {
                let r = i.touchable
                var bad = 0, all = 0
                for dy in stride(from: 1.0, through: 230, by: 3) {
                    for dx in stride(from: -350.0, through: 350, by: 10) {
                        let p = CGPoint(x: x + dx, y: top - dy)
                        guard takes ? r.insetBy(dx: 1, dy: 0.5).contains(p) : true else { continue }
                        all += 1
                        if gets(p) != takes { bad += 1 }
                    }
                }
                asked += all
                wrong += bad
                print("routes: \(name), \(state): \(all - bad) of \(all) spots right")
            }
            run(0.4); check("at rest")
            Island.pointer = { CGPoint(x: x, y: top) }
            i.pointer(inside: true); run(0.034); check("just lit"); run(1); check("lit")
            i.open(); run(0.1); check("opening"); run(1.2); check("open")
            Island.pointer = { CGPoint(x: x, y: top - 500) }
            i.pointer(inside: false); run(0.034); check("open, pointer elsewhere", takes: false)
            Island.pointer = { CGPoint(x: x + 200, y: top - 100) }
            i.pointerMoved(); run(0.034); check("open, pointer back")
            Island.pointer = { CGPoint(x: x, y: top - 500) }
            i.close(); run(0.05); check("closing", takes: false)
            Island.pointer = { CGPoint(x: x, y: top) }
            run(0.05); check("closing, pointer back on it"); run(1); check("lit again")
            Island.pointer = { CGPoint(x: x, y: top - 500) }
            i.pointer(inside: false); run(1); check("at rest again")
            i.discard()
        }
        print("routes: \(asked) asked, \(wrong) wrong")
    }

    /// A real timer, a second long and silent, and a brief notice, from start to gone.
    static func rings(_ hub: Hub) {
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        hub.player.demo(nil, art: nil)
        hub.store.settings.calendar = false
        hub.calendar.demo([], now: Date())
        hub.store.settings.timerSound = false
        hub.alerts.show(.plugged(64))
        var seen = ["\(hub.activity)"]
        wait(3.5); seen.append("\(hub.activity)")
        hub.timer.start(5); seen.append("\(hub.activity)")
        hub.timer.finishNow(); wait(1.4); seen.append("\(hub.activity)")
        hub.closed(); hub.opened(); seen.append(hub.tab.rawValue)
        hub.settled(); seen.append("\(hub.activity)")
        hub.audio.set(on: false)
        print("rings: \(seen.joined(separator: " ")), saved \(String(describing: hub.store.settings.countdown))")
        print("outputs:", AudioOutput.outputs().map { "\($0.symbol) \($0.headphones)" })
    }

    /// The clipboard history against a pasteboard of its own, never yours.
    static func copies() {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        let c = Clips(board: pb)
        var bad: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { bad.append(what) } }
        func put(_ types: [NSPasteboard.PasteboardType: Data]) {
            pb.clearContents()
            let i = NSPasteboardItem()
            for (t, d) in types { i.setData(d, forType: t) }
            pb.writeObjects([i])
            c.look()
        }
        func text(_ s: String) -> [NSPasteboard.PasteboardType: Data] { [.string: Data(s.utf8)] }
        put(text("before"))
        c.set(on: true, limit: 5)
        c.look()
        check(c.items.isEmpty, "what was there before it was on is kept")
        put(text("one\n two"))
        check(c.items.map(\.text) == ["one two"], "a copy isn't kept")
        put(text("hunter2").merging([.init("org.nspasteboard.ConcealedType"): Data([1])]) { a, _ in a })
        check(c.items.count == 1, "a concealed copy is kept")
        put([.rtf: Data("{\\rtf1 hi}".utf8), .string: Data("hi".utf8)])
        put(text("three"))
        put(text("one\n two"))
        check(c.items.map(\.text) == ["one two", "three", "hi"], "a repeat moves up")
        c.copy(c.items[2])
        check(pb.string(forType: .string) == "hi" && pb.data(forType: .rtf) != nil, "copying again loses formatting")
        c.look()
        check(c.items.count == 3, "its own copy is new")
        put([.png: NSBitmapImageRep(data: cover(0).tiffRepresentation!)!.representation(using: .png, properties: [:])!])
        check(c.items.first?.kind == .image && c.items.first?.thumb != nil, "a picture isn't kept")
        put([.fileURL: URL(fileURLWithPath: "/Applications").dataRepresentation])
        check(c.items.first?.text == "Applications" && c.items.first?.kind == .file, "a file isn't kept")
        put([.string: Data(count: ClipRules.most + 1)])
        check(c.items.first?.text == "Applications", "a huge copy is kept")
        put(text("  \n "))
        check(c.items.first?.text == "Applications", "an empty copy is kept")
        for i in 0 ..< 9 { put(text("n\(i)")) }
        check(c.items.map(\.text) == ["n8", "n7", "n6", "n5", "n4"], "the limit")
        c.set(on: false, limit: 5)
        check(c.items.isEmpty, "off keeps them")
        print("copies: \(bad.isEmpty ? "ok" : bad.joined(separator: "; "))")
    }

    static func film(_ hub: Hub, to url: URL) {
        let owner = Islands(hub: hub)
        for (name, s, material) in [("notch", laptop, Material.black), ("top", external, .black), ("glass", laptop, .glass)] {
            hub.store.settings.material = material
            defer { hub.store.settings.material = .black }
            let screen = ScreenInfo(id: s.id, frame: s.frame.offsetBy(dx: -30000, dy: 0), notch: s.notch?.offsetBy(dx: -30000, dy: 0), menuBarHeight: s.menuBarHeight)
            let i = Island(screen: screen, hub: hub, owner: owner)
            i.show()
            let act: [(String, () -> Void)] = [("1-hover", { i.model.hovering = true; i.restyle() }), ("2-open", { i.open() }), ("3-close", { i.close() }),
                                               ("4-music", { i.update(activity: .media) }), ("5-open", { i.open() }), ("6-close", { i.close() })]
            for (step, go) in act {
                go()
                RunLoop.main.run(until: Date().addingTimeInterval(0.12))
                var shots: [NSImage] = []
                for f in 0 ..< 9 {
                    let c = i.stage, size = CGSize(width: 740, height: 260)
                    let img = NSImage(size: size, flipped: false) { r in
                        guard let g = NSGraphicsContext.current?.cgContext else { return false }
                        NSGradient(colors: [.systemOrange, .systemPurple])!.draw(in: r, angle: -60)
                        // Placed by its spot on the screen, so a sideways jump of the window would show.
                        let w = c.window!.frame
                        g.translateBy(x: w.minX - Layout.centerX(screen) + size.width / 2, y: w.minY - screen.frame.maxY + size.height)
                        c.layer!.render(in: g)
                        return true
                    }
                    shots.append(NSImage(data: img.tiffRepresentation!)!)
                    print(name, step, f, String(format: "%.1f x %.1f out %.2f", i.pose.width, i.pose.height, i.pose.out), NSStringFromRect(c.window!.frame.offsetBy(dx: 30000, dy: 0)))
                    for _ in 0 ..< (f < 6 ? 5 : 12) { i.advance(1.0 / 120) }
                }
                for _ in 0 ..< 200 { i.advance(1.0 / 120) }
                let sheet = NSImage(size: NSSize(width: 740 * 3, height: 260 * 3), flipped: false) { _ in
                    for (n, s) in shots.enumerated() { s.draw(in: NSRect(x: (n % 3) * 740, y: (2 - n / 3) * 260, width: 736, height: 256)) }
                    return true
                }
                write(sheet, scale: 0.6, to: url.appendingPathComponent("\(name)-\(step).png"))
            }
            // What one frame costs the app, with the panel's real content in it.
            var costs: [Double] = []
            for n in 0 ..< 6 {
                n % 2 == 0 ? i.open() : i.close()
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                for _ in 0 ..< 40 {
                    let t = CACurrentMediaTime()
                    i.advance(1.0 / 120)
                    CATransaction.flush()
                    costs.append((CACurrentMediaTime() - t) * 1000)
                }
            }
            costs.sort()
            print(name, String(format: "cost per frame: median %.2f ms, p99 %.2f, worst %.2f, of 8.33 available at 120 Hz", costs[costs.count / 2], costs[costs.count * 99 / 100], costs.last!))
            i.discard()
        }
    }

    static func render<V: View>(_ view: V, width: CGFloat, dark: Bool, scale: CGFloat = 2, to url: URL) {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light).environment(\.controlActiveState, .key))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let h = max(host.fittingSize.height, 1)
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: width, height: h), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: width, height: h)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        host.layoutSubtreeIfNeeded()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(h * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    static func write(_ image: NSImage, scale: CGFloat = 1, to url: URL) {
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
