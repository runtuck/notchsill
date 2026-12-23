// Test builds only (./build.sh uitest): lets tools/uitest drive the real app and read back what is on screen.

#if UITEST
import AppKit

@MainActor
enum UITest {
    private static var app: AppDelegate!
    static let fakeEvents: [DayEvent] = {
        let n = Date()
        func e(_ t: String, _ from: Double, _ len: Double, _ c: [Double], _ j: String?) -> DayEvent {
            DayEvent(id: t, title: t, start: n.addingTimeInterval(from * 60), end: n.addingTimeInterval((from + len) * 60), allDay: false, color: c, join: j.flatMap(URL.init))
        }
        return [e("Design review", 4, 30, [1, 0.45, 0.35], "https://meet.google.com/abc-defg-hij"), e("Lunch with Sam", 90, 60, [0.3, 0.7, 1], nil)]
    }()

    static func start(_ d: AppDelegate) {
        app = d
        DistributedNotificationCenter.default().addObserver(forName: .init("notchsill.test"), object: nil, queue: .main) { n in
            let command = (n.object as? String) ?? ""
            MainActor.assumeIsolated { run(command.split(separator: " ", maxSplits: 2).map(String.init)) }
        }
        print("ready \(ProcessInfo.processInfo.processIdentifier)")
        fflush(stdout)
    }

    private static func run(_ a: [String]) {
        guard let verb = a.first else { return }
        let hub = app.hub
        switch verb {
        case "state": state()
        case "shot": shot(a[1])
        case "set":
            var json = (try? JSONSerialization.jsonObject(with: JSONEncoder.notchsill.encode(hub.store.settings))) as? [String: Any] ?? [:]
            let value: Any = ["true": true, "false": false][a[2]] ?? a[2]
            json[a[1]] = value
            if let data = try? JSONSerialization.data(withJSONObject: json), let s = try? JSONDecoder.notchsill.decode(AppSettings.self, from: data) { hub.store.settings = s; app.settingsChanged() }
        case "hover": app.islands.islands[UInt32(a[1])!]?.pointer(inside: a[2] == "on")
        case "click": app.islands.islands[UInt32(a[1])!]?.clicked()
        case "frames": frames(UInt32(a[1])!)
        case "tab": hub.show(HubTab(rawValue: a[1])!)
        case "toggle": app.islands.toggle()
        case "events": hub.calendar.demoRun(a[1] == "on" ? fakeEvents : []); hub.store.settings.calendar = a[1] == "on"; app.settingsChanged()
        case "output": defer { fflush(stdout) }
            let name = a.dropFirst().joined(separator: " ")
            print("was \(hub.audio.currentDevice?.name ?? "?")")
            if let d = hub.audio.devices.first(where: { $0.name == name }) { hub.audio.select(d.id) }
        case "level": print("volume \(AudioOutput.volume() ?? -1) muted \(String(describing: AudioOutput.muted())) brightness \(Brightness.value() ?? -1)"); fflush(stdout)
        case "event-done": if let e = hub.calendar.soon { hub.calendar.dismiss(e) }
        case "key":
            let k: MediaKey = ["up": .volumeUp, "down": .volumeDown, "mute": .mute, "bup": .brightnessUp, "bdown": .brightnessDown][a[1]]!
            print("press", hub.levels.press(k, fine: false, quietToggle: false)); fflush(stdout)
        case "add": hub.shelf.add([URL(fileURLWithPath: a.dropFirst().joined(separator: " "))])
        case "clear": hub.shelf.clear()
        case "timer": if a[1] == "stop" { hub.timer.stop() } else if a[1] == "end" { hub.timer.finishNow() } else { hub.timer.start(Int(a[1])!) }
        case "ping": hub.alerts.show(a[1] == "low" ? .low(20) : a[1] == "plug" ? .plugged(64) : .headphones(name: "AirPods Pro", symbol: "airpods"))
        case "hide": // Knocks a panel off screen, as a bad wake does.
            app.islands.islands.values.first?.panel.orderOut(nil)
        case "wake": NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        case "settings": app.showSettings()
        case "welcome": app.showWelcome()
        case "closewin": NSApp.windows.filter { $0.styleMask.contains(.closable) }.forEach { $0.performClose(nil) }
        default: print("unknown \(verb)")
        }
    }

    /// How evenly the last motion was drawn, and the path it took.
    private static func frames(_ id: UInt32) {
        defer { fflush(stdout) }
        guard let i = app.islands.islands[id] else { print("no island"); return }
        let f = i.frames
        i.frames = []
        guard f.count > 2 else { print("frames \(f.count)"); return }
        let gaps = zip(f.dropFirst(), f).map { ($0.0 - $1.0) * 1000 }.filter { $0 < 200 }
        let sorted = gaps.sorted()
        print(String(format: "frames %d median %.1f ms p95 %.1f max %.1f", f.count, sorted[sorted.count / 2], sorted[Int(Double(sorted.count) * 0.95)], sorted.last!))
        print(f.enumerated().filter { $0.offset % 6 == 0 }.map { String(format: "%.0fx%.0f", $0.element.1.width, $0.element.1.height) }.joined(separator: " "))
    }

    private static func state() {
        let hub = app.hub
        var out: [String: Any] = [
            "tab": hub.tab.rawValue, "activity": "\(hub.activity)", "player": "\(hub.player.status)", "track": hub.player.track?.title ?? "",
            "playing": hub.player.playing, "art": hub.player.art != nil, "helper": Int(hub.player.helperPID ?? 0), "shelf": hub.shelf.items.count, "missing": hub.shelf.missing.count,
            "mirror": "\(hub.mirror.status)", "levelsActive": hub.levels.active, "repairs": app.islands.repairs, "dragging": hub.dragging,
            "position": hub.player.track?.position(at: Date()) ?? 0, "outputs": hub.audio.devices.map(\.name),
        ]
        out["islands"] = app.islands.islands.values.sorted { $0.model.screen.id < $1.model.screen.id }.map { i in
            ["screen": Int(i.model.screen.id), "notch": i.model.screen.notch != nil, "open": i.model.open, "healthy": i.healthy, "frame": NSStringFromRect(i.panel.frame),
             "target": NSStringFromRect(i.targetFrame), "key": i.panel.isKeyWindow, "window": i.panel.windowNumber] as [String: Any]
        }
        out["screens"] = Islands.screens().map { ["id": Int($0.id), "full": $0.fullScreen, "frame": NSStringFromRect($0.frame)] as [String: Any] }
        if let d = try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys]) { print(String(decoding: d, as: UTF8.self)); fflush(stdout) }
    }

    /// Pictures of Notchsill's own windows only (macOS allows that without Screen Recording).
    private static func shot(_ base: String) {
        for w in NSApp.windows where w.isVisible && w.frame.width > 60 && w.className != "NSStatusBarWindow" {
            guard let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
            v.cacheDisplay(in: v.bounds, to: rep)
            let name = "\(base)-\(w.title.isEmpty ? "w" : w.title.replacingOccurrences(of: " ", with: "-"))-\(w.windowNumber).png"
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: name))
            print("shot \(name)"); fflush(stdout)
        }
    }
}
#endif
