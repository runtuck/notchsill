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
            let size = Layout.openSize(s)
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
        hub.player.demo(track(0, playing: false), art: cover(0))
        open("home-paused")
        store.settings.calendar = false
        for (i, at) in [74.0, 150].enumerated() { hub.player.demo(track(0, at: at), art: cover(0)); open("music-\(i)") }
        hub.player.demo(track(1), art: cover(1))
        open("music-next")
        store.settings.calendar = true
        closed("event", .event)
        closed("event-ext", .event, external)
        closed("drop", .dropHint)
        for step in 4 ... 12 {
            hub.levels.demo(LevelState(kind: .volume, value: Double(step) / 16))
            closed("volume-\(step)", .level(.volume))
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

        // README pictures: the real panel on a drawn desktop.
        store.settings.calendar = true
        hub.show(.home)
        hub.player.demo(track(0), art: cover(0))
        func scene(_ name: String, height: CGFloat, open: Bool, _ activity: Activity = .media) {
            let model = IslandModel(screen: laptop)
            model.open = open
            model.activity = activity
            model.size = open ? Layout.openSize(laptop) : Layout.closedSize(laptop, activity)
            render(IslandView(hub: hub, model: model).frame(width: 900, height: height).background(Wallpaper()), width: 900, dark: true, to: out.appendingPathComponent("\(name).png"))
        }
        scene("screenshot-home", height: 270, open: true)
        scene("screenshot-music", height: 90, open: false)
        scene("screenshot-event", height: 90, open: false, .event)
        hub.levels.demo(LevelState(kind: .volume, value: 0.62))
        scene("screenshot-volume", height: 90, open: false, .level(.volume))
        hub.levels.demo(nil)
        hub.show(.shelf)
        hub.shelf.demo(files)
        scene("screenshot-shelf", height: 270, open: true)

        // The windows.
        let actions = AppActions(hub: hub, updater: Updater(store: store))
        for dark in [false, true] {
            let sfx = dark ? "-dark" : ""
            render(SettingsView(app: actions, updater: actions.updater).frame(height: 1420), width: 540, dark: dark, to: out.appendingPathComponent("settings\(sfx).png"))
            render(WelcomeView(app: actions, hasNotch: true, openSettings: {}, close: {}).background(Color(nsColor: .windowBackgroundColor)), width: 480, dark: dark,
                   to: out.appendingPathComponent("welcome\(sfx).png"))
        }
        write(StatusIcon.image(dot: false), scale: 6, to: out.appendingPathComponent("status.png"))
        print("snapshots in \(out.path)")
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
