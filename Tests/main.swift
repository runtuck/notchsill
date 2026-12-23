// Unit tests for the pure core: display layout, what the closed notch shows, now playing messages, the agenda and Join
// links, volume steps and media keys, the shelf, the settings files and the update check. Run with ./build.sh test.

import CryptoKit
import Foundation

nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("FAIL line \(line): \(message)")
    }
}

// MARK: - Layout

let laptop = ScreenInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1800, height: 1169), notch: CGRect(x: 790, y: 1131, width: 221, height: 38), menuBarHeight: 39)
let below = ScreenInfo(id: 1, frame: CGRect(x: 386, y: -1169, width: 1800, height: 1169), notch: CGRect(x: 1177, y: -38, width: 221, height: 38), menuBarHeight: 39)
let external = ScreenInfo(id: 2, frame: CGRect(x: 1800, y: 200, width: 2560, height: 1440), notch: nil, menuBarHeight: 30)
let left = ScreenInfo(id: 3, frame: CGRect(x: -1080, y: -400, width: 1080, height: 1920), notch: nil, menuBarHeight: 24)
let every: [Activity] = [.none, .dropHint, .level(.volume), .level(.brightness), .event, .media, .song, .rest, .timer, .timerDone, .ping]

do {
    let f = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let l = CGRect(x: 0, y: 950, width: 663, height: 32), r = CGRect(x: 848, y: 950, width: 664, height: 32)
    check(ScreenInfo.notchRect(frame: f, safeTop: 32, left: l, right: r) == CGRect(x: 663, y: 950, width: 185, height: 32), "notch from the areas beside it")
    check(ScreenInfo.notchRect(frame: f, safeTop: 0, left: l, right: r) == nil, "no safe area, no notch")
    check(ScreenInfo.notchRect(frame: f, safeTop: 32, left: nil, right: nil) == nil, "no areas, no notch")
    check(ScreenInfo.notchRect(frame: f, safeTop: 32, left: l, right: CGRect(x: 663, y: 950, width: 849, height: 32)) == nil, "areas that touch, no notch")

    for s in [laptop, below, external, left] {
        var frames = every.map { Layout.closedFrame(s, $0) }
        frames.append(Layout.openFrame(s))
        for fr in frames {
            check(abs(fr.maxY - s.frame.maxY) < 0.001, "hangs from the top edge of display \(s.id)")
            check(fr.minX >= s.frame.minX && fr.maxX <= s.frame.maxX, "stays on display \(s.id)")
            check(fr.minX == fr.minX.rounded(), "whole points on display \(s.id): \(fr)")
            check(abs(fr.midX - Layout.centerX(s)) <= 1, "centered on display \(s.id)")
        }
    }
    check(Layout.closedSize(laptop, .none) == laptop.notch!.size, "idle is exactly the notch")
    check(Layout.closedSize(external, .none).height == Layout.edge, "idle without a notch is a thin strip")
    for a in every where a != .none {
        check(Layout.closedSize(laptop, a).width > laptop.notch!.width, "\(a) shows beside the notch")
        check(Layout.closedSize(laptop, a).height == laptop.notch!.height, "\(a) is no taller than the notch")
        check(Layout.closedSize(external, a).height <= 40, "\(a) fits the menu bar")
    }
    let tiny = ScreenInfo(id: 9, frame: CGRect(x: 0, y: 0, width: 600, height: 400), notch: nil, menuBarHeight: 24)
    check(Layout.openFrame(tiny).width <= 600, "the open panel fits a small display")
    check(Layout.same(CGRect(x: 943, y: -230, width: 688, height: 230), CGRect(x: 943.5, y: -230, width: 688, height: 230)), "macOS rounding a frame isn't a move")
    check(!Layout.same(CGRect(x: 943, y: -230, width: 688, height: 230), CGRect(x: 943, y: -260, width: 688, height: 230)), "a moved window is noticed")

    func ids(_ s: [ScreenInfo], _ c: DisplayChoice, _ over: FullScreenChoice = .never) -> [UInt32] { Layout.visible(s, where: c, over: over).map(\.id) }
    var full = laptop
    full.fullScreen = true
    check(ids([laptop, external], .all) == [1, 2], "every display")
    check(ids([laptop, external], .notchOnly) == [1], "only the notch")
    check(ids([external, left], .notchOnly) == [2], "lid closed: the main display instead of nothing")
    check(ids([full, external], .all) == [2], "a full-screen app hides that display's panel only")
    check(ids([full, external], .notchOnly) == [], "full screen on the notch display doesn't move it elsewhere")
    check(ids([full, external], .all, .quiet) == [1, 2] && ids([full, external], .all, .same) == [1, 2], "the notch works over full screen")
    check(AppSettings().inFullScreen == .live, "over full screen from the start")
    let old = try! JSONDecoder.notchsill.decode(AppSettings.self, from: Data(#"{"overFullScreen":false}"#.utf8))
    check(old.inFullScreen == .live, "also after updating from 1.0")
    for (was, now) in [("quiet", FullScreenChoice.live), ("same", .same), ("never", .never), ("odd", .live)] {
        let s = try! JSONDecoder.notchsill.decode(AppSettings.self, from: Data(#"{"fullScreen":"\#(was)"}"#.utf8))
        check(s.inFullScreen == now, "\(was) from 1.3 becomes \(now)")
        var chosen = s
        chosen.inFullScreen = .quiet
        let again = try! JSONDecoder.notchsill.decode(AppSettings.self, from: JSONEncoder.notchsill.encode(chosen))
        check(again.inFullScreen == .quiet, "and a new choice stays")
    }
    for a in every {
        check(Layout.activity(a, on: laptop, over: .quiet) == a, "\(a) shows on a desktop")
        check(Layout.activity(a, on: full, over: .same) == a, "\(a) shows over full screen if you want everything there")
        let brief = [.dropHint, .level(.volume), .level(.brightness), .timerDone, .ping].contains(a)
        check(Layout.activity(a, on: full, over: .quiet) == (brief ? a : .none), "\(a) over full screen, quietly")
        check(Layout.activity(a, on: full, over: .live) == (a == .rest ? .none : a), "\(a) over full screen by default")
    }
    var video = external
    video.fullScreen = true
    check(NotchMotion(Layout.pose(video, Layout.activity(.media, on: video, over: .quiet), open: false, hover: false)).shade < 0.02, "nothing is drawn over a video until you point")
    video.fullScreenApps = ["com.apple.TV"]
    for a in [Activity.media, .song] {
        check(Layout.activity(a, on: video, over: .live, player: "com.apple.TV") == .none, "\(a) stays off the film it belongs to")
        check(Layout.activity(a, on: video, over: .live, player: "com.apple.Music") == a, "\(a) from another app shows")
        check(Layout.activity(a, on: external, over: .live, player: "com.apple.TV") == a, "\(a) shows on the other display")
    }
    check(Layout.activity(.timer, on: video, over: .live, player: "com.apple.TV") == .timer, "the timer shows over a film")
    for a in every where a != .none { check(Layout.middle(a) >= 150, "\(a) has a notch's room between its sides without one") }
    check(ids([laptop, laptop], .all) == [1], "a mirrored display counts once")
    check(ids([ScreenInfo(id: 5, frame: .zero, notch: nil, menuBarHeight: 0)], .all) == [], "a display that is still waking up")
    check(ids([], .all) == [], "no displays")
}

do {
    check(Activity.pick(dragging: true, level: .volume, eventSoon: true, playing: true) == .dropHint, "a drag wins")
    check(Activity.pick(dragging: false, level: .volume, eventSoon: true, playing: true) == .level(.volume), "then volume")
    check(Activity.pick(dragging: false, level: nil, eventSoon: true, playing: true) == .event, "then the next event")
    check(Activity.pick(dragging: false, level: nil, eventSoon: false, playing: true) == .media, "then music")
    check(Activity.pick(dragging: false, level: nil, eventSoon: false, playing: false) == .none, "else nothing")
}

// MARK: - Motion

do {
    check(Activity.pick(dragging: false, level: nil, eventSoon: false, playing: true, title: true, rest: true) == .song, "music with its title")
    check(Activity.pick(dragging: false, level: nil, eventSoon: false, playing: false, title: true, rest: true) == .rest, "quiet items last")

    for s in [laptop, below, external, left] {
        for w in PanelWidth.allCases.map(\.points) {
            let c = Layout.canvas(s, width: w), f = Layout.openFrame(s, width: w)
            check(c.midX == Layout.centerX(s) && c.maxY == s.frame.maxY, "the canvas is centered on the notch of display \(s.id)")
            check(abs(c.minX - f.minX) <= 1 && c.size == f.size, "and the window covers it at \(w)")
            for a in every {
                for hover in [false, true] {
                    let p = Layout.pose(s, a, open: false, hover: hover, width: w)
                    check(p.width < c.width && p.height < 60, "\(a) fits on the canvas")
                    check(p.light == (hover ? 1 : 0), "lit only under the pointer")
                    if hover { check(p.height > Layout.pose(s, a, open: false, hover: false).height, "\(a) swells under the pointer") }
                    check(Layout.pose(s, a, open: false, hover: true, light: false) == Layout.pose(s, a, open: false, hover: false), "no hint when it's off")
                }
            }
        }
    }

    for feel in Feel.allCases {
        for s in [laptop, external] {
            let rest = Layout.pose(s, .none, open: false, hover: false), open = Layout.pose(s, .none, open: true, hover: false, width: 760)
            let room = Layout.canvas(s, width: 760)
            var m = NotchMotion(rest)
            check(!m.moving && m.shade < 0.02, "clear at rest")
            m.aim(at: open, feel: feel)
            check(m.pose.width == rest.width && m.shade == 1, "starts from exactly the notch")
            var time = 0.0, last = m.pose
            while m.moving && time < 5 {
                m.step(1.0 / 120)
                time += 1.0 / 120
                let p = m.pose
                check(p.width < room.width && p.height < room.height, "\(feel) stays inside the window")
                check(abs(p.width - last.width) < 45, "\(feel) never jumps")
                last = p
            }
            check(time < 1.6 && m.pose == open && m.contentOpacity == 1 && m.contentScale == 1, "\(feel) arrives in \(time) s")
            m.aim(at: rest, feel: feel)
            time = 0
            while m.moving && time < 5 { m.step(1.0 / 120); time += 1.0 / 120; check(m.pose.width >= 1 && m.pose.height >= 1, "never inside out") }
            check(time < 1.4 && m.pose == rest && m.shade < 0.02, "\(feel) goes back into the notch in \(time) s")
        }
    }

    // Changing its mind halfway: carries on from where it is, with the speed it has.
    let rest = Layout.pose(laptop, .none, open: false, hover: false), open = Layout.pose(laptop, .none, open: true, hover: false)
    var m = NotchMotion(rest)
    m.aim(at: open, feel: .smooth)
    for _ in 0 ..< 12 { m.step(1.0 / 120) }
    let mid = m.pose
    m.aim(at: rest, feel: .smooth)
    check(m.pose.width == mid.width && m.pose.height == mid.height, "turning around doesn't jump")
    m.step(1.0 / 120)
    check(m.pose.width > mid.width, "it slows down before it turns")

    // The same path at 60 and 120 frames a second, and after a hiccup.
    var a = NotchMotion(rest), b = NotchMotion(rest)
    a.aim(at: open, feel: .bouncy); b.aim(at: open, feel: .bouncy)
    for _ in 0 ..< 20 { a.step(1.0 / 120) }
    for _ in 0 ..< 10 { b.step(1.0 / 60) }
    check(abs(a.pose.width - b.pose.width) < 0.001 && abs(a.pose.height - b.pose.height) < 0.001, "frame rate doesn't change the motion")
    a = NotchMotion(rest)
    a.aim(at: open, feel: .smooth)
    a.step(0.5)
    check(a.pose.width < 400, "a pause doesn't skip the opening")
    a = NotchMotion(rest)
    a.aim(at: open, feel: .bouncy, reduceMotion: true)
    check(a.pose.width == open.width && a.contentOpacity == 0 && a.moving, "Reduce Motion: there at once, content fades in")
    a.finish()
    check(a.pose == open && !a.moving, "finish")
}

do {
    let r = CGRect(x: 100, y: 962, width: 220, height: 38)
    check(Layout.hits(r, CGPoint(x: 200, y: 1000)) && !r.contains(CGPoint(x: 200, y: 1000)), "the top row of pixels is part of the notch")
    check(!Layout.hits(r, CGPoint(x: 200, y: 961)) && !Layout.hits(r, CGPoint(x: 99, y: 980)), "beside and below it isn't")
}

do {
    for gap in [0.05, 0.2, 0.3, 0.45, 0.5] { check(!Layout.clickCounts(since: gap, doubleClick: 0.5), "a double click \(gap) s apart counts once") }
    check(Layout.clickCounts(since: 0.6, doubleClick: 0.5) && Layout.clickCounts(since: 100, doubleClick: 0.5), "a later click counts")
    check(!Layout.clickCounts(since: 0.3, doubleClick: 0.15), "however fast you set double clicks")
    check(Layout.takesClicks(small: true, pointerOn: false, dragging: false), "at rest the notch always takes clicks")
    check(Layout.takesClicks(small: false, pointerOn: true, dragging: false), "lit or open it takes clicks under the pointer")
    check(Layout.takesClicks(small: false, pointerOn: false, dragging: true), "and files dragged to it")
    check(!Layout.takesClicks(small: false, pointerOn: false, dragging: false), "but nothing around it is blocked")
}

// MARK: - Glass

do {
    var s = AppSettings()
    check(s.material == .black && !s.isGlass, "black unless you choose glass")
    s.material = .glass
    check(s.isGlass == AppSettings.glassExists, "glass where macOS has it")
    s.transparency = 0
    let dark = s.glassTint
    s.transparency = 1
    check(dark > 0.8 && s.glassTint > 0 && s.glassTint < 0.1, "from nearly black to nearly clear, never without a trace of tint")
    let wild = try! JSONDecoder.notchsill.decode(AppSettings.self, from: Data(#"{"transparency":7,"material":"wood","glassStyle":3}"#.utf8))
    check(wild.transparency == 1 && wild.material == .black && wild.glassStyle == .frosted, "nonsense in the file is ignored")
    var m = NotchMotion(Layout.pose(laptop, .none, open: false, hover: true))
    check(m.glassiness == 0, "the closed notch is black")
    m.aim(at: Layout.pose(laptop, .none, open: true, hover: false), feel: .smooth)
    while m.moving { m.step(1.0 / 120) }
    check(m.glassiness == 1, "the open panel is glass")
}

// MARK: - Fingers and focus

do {
    let rest = Layout.pose(laptop, .none, open: false, hover: true), open = Layout.pose(laptop, .none, open: true, hover: false)
    check(Layout.pulled(rest, by: 0) == rest, "no pull, no change")
    var last = rest.height
    for d in stride(from: 5.0, through: 200, by: 5) {
        let p = Layout.pulled(rest, by: d)
        check(p.height > last && p.height - rest.height < d, "gives, but less than the fingers move")
        last = p.height
    }
    check(last - rest.height < 42, "and never far")
    check(Layout.pulled(open, by: -30).height < open.height, "pushed up, the panel gets shorter")
    var m = NotchMotion(Layout.pose(laptop, .none, open: false, hover: false))
    m.aim(at: open, feel: .smooth)
    check(m.contentBlur == 14, "arrives out of focus")
    var before = m.contentBlur
    while m.moving { m.step(1.0 / 120); check(m.contentBlur <= before, "only gets sharper"); before = m.contentBlur }
    check(m.contentBlur == 0, "and ends sharp")
}

// MARK: - Choices

do {
    let k = Shortcut.standard
    check(k.title == "⌃⌥N" && k.usable, "the standard shortcut")
    check(Shortcut(key: 40, modifiers: 0x1B00, label: "K").title == "⌃⌥⇧⌘K", "marks in macOS's order")
    check(!Shortcut(key: 0, modifiers: 0, label: "A").usable && !Shortcut(key: 0, modifiers: 0x200, label: "A").usable, "a plain or shifted letter isn't a shortcut")
    check(Shortcut(key: 97, modifiers: 0, label: "F6").usable && !Shortcut(key: 45, modifiers: 0x1800, label: "").usable && !Shortcut(key: 900, modifiers: 0x1800, label: "N").usable, "function keys are, nonsense isn't")
    check(HubTab.order([.mirror, .mirror]) == [.mirror, .home, .shelf, .timer, .clips] && HubTab.order([]) == HubTab.allCases, "tab order is always complete")
}

// MARK: - Timer, power, headphones, clipboard

do {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    var c = Countdown(minutes: 5, now: t0)
    check(c.text(at: t0) == "5:00" && c.text(at: t0.addingTimeInterval(1)) == "4:59" && c.text(at: t0.addingTimeInterval(299.5)) == "0:01", "counts whole seconds")
    check(c.text(at: t0.addingTimeInterval(400)) == "0:00" && c.share(at: t0) == 1 && c.share(at: t0.addingTimeInterval(400)) == 0, "never below nothing")
    c.toggle(at: t0.addingTimeInterval(60))
    check(c.left(at: t0.addingTimeInterval(9000)) == 240, "paused, it waits")
    c.add(60, at: t0.addingTimeInterval(9000))
    check(c.left(at: t0) == 300 && c.total == 300, "a minute more while paused")
    c.toggle(at: t0.addingTimeInterval(10000))
    check(c.left(at: t0.addingTimeInterval(10100)) == 200, "and goes on from there")
    c.add(1e9, at: t0.addingTimeInterval(10100))
    check(c.left(at: t0.addingTimeInterval(10100)) == 10800, "at most three hours")
    check(Countdown(minutes: 0, now: t0).total == 60 && Countdown(minutes: 9999, now: t0).total == 10800, "sensible lengths")
    let back = try! JSONDecoder.notchsill.decode(Countdown.self, from: JSONEncoder.notchsill.encode(Countdown(minutes: 15, now: t0)))
    check(back.usable(at: t0.addingTimeInterval(100)) && !back.usable(at: t0.addingTimeInterval(901)) && !back.usable(at: t0.addingTimeInterval(-9999)), "goes on after an update, unless it ran out")

    check(PingRules.power(from: nil, to: Power(level: 5, plugged: false)) == nil, "nothing at launch")
    check(PingRules.power(from: Power(level: 50, plugged: false), to: Power(level: 50, plugged: true)) == .plugged(50), "plugged in")
    check(PingRules.power(from: Power(level: 50, plugged: true), to: Power(level: 51, plugged: true)) == nil, "charging on says nothing")
    check(PingRules.power(from: Power(level: 50, plugged: true), to: Power(level: 50, plugged: false)) == nil, "nor does unplugging")
    check(PingRules.power(from: Power(level: 21, plugged: false), to: Power(level: 20, plugged: false)) == .low(20), "20 percent")
    check(PingRules.power(from: Power(level: 20, plugged: false), to: Power(level: 19, plugged: false)) == nil, "once")
    check(PingRules.power(from: Power(level: 11, plugged: false), to: Power(level: 10, plugged: false)) == .low(10), "10 percent")
    check(PingRules.power(from: Power(level: 40, plugged: false), to: Power(level: 7, plugged: false)) == .low(7), "also after a long sleep")

    var a = Arrivals()
    check(a.update(["AirPods"], at: t0).isEmpty, "headphones already there at launch")
    check(a.update([], at: t0.addingTimeInterval(10)).isEmpty && a.update(["AirPods"], at: t0.addingTimeInterval(13)).isEmpty, "a short drop-out isn't a new connection")
    _ = a.update([], at: t0.addingTimeInterval(20))
    check(a.update(["AirPods", "Buds"], at: t0.addingTimeInterval(60)) == ["AirPods", "Buds"], "coming back later is")
    check(a.update(["AirPods", "Buds"], at: t0.addingTimeInterval(61)).isEmpty, "once")

    check(ClipRules.keeps(types: ["public.utf8-plain-text"], app: "com.apple.Notes"), "text is kept")
    for s in ClipRules.secret { check(!ClipRules.keeps(types: ["public.utf8-plain-text", s], app: nil), "\(s) isn't") }
    check(!ClipRules.keeps(types: ["public.utf8-plain-text"], app: "com.apple.Passwords") && !ClipRules.keeps(types: [], app: nil), "nor anything from a password app")
    check(ClipRules.preview(" a\n\t b\u{202E}c ") == "a b c" && ClipRules.preview(String(repeating: "x", count: 9999)).count == 200, "one clean line")
    check(ClipRules.preview("👩‍👩‍👧") == "👩‍👩‍👧", "emoji stay whole")
    check(ClipRules.fits([1, 1, 1], limit: 2) == 2 && ClipRules.fits([ClipRules.room, 1], limit: 9) == 1, "count and size limits")

    func pick(event: Bool = false, playing: Bool = false, timer: Bool = false, done: Bool = false, ping: Bool = false, level: LevelKind? = nil) -> Activity {
        Activity.pick(dragging: false, level: level, eventSoon: event, playing: playing, timer: timer, timerDone: done, ping: ping)
    }
    check(pick(playing: true, timer: true) == .timer && pick(event: true, timer: true) == .event, "a timer before music, after the next event")
    check(pick(event: true, done: true, ping: true) == .timerDone && pick(event: true, ping: true) == .ping && pick(done: true, level: .volume) == .level(.volume), "brief things first")
    let s = AppSettings()
    check(!s.clips && s.timers && s.alerts && s.tabs == [.home, .shelf, .mirror, .timer], "the clipboard is off until you turn it on")
    let odd = try! JSONDecoder.notchsill.decode(AppSettings.self, from: Data(#"{"timerLengths":[5,0,9999],"clipLimit":100000,"countdown":7}"#.utf8))
    check(odd.timerLengths == [5, 15, 25] && odd.clipLimit == 50 && odd.countdown == nil, "nonsense in the file")
}

// MARK: - Now playing

let now = Date(timeIntervalSince1970: 1_800_000_000)

func parse(_ s: String) -> PlayerMessage? { PlayerMessage.parse(Data(s.utf8), now: now) }

do {
    let line = #"{"kind":"track","title":"Slow\nMorning","artist":"A","album":"B","app":"com.apple.Music","playing":true,"duration":200,"elapsed":10,"rate":1,"stamp":1799999990}"#
    guard case .track(let t?)? = parse(line) else { check(false, "a track parses"); exit(1) }
    check(t.title == "Slow Morning", "one line title")
    check(t.position(at: now) == 20, "position moves on from the player's timestamp")
    check(t.position(at: now.addingTimeInterval(1000)) == 200, "never past the end")
    check(t.position(at: now.addingTimeInterval(-1000)) == 10, "a clock that went back doesn't rewind")
    var paused = t
    paused.playing = false
    check(paused.position(at: now) == 10, "paused stands still")
    var fast = t
    fast.rate = 2
    check(fast.position(at: now) == 30, "double speed")
    for stamp in ["0", "1900000000", "1700000000", "null", "\"x\""] {
        if case .track(let u?)? = parse(#"{"kind":"track","title":"T","playing":true,"elapsed":5,"duration":9,"stamp":\#(stamp)}"#) { check(u.stamp == now, "nonsense timestamp \(stamp) means now") }
        else { check(false, "timestamp \(stamp) parses") }
    }
    if case .track(let u?)? = parse(#"{"kind":"track","title":"T","duration":-5,"elapsed":1e99,"rate":"x"}"#) { check(u.duration == 0 && u.elapsed == 0 && u.rate == 0 && !u.playing, "odd numbers become 0") }
    else { check(false, "odd numbers parse") }
    if case .track(let u?)? = parse(#"{"kind":"track","title":"\#(String(repeating: "x", count: 5000))"}"#) { check(u.title.count == 300, "long titles are cut") } else { check(false, "long title parses") }
    check(parse(#"{"kind":"track","title":""}"#) == .track(nil), "no title, no track")
    check(parse(#"{"kind":"none"}"#) == .track(nil), "none")
    check(parse(#"{"kind":"ready"}"#) == .ready && parse(#"{"kind":"unavailable"}"#) == .unavailable, "status")
    check(parse(#"{"kind":"art","data":"aGk="}"#) == .art(Data("hi".utf8)), "art")
    check(parse(#"{"kind":"art","data":"%%%"}"#) == .art(nil) && parse(#"{"kind":"art"}"#) == .art(nil), "broken art is no art")
    for bad in ["", "{", "[]", "null", #"{"kind":7}"#, #"{"kind":"format disk"}"#, "\u{0}\u{1}"] { check(parse(bad) == nil, "ignored: \(bad)") }

    var b = LineBuffer(limit: 10)
    check(b.append(Data("ab".utf8)).isEmpty, "half a line waits")
    check(b.append(Data("c\nde\n\nf".utf8)) == [Data("abc".utf8), Data("de".utf8)], "lines come out whole")
    check(b.append(Data("0123456789ABC".utf8)).isEmpty, "too long: dropped")
    check(b.append(Data("still the long one\nok\n".utf8)) == [Data("ok".utf8)], "and the next line is fine")

    check(Clock.text(187) == "3:07" && Clock.text(3753) == "1:02:33" && Clock.text(-1) == "0:00" && Clock.text(.nan) == "0:00" && Clock.text(.infinity) == "0:00", "clock")
    check((0 ..< 6).compactMap { Backoff.delay(failures: $0) } == [1, 2, 5, 15, 60, 300] && Backoff.delay(failures: 6) == nil, "restarts slow down, then stop")
}

// MARK: - Agenda

var cal = Calendar(identifier: .gregorian)
cal.timeZone = TimeZone(identifier: "America/Denver")!
let noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 12))!

func event(_ id: String, _ from: Double, _ minutes: Double, allDay: Bool = false) -> DayEvent {
    DayEvent(id: id, title: id, start: noon.addingTimeInterval(from * 60), end: noon.addingTimeInterval((from + minutes) * 60), allDay: allDay, color: [], join: nil)
}

do {
    func up(_ e: [DayEvent]) -> (day: Date, events: [DayEvent]) { Agenda.upcoming(e, now: noon, calendar: cal) }
    let today = cal.startOfDay(for: noon), tomorrow = cal.date(byAdding: .day, value: 1, to: today)!
    let holiday = event("holiday", -720, 1440, allDay: true), past = event("past", -120, 60), on = event("on", -10, 30), later = event("later", 60, 30), next = event("next", 1300, 60)
    check(up([later, holiday, past, on, next]).events.map(\.id) == ["on", "later", "holiday"], "today: soonest first, all day last, past gone")
    check(up([past, holiday, next]).day == tomorrow && up([past, holiday, next]).events.map(\.id) == ["next"], "today done: tomorrow")
    check(up([holiday]).day == today && up([holiday]).events.count == 1, "only an all-day event left")
    check(up([]).day == today && up([]).events.isEmpty, "nothing")
    let overnight = event("overnight", 600, 300)
    check(up([overnight]).day == today, "an event over midnight counts today")

    func soon(_ e: [DayEvent], _ at: Double = 0, _ d: Set<String> = []) -> String? { Agenda.soon(e, now: noon.addingTimeInterval(at * 60), dismissed: d)?.id }
    let m = event("m", 10, 30)
    check(soon([m], -0.1) == nil && soon([m]) == "m" && soon([m], 14.9) == "m" && soon([m], 15) == nil, "from 10 minutes before to 5 after")
    check(soon([m], 0, ["m"]) == nil, "dismissed")
    check(soon([holiday]) == nil, "no countdown for all-day events")
    check(soon([event("short", -4, 3)]) == nil, "no countdown once it's over")
    check(soon([event("a", -4, 30), event("b", 1, 30)]) == "b", "the closest start wins")

    func change(_ e: [DayEvent], _ at: Double = 0) -> Double { Agenda.nextChange(e, now: noon.addingTimeInterval(at * 60), dismissed: [], calendar: cal).timeIntervalSince(noon) / 60 }
    check(change([]) == 720, "no events: midnight")
    check(change([event("m", 60, 30)]) == 50, "when the countdown starts")
    check(change([m], 0.5) == 1, "then each whole minute")
    check(change([m], 10) == 15, "then when it ends")
    check(change([m], 20) == 40, "then the event's end")
    var t = 0.0
    var wakes = 0
    while t < 720 && wakes < 1000 { let n = change([m, later, next], t); check(n > t, "always moves forward"); t = n; wakes += 1 }
    check(wakes < 40, "a day of events wakes the timer \(wakes) times")
    check(Agenda.countdown(to: noon.addingTimeInterval(61), now: noon) == "2m" && Agenda.countdown(to: noon.addingTimeInterval(60), now: noon) == "1m" && Agenda.countdown(to: noon, now: noon) == "now", "countdown")
}

do {
    func find(_ s: String...) -> String? { JoinLink.find(in: s.map { $0 })?.absoluteString }
    for ok in ["https://us02web.zoom.us/j/123?pwd=x", "https://meet.google.com/abc-defg-hij", "https://teams.microsoft.com/l/meetup-join/19%3a", "https://company.webex.com/meet/jo",
               "https://facetime.apple.com/join#v=1&p=x"] {
        check(find("Join here: \(ok) thanks") == ok, "found \(ok)")
    }
    for bad in ["http://zoom.us/j/1", "https://zoom.us.evil.com/j/1", "https://evilzoom.us/j/1", "https://evil.com/?u=https://zoom.us/j/1", "https://user@zoom.us/j/1", "https://zoom.us:8443/j/1",
                "https://zoom.us/pricing", "https://meet.google.com/", "file:///Applications", "javascript:alert(1)", "zoommtg://zoom.us/join?confno=1", ""] {
        check(find(bad) == nil, "refused \(bad)")
    }
    check(find("https://example.com/agenda", "https://zoom.us/j/9") == "https://zoom.us/j/9", "looks in every field")
    check(JoinLink.find(in: [nil, nil]) == nil, "no fields")
}

// MARK: - Volume keys

do {
    check(LevelStep.next(0.5, up: true, fine: false) == 0.5625 && LevelStep.next(0.5, up: false, fine: false) == 0.4375, "sixteenths")
    check(LevelStep.next(0.5, up: true, fine: true) == 0.515625, "quarter steps")
    check(LevelStep.next(0.51, up: true, fine: false) == 0.5625 && LevelStep.next(0.51, up: false, fine: false) == 0.5, "lands on whole steps")
    check(LevelStep.next(1, up: true, fine: false) == 1 && LevelStep.next(0, up: false, fine: false) == 0, "stays in range")
    var v = 0.0
    for _ in 0 ..< 16 { v = LevelStep.next(v, up: true, fine: false) }
    check(v == 1, "sixteen presses from silent to full")
    // Float rounding from the audio driver must not eat a press.
    v = Double(Float(0.4375) + 0.0000001)
    check(LevelStep.next(v, up: false, fine: false) == 0.375, "tolerates rounding")

    func key(_ code: Int, _ state: Int, _ subtype: Int = 8) -> (MediaKey, Bool)? { MediaKey.decode(subtype: subtype, data1: code << 16 | state << 8).map { ($0.key, $0.down) } }
    check(key(0, 0xA)! == (.volumeUp, true) && key(1, 0xB)! == (.volumeDown, false) && key(7, 0xA)! == (.mute, true), "volume keys")
    check(key(2, 0xA)! == (.brightnessUp, true) && key(3, 0xA)! == (.brightnessDown, true), "brightness keys")
    check(key(16, 0xA) == nil && key(4, 0xA) == nil && key(0, 0) == nil && key(0, 0xA, 1) == nil, "play, caps lock and other events are left alone")
}

// MARK: - Shelf

do {
    var items: [ShelfItem] = [], paths: [UUID: URL] = [:]
    func make(_ p: String) -> (url: URL, item: ShelfItem) { (URL(fileURLWithPath: p), ShelfItem(id: UUID(), name: p, bookmark: Data(), owned: false)) }
    check(ShelfRules.add([make("/a"), make("/b"), make("/a"), make("/x/../b")], to: &items, paths: &paths) == 0 && items.count == 2, "each file once")
    check(ShelfRules.add((0 ..< 70).map { make("/n\($0)") }, to: &items, paths: &paths) == 12 && items.count == ShelfRules.limit, "full at \(ShelfRules.limit)")
}

// MARK: - Files

MainActor.assumeIsolated {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notchsill-tests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    func mode(_ u: URL) -> Int? { (try? FileManager.default.attributesOfItem(atPath: u.path))?[.posixPermissions] as? Int }
    let s = Store(folder: dir)
    check(s.settings == AppSettings() && s.fileError == nil, "first run: defaults")
    check(!s.settings.calendar && !s.settings.levels, "nothing that needs a permission is on by itself")
    s.settings.calendar = true
    s.settings.hiddenCalendars = ["x"]
    s.save()
    check(Store(folder: dir).settings == s.settings, "settings survive a restart")
    check(mode(s.url) == 0o600 && mode(dir) == 0o700, "readable only by you")
    check(s.loadShelf()?.isEmpty == true, "no shelf yet")
    let item = ShelfItem(id: UUID(), name: "a", bookmark: Data([1, 2]), owned: true)
    s.saveShelf([item])
    check(s.loadShelf() == [item] && mode(s.shelfURL) == 0o600, "the shelf survives a restart")
    s.saveShelf([])
    check(!FileManager.default.fileExists(atPath: s.shelfURL.path), "an empty shelf leaves no file")
    try! Data("junk".utf8).write(to: s.shelfURL)
    check(s.loadShelf() == nil, "a broken shelf file is reported, not treated as empty")
    try! Data(#"{"music":false,"openOn":"telepathy","displays":3,"calendar":true,"new":1}"#.utf8).write(to: s.url)
    let p = Store(folder: dir).settings
    try! Data(#"{"openOn":"hover","closeDelay":-4,"corners":900,"eventLead":0,"tabOrder":["shelf","shelf"],"feel":"wobbly","accent":"blue","shortcut":{"key":0,"modifiers":0,"label":"A"}}"#.utf8).write(to: s.url)
    let o = Store(folder: dir).settings
    check(o.openWith == .click, "settings from 1.0 move to click to open")
    check(o.closeDelay == 0.1 && o.corners == 34 && o.eventLead == 1 && o.feel == .smooth && o.accent == .blue && o.shortcut == .standard && o.tabs == [.shelf, .home, .mirror, .timer], "out-of-range choices are put right")
    check(!p.music && p.calendar && p.openWith == .click && p.displays == .all, "unknown values fall back one by one")
    try! Data("not json".utf8).write(to: s.url)
    let b = Store(folder: dir)
    check(b.settings == AppSettings() && b.fileError != nil, "a broken file starts fresh and says so")
    check((try! FileManager.default.contentsOfDirectory(atPath: dir.path)).contains { $0.hasPrefix("settings-unreadable") }, "and is kept")
    try! Data("{}".utf8).write(to: s.url)
    chmod(s.url.path, 0)
    let r = Store(folder: dir)
    r.settings.music = false
    r.save()
    check(r.fileError != nil, "an unreadable file is reported")
    chmod(s.url.path, 0o600)
    check((try? String(contentsOf: s.url, encoding: .utf8)) == "{}", "and never overwritten")

    let quarter = DayEvent(id: "q", title: "q", start: noon.addingTimeInterval(900), end: noon.addingTimeInterval(1800), allDay: false, color: [], join: nil)
    check(Agenda.soon([quarter], now: noon, dismissed: []) == nil && Agenda.soon([quarter], now: noon, dismissed: [], lead: 900) == quarter, "the countdown starts when you choose")

    var t = AppSettings()
    t.timers = false
    check(t.tabs == [.home, .shelf, .mirror], "tabs")
    t.music = false
    check(t.tabs == [.shelf, .mirror], "no Home with nothing on it")
    t.calendar = true
    t.shelf = false
    t.mirror = false
    check(t.tabs == [.home], "calendar alone keeps Home")
}

// MARK: - Updates

do {
    check(Version("v1.2.3") == Version("1.2.3") && Version("1.2") == nil && Version("1.2.x") == nil && Version("1.2.-3") == nil, "versions")
    check(Version("1.10.0")! > Version("1.9.9")!, "numbers, not text")
    let base = "https://github.com/runtuck/notchsill/releases/"
    func json(tag: String = "v1.1.0", host: String? = nil, drop: String? = nil, extra: [String: Any] = [:]) -> Data {
        let names: [String] = ["Notchsill-1.1.0.zip", "Notchsill-1.1.0.zip.sha256", "Notchsill-1.1.0.zip.sig"].filter { $0 != (drop ?? "") }
        var o: [String: Any] = ["tag_name": tag, "html_url": base + "tag/" + tag,
                                "assets": names.map { ["name": $0, "browser_download_url": (host ?? base) + "download/v1.1.0/" + $0] }]
        o.merge(extra) { $1 }
        return try! JSONSerialization.data(withJSONObject: o)
    }
    check(ReleaseCheck.parse(json())?.version == Version("1.1.0"), "a release")
    check(ReleaseCheck.parse(json(host: "https://github.com/other/notchsill/releases/")) == nil, "another repository's files")
    check(ReleaseCheck.parse(json(drop: "Notchsill-1.1.0.zip.sig")) == nil, "no signature")
    check(ReleaseCheck.parse(json(tag: "latest")) == nil && ReleaseCheck.parse(json(extra: ["prerelease": true])) == nil && ReleaseCheck.parse(json(extra: ["draft": true])) == nil, "not a release")
    check(ReleaseCheck.isAllowedRedirect(URL(string: "https://release-assets.githubusercontent.com/x")) && !ReleaseCheck.isAllowedRedirect(URL(string: "https://evil.com/")) &&
          !ReleaseCheck.isAllowedRedirect(URL(string: "http://github.com/")), "redirects")
    let name = "Notchsill-1.1.0.zip", hash = String(repeating: "ab", count: 32)
    check(ReleaseCheck.checksum(from: "\(hash)  \(name)\n", fileName: name) == hash && ReleaseCheck.checksum(from: "\(hash)  Other.zip", fileName: name) == nil, "checksum line")
    let key = Curve25519.Signing.PrivateKey()
    let sig = try! key.signature(for: ReleaseCheck.signedMessage(fileName: name, sha256: hash)).base64EncodedString()
    let pub = key.publicKey.rawRepresentation.base64EncodedString()
    check(ReleaseCheck.verifySignature(sig, fileName: name, sha256: hash, publicKey: pub), "signature")
    check(!ReleaseCheck.verifySignature(sig, fileName: "Notchsill-1.1.1.zip", sha256: hash, publicKey: pub), "bound to the version")
    check(!ReleaseCheck.verifySignature(sig, fileName: name, sha256: hash), "another key is refused")
    check(ReleaseCheck.isDue(lastCheck: nil, now: now) && !ReleaseCheck.isDue(lastCheck: now.addingTimeInterval(-60), now: now) && ReleaseCheck.isDue(lastCheck: now.addingTimeInterval(-90_000), now: now), "daily")
}

print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
