// What the notch looks like, closed and open.

import AppKit
import SwiftUI

enum Theme {
    /// Lamplight on a window sill.
    static let brand = Color(red: 0xFF / 255, green: 0xB2 / 255, blue: 0x3E / 255)
    /// The highlight color you picked for the notch.
    @MainActor static weak var hub: Hub?
    @MainActor static var accent: Color { hub?.accent ?? brand }
    /// The brand color, dark enough for text and controls on a light window.
    static let accentDeep = Color(red: 0xC2 / 255, green: 0x6A / 255, blue: 0x00 / 255)
    /// On glass, whatever is behind shows through: quiet text is a little less quiet there.
    @MainActor private static var glass: Bool { hub?.store.settings.isGlass == true }
    @MainActor static var card: Color { .white.opacity(glass ? 0.13 : 0.08) }
    @MainActor static var dim: Color { .white.opacity(glass ? 0.82 : 0.62) }
    @MainActor static var faint: Color { .white.opacity(glass ? 0.66 : 0.42) }
}

/// Flat along the top with small outward curves where it meets the screen edge, and rounded corners below, like the notch.
struct NotchShape: Shape {
    var flare: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, radius) }
        set { flare = newValue.first; radius = newValue.second }
    }

    /// Corners that ease into their curve, like the hardware's and macOS's own, instead of starting it abruptly.
    func path(in r: CGRect) -> Path {
        let f = min(flare, r.width / 4, r.height / 2)
        let c = max(min(radius, (r.width - 2 * f) / 2 / Self.reach, (r.height - f) / Self.reach), 0)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addCurve(to: CGPoint(x: r.minX + f, y: r.minY + f), control1: CGPoint(x: r.minX + f * 0.62, y: r.minY), control2: CGPoint(x: r.minX + f, y: r.minY + f * 0.38))
        corner(&p, at: CGPoint(x: r.minX + f, y: r.maxY), from: CGVector(dx: 0, dy: -1), to: CGVector(dx: 1, dy: 0), c)
        corner(&p, at: CGPoint(x: r.maxX - f, y: r.maxY), from: CGVector(dx: -1, dy: 0), to: CGVector(dx: 0, dy: -1), c)
        p.addLine(to: CGPoint(x: r.maxX - f, y: r.minY + f))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.minY), control1: CGPoint(x: r.maxX - f, y: r.minY + f * 0.38), control2: CGPoint(x: r.maxX - f * 0.62, y: r.minY))
        p.closeSubpath()
        return p
    }

    /// How far along each edge a corner of radius 1 begins.
    static let reach: CGFloat = 1.52866

    /// `from` and `to` point from the corner along the edge it arrives on and the one it leaves on.
    private func corner(_ p: inout Path, at o: CGPoint, from a: CGVector, to b: CGVector, _ r: CGFloat) {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + (a.dx * x + b.dx * y) * r, y: o.y + (a.dy * x + b.dy * y) * r) }
        p.addLine(to: at(Self.reach, 0))
        p.addCurve(to: at(0.63149, 0.07491), control1: at(1.08849, 0), control2: at(0.86841, 0))
        p.addCurve(to: at(0.07491, 0.63149), control1: at(0.37282, 0.16906), control2: at(0.16906, 0.37282))
        p.addCurve(to: at(0, Self.reach), control1: at(0, 0.86841), control2: at(0, 1.08849))
    }
}

/// What sits beside the closed notch, on the still canvas: the moving shape uncovers it.
struct ClosedStage: View {
    let hub: Hub
    let model: IslandModel

    var body: some View {
        ZStack(alignment: .top) {
            if model.shown != .none {
                ClosedView(hub: hub, screen: model.screen, activity: model.shown)
                    .id(model.shown)
                    .melts()
            }
        }
        .animation(Move.melt, value: model.shown)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .modifier(NotchStyle())
    }
}

/// The open panel's content, at its full size from the start: the moving shape makes room for it.
struct OpenStage: View {
    let hub: Hub
    let model: IslandModel

    var body: some View {
        let size = Layout.openSize(model.screen, width: hub.store.settings.width.points)
        ZStack(alignment: .top) {
            if model.mounted { OpenView(hub: hub, screen: model.screen).frame(width: size.width, height: size.height) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .modifier(NotchStyle())
    }
}

struct NotchStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.ignoresSafeArea().environment(\.colorScheme, .dark).tint(Theme.accent)
    }
}

// MARK: - Closed

struct ClosedView: View {
    let hub: Hub
    let screen: ScreenInfo
    let activity: Activity

    var body: some View {
        let wing = Layout.wing(activity, notch: screen.notch != nil)
        HStack(spacing: 0) {
            left.frame(width: wing)
            Group {
                if let notch = screen.notch { Color.clear.frame(width: notch.width) }
                else { middle.frame(width: Layout.middle(activity)) }
            }
            right.frame(width: wing)
        }
        .padding(.horizontal, Layout.flare)
        .frame(height: Layout.strip(screen))
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var left: some View {
        switch activity {
        case .none: EmptyView()
        case .dropHint: Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 13)).foregroundStyle(Theme.accent)
        case .media: Cover(image: hub.player.art, size: 22, radius: 5)
        case .song:
            HStack(spacing: 7) {
                Cover(image: hub.player.art, size: 22, radius: 5)
                if screen.notch != nil {
                    Text(hub.player.track?.title ?? "").font(.system(size: 11, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.leading, screen.notch == nil ? 0 : 8)
        case .rest: RestView(item: hub.store.settings.restLeft, battery: hub.battery)
        case .timer: TimerRing(timer: hub.timer, line: 2.5).frame(width: 15, height: 15)
        case .timerDone:
            HStack(spacing: 5) {
                Bounce(symbol: "bell.fill").foregroundStyle(Theme.accent)
                Text("Time’s up").fixedSize()
            }
            .font(.system(size: 11.5, weight: .medium))
        case .ping: PingLeft(ping: hub.alerts.ping)
        case .event:
            if let e = hub.calendar.soon {
                HStack(spacing: 5) {
                    Capsule().fill(Color(rgb: e.color)).frame(width: 3, height: 14)
                    Text(screen.notch == nil ? "Next" : e.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                }
                .padding(.leading, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .level(let kind):
            HStack(spacing: 6) {
                Image(systemName: LevelIcon.name(hub.levels.shown ?? LevelState(kind: kind, value: 0)))
                    .font(.system(size: 13, weight: .medium)).frame(width: 20)
                    .contentTransition(.symbolEffect(.replace)).animation(.snappy(duration: 0.2), value: LevelIcon.name(hub.levels.shown ?? LevelState(kind: kind, value: 0)))
                Text(kind == .volume ? "Volume" : "Brightness").font(.system(size: 11, weight: .medium)).lineLimit(1).fixedSize()
            }
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var middle: some View {
        switch activity {
        case .dropHint: Text("Drop it here").font(.system(size: 12, weight: .medium))
        case .media, .song: Text(hub.player.track?.title ?? "").font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.horizontal, 4)
        case .event: Text(hub.calendar.soon?.title ?? "").font(.system(size: 12, weight: .medium)).lineLimit(1).padding(.horizontal, 4)
        default: Color.clear
        }
    }

    @ViewBuilder private var right: some View {
        switch activity {
        case .none: EmptyView()
        case .dropHint: Image(systemName: "chevron.compact.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
        case .media, .song:
            Bars(color: hub.musicColor, moving: hub.player.playing && hub.store.settings.animateBars).frame(width: 18, height: 14)
                .frame(maxWidth: .infinity, alignment: activity == .song && screen.notch != nil ? .trailing : .center)
                .padding(.trailing, activity == .song && screen.notch != nil ? 11 : 0)
        case .rest: RestView(item: hub.store.settings.restRight, battery: hub.battery)
        case .timer: TimerText(timer: hub.timer).font(.system(size: 12, weight: .semibold)).foregroundStyle(hub.timer.running?.paused == nil ? Theme.accent : Theme.dim)
        case .timerDone: Text("\(Int((hub.timer.last?.total ?? 0) / 60)) min").font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(Theme.dim)
        case .ping: PingRight(ping: hub.alerts.ping)
        case .event:
            if let e = hub.calendar.soon {
                HStack(spacing: 4) {
                    if e.join != nil { Image(systemName: "video.fill").font(.system(size: 9)) }
                    Text(Agenda.countdown(to: e.start, now: hub.calendar.now)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .contentTransition(.numericText(countsDown: true)).animation(.smooth(duration: 0.3), value: hub.calendar.now)
                }
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 8)
            }
        case .level:
            let s = hub.levels.shown
            LevelBar(value: s?.muted == true ? 0 : s?.value ?? 0).frame(height: 5).padding(.trailing, 10).padding(.leading, 4)
                .accessibilityValue(s?.muted == true ? "Muted" : "\(Int(((s?.value ?? 0) * 100).rounded())) percent")
        }
    }
}

/// The time, the date or the battery, beside a notch with nothing else to say.
struct RestView: View {
    let item: RestItem
    let battery: Battery

    var body: some View {
        Group {
            switch item {
            case .nothing: Color.clear
            case .time: TimelineView(.everyMinute) { Text($0.date.formatted(date: .omitted, time: .shortened)) }
            case .date: TimelineView(.everyMinute) { Text($0.date.formatted(.dateTime.weekday(.abbreviated).day())) }
            case .battery:
                if let level = battery.level {
                    HStack(spacing: 3) {
                        Image(systemName: battery.symbol).font(.system(size: 13)).foregroundStyle(level <= 20 && !battery.charging ? .red : .white)
                        Text("\(level)%")
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Battery \(level) percent")
                }
            }
        }
        .font(.system(size: 11.5, weight: .medium)).monospacedDigit().lineLimit(1).fixedSize()
    }
}

enum LevelIcon {
    static func name(_ s: LevelState) -> String {
        switch s.kind {
        case .brightness: s.value < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            s.muted || s.value <= 0.001 ? "speaker.slash.fill" : s.value < 0.34 ? "speaker.wave.1.fill" : s.value < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        }
    }
}

struct LevelBar: View {
    let value: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Capsule().fill(.white).frame(width: value <= 0 ? 0 : max(g.size.height, g.size.width * min(value, 1)))
            }
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.9), value: value)
    }
}

/// Four bars beside the notch while music plays. The window server animates them, up to 60 times a second, so Notchsill itself
/// does no work for them; they stand still with Reduce Motion or Low Power Mode on.
struct Bars: NSViewRepresentable {
    let color: NSColor
    let moving: Bool

    func makeNSView(context: Context) -> BarsView { BarsView() }
    func updateNSView(_ v: BarsView, context: Context) { v.set(color: color, moving: moving) }
}

final class BarsView: NSView {
    private let bars = (0 ..< 4).map { _ in CALayer() }
    private var moving = false
    private var wanted = false
    private static let heights: [CGFloat] = [0.45, 0.9, 0.65, 0.35]
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        bars.forEach { $0.anchorPoint = CGPoint(x: 0.5, y: 0.5); layer?.addSublayer($0) }
        for (center, name) in [(NotificationCenter.default, Notification.Name.NSProcessInfoPowerStateDidChange),
                               (NSWorkspace.shared.notificationCenter, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)] {
            tokens.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }))
        }
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toWindow w: NSWindow?) {
        super.viewWillMove(toWindow: w)
        if w == nil { tokens.forEach { $0.0.removeObserver($0.1) }; tokens = [] }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Animations are dropped when a layer leaves the screen.
        moving = false
        refresh()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let gap: CGFloat = 2, w = (bounds.width - gap * 3) / 4
        for (i, b) in bars.enumerated() {
            b.bounds = CGRect(x: 0, y: 0, width: w, height: bounds.height * Self.heights[i])
            b.position = CGPoint(x: w / 2 + CGFloat(i) * (w + gap), y: bounds.midY)
            b.cornerRadius = w / 2
        }
        CATransaction.commit()
    }

    func set(color: NSColor, moving: Bool) {
        bars.forEach { $0.backgroundColor = color.cgColor }
        wanted = moving
        refresh()
    }

    private func refresh() {
        let go = wanted && window != nil && !ProcessInfo.processInfo.isLowPowerModeEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard go != moving else { return }
        moving = go
        for (i, b) in bars.enumerated() {
            b.removeAllAnimations()
            guard go else { continue }
            let a = CAKeyframeAnimation(keyPath: "transform.scale.y")
            a.values = [[1, 0.45, 1.3, 0.7, 1], [0.6, 1.05, 0.4, 0.9, 0.6], [1.2, 0.5, 0.9, 1.35, 1.2], [0.8, 1.7, 1, 2.1, 0.8]][i]
            a.duration = [1.1, 0.9, 1.25, 1.0][i]
            a.repeatCount = .infinity
            a.calculationMode = .cubic
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            b.add(a, forKey: "bounce")
        }
    }
}

struct Cover: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                    .frame(width: size, height: size)
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
            } else {
                ZStack {
                    Theme.card
                    Image(systemName: "music.note").font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(Theme.faint)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .animation(Move.melt, value: image.map(ObjectIdentifier.init))
        .accessibilityHidden(true)
    }
}

extension Color {
    init(rgb: [Double]) {
        self = rgb.count == 3 ? Color(.sRGB, red: rgb[0], green: rgb[1], blue: rgb[2]) : .gray
    }
}

// MARK: The timer, power and headphones

/// The time left, one step a second, on the second.
struct TimerText: View {
    let timer: TimerModel

    var body: some View {
        let c = timer.running ?? timer.last
        TimelineView(.periodic(from: (c?.end ?? .now).addingTimeInterval(-(c?.total ?? 0)), by: c?.paused == nil && timer.running != nil ? 1 : 3600)) { t in
            Text(timer.running?.text(at: max(t.date, .now)) ?? "0:00").monospacedDigit().lineLimit(1).fixedSize()
        }
        .accessibilityLabel("Timer")
    }
}

/// The share of the time that is left, closing in on nothing.
struct TimerRing: View {
    let timer: TimerModel
    let line: CGFloat

    var body: some View {
        let c = timer.running
        TimelineView(.periodic(from: (c?.end ?? .now).addingTimeInterval(-(c?.total ?? 0)), by: c != nil && c?.paused == nil ? 1 : 3600)) { t in
            let k = c?.share(at: max(t.date, .now)) ?? 0
            ZStack {
                Circle().stroke(.white.opacity(0.18), lineWidth: line)
                Circle().trim(from: 0, to: k).stroke(Theme.accent, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.3), value: k)
            }
            .opacity(c?.paused == nil ? 1 : 0.55)
        }
        .accessibilityHidden(true)
    }
}

/// A symbol that hops once as it arrives.
struct Bounce: View {
    let symbol: String
    @State private var on = false

    var body: some View {
        Image(systemName: symbol).symbolEffect(.bounce, value: on).onAppear { on = true }
    }
}

struct PingLeft: View {
    let ping: Ping?

    var body: some View {
        HStack(spacing: 6) {
            switch ping {
            case .plugged: Bounce(symbol: "bolt.fill").foregroundStyle(.green); Text("Plugged in")
            case .low: Bounce(symbol: "exclamationmark.triangle.fill").foregroundStyle(.red); Text("Low battery")
            case .headphones(let name, let symbol): Bounce(symbol: symbol).foregroundStyle(Theme.accent); Text(name)
            case nil: EmptyView()
            }
        }
        .font(.system(size: 11.5, weight: .medium)).lineLimit(1)
        .padding(.leading, 10).padding(.trailing, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PingRight: View {
    let ping: Ping?

    var body: some View {
        Group {
            switch ping {
            case .plugged(let l): BatteryFill(level: l, color: .green)
            case .low(let l): BatteryFill(level: l, color: .red)
            case .headphones: Text("Connected").foregroundStyle(Theme.dim)
            case nil: EmptyView()
            }
        }
        .font(.system(size: 11.5, weight: .medium)).lineLimit(1).fixedSize()
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// A battery that fills up to its level.
struct BatteryFill: View {
    let level: Int
    let color: Color
    @State private var full = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(spacing: 5) {
            Text("\(level)%").monospacedDigit()
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous).stroke(.white.opacity(0.45), lineWidth: 1)
                    RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: max(2, 19 * CGFloat(min(level, 100)) / 100 * (full || still ? 1 : 0))).padding(2)
                }
                .frame(width: 23, height: 12)
                Capsule().fill(.white.opacity(0.45)).frame(width: 1.5, height: 4)
            }
        }
        .onAppear { withAnimation(.smooth(duration: 0.9).delay(0.15)) { full = true } }
        .accessibilityElement()
        .accessibilityLabel("\(level) percent")
    }
}

// MARK: - Open

struct OpenView: View {
    let hub: Hub
    let screen: ScreenInfo
    @Namespace private var pill

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(hub.store.settings.tabs, id: \.self) { tab in
                    TabButton(symbol: symbol(tab), title: tab.title, badge: tab == .shelf ? hub.shelf.items.count : 0, selected: hub.tab == tab, pill: pill) { hub.show(tab) }
                }
                Spacer()
                TabButton(symbol: "gearshape.fill", title: "Settings", badge: 0, selected: false, pill: pill) { hub.closePanel(); hub.openSettings() }
            }
            .padding(.horizontal, 20)
            .frame(height: Layout.strip(screen))
            .animation(Move.travel, value: hub.tab)
            .animation(Move.travel, value: hub.shelf.items.count)
            ZStack {
                switch hub.tab {
                case .home: HomeView(hub: hub).melts()
                case .shelf: ShelfView(hub: hub).melts()
                // The camera's picture is drawn by the system: it fades, it doesn't blur.
                case .mirror: MirrorView(hub: hub).transition(.opacity)
                case .timer: TimerView(hub: hub).melts()
                case .clips: ClipsView(hub: hub).melts()
                }
            }
            .animation(Move.melt, value: hub.tab)
            .padding(EdgeInsets(top: 8, leading: 22, bottom: 16, trailing: 22))
            .frame(height: Layout.openBody)
        }
        .foregroundStyle(.white)
        .background(alignment: .bottomLeading) {
            // A little of the song's color on the sill, fading out well before the edges.
            let on = hub.store.settings.glow && hub.tab == .home && hub.store.settings.music && hub.player.art != nil
            RadialGradient(colors: [Color(nsColor: hub.musicColor).opacity(0.30), .clear], center: UnitPoint(x: 0.24, y: 0.62), startRadius: 0, endRadius: 210)
                .opacity(!on ? 0 : hub.player.playing ? 1 : 0.55)
                .animation(.smooth(duration: 0.5), value: on)
                .animation(.smooth(duration: 0.5), value: hub.player.playing)
                .animation(.smooth(duration: 0.5), value: hub.musicColor)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func symbol(_ t: HubTab) -> String {
        switch t { case .home: "house.fill"; case .shelf: "tray.full.fill"; case .mirror: "web.camera.fill"; case .timer: "timer"; case .clips: "doc.on.clipboard.fill" }
    }
}

struct TabButton: View {
    let symbol: String
    let title: String
    let badge: Int
    let selected: Bool
    let pill: Namespace.ID
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                if badge > 0 { Text("\(badge)").font(.system(size: 11, weight: .semibold)).monospacedDigit().contentTransition(.numericText()).transition(.scale(scale: 0.5).combined(with: .opacity)) }
            }
            .foregroundStyle(selected ? Theme.accent : hover ? .white : Theme.dim)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background {
                Capsule().fill(.white.opacity(hover && !selected ? 0.08 : 0))
                // One pill for all the tabs: it slides to the one you pick.
                if selected { Capsule().fill(.white.opacity(0.13)).matchedGeometryEffect(id: "pill", in: pill) }
            }
            .animation(Move.hover, value: hover)
            // Clickable from the edge of the screen down, not just on the pill.
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.88))
        .onHover { hover = $0 }
        .help(title)
        .accessibilityLabel(badge > 0 ? "\(title), \(badge) \(badge == 1 ? "file" : "files")" : title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct RoundButton: View {
    let symbol: String
    let title: String
    var size: CGFloat = 15
    var frame: CGFloat = 32
    /// Which way the symbol jumps when clicked.
    var push: CGFloat = 0
    let action: () -> Void
    @State private var hover = false
    @State private var clicks = 0

    var body: some View {
        Button { clicks += 1; action() } label: {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .animation(.snappy(duration: 0.22), value: symbol)
                .nudge(push, trigger: clicks)
                .frame(width: frame, height: frame)
                .background(HoverDisc(on: hover))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle(scale: 0.84))
        .onHover { hover = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

// MARK: Home

struct HomeView: View {
    let hub: Hub
    /// The music needs about 290 points; the events share what each width has left.
    static let agenda: [PanelWidth: CGFloat] = [.compact: 188, .regular: 216, .wide: 270]

    var body: some View {
        let s = hub.store.settings
        HStack(spacing: 18) {
            if s.music { MusicView(hub: hub).frame(maxWidth: .infinity) }
            if s.music && s.calendar { Rectangle().fill(.white.opacity(0.10)).frame(width: 1) }
            if s.calendar { AgendaView(hub: hub).frame(maxWidth: s.music ? Self.agenda[s.width] : .infinity) }
        }
    }
}

struct MusicView: View {
    let hub: Hub

    var body: some View {
        let p = hub.player
        if let t = p.track {
            HStack(spacing: 16) {
                // Sits back a little while paused.
                Button { p.openPlayer() } label: { Cover(image: p.art, size: 116, radius: 14) }
                    .buttonStyle(PressStyle(scale: 0.95))
                    .scaleEffect(t.playing ? 1 : 0.92)
                    .animation(.spring(response: 0.42, dampingFraction: 0.72), value: t.playing)
                    .help("Open the player")
                    .accessibilityLabel("Open the player")
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 6) {
                        ZStack(alignment: .topLeading) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                Text(t.artist.isEmpty ? t.album : t.artist).font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
                            }
                            .id(t.id)
                            .melts()
                        }
                        .animation(Move.melt, value: t.id)
                        .help([t.title, t.artist, t.album].filter { !$0.isEmpty }.joined(separator: "\n"))
                        Spacer(minLength: 0)
                        OutputMenu(audio: hub.audio)
                    }
                    Spacer(minLength: 4)
                    Scrubber(player: p, track: t, color: hub.musicColor)
                    Spacer(minLength: 2)
                    HStack(spacing: 14) {
                        Spacer(minLength: 0)
                        RoundButton(symbol: "backward.fill", title: "Previous", push: -4) { p.previous() }
                        RoundButton(symbol: t.playing ? "pause.fill" : "play.fill", title: t.playing ? "Pause" : "Play", size: 21, frame: 38) { p.toggle() }
                        RoundButton(symbol: "forward.fill", title: "Next", push: 4) { p.next() }
                        Spacer(minLength: 0)
                    }
                }
                .frame(height: 122)
            }
        } else {
            VStack(spacing: 7) {
                Image(systemName: "music.note").font(.system(size: 24, weight: .medium)).foregroundStyle(Theme.faint)
                Text(p.status == .unavailable ? "Can’t see what’s playing" : "Nothing playing").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.dim)
                Text(p.status == .unavailable ? "This version of macOS doesn’t share it." : "Play something in any app and it shows up here.")
                    .font(.system(size: 11)).foregroundStyle(Theme.faint).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct OutputMenu: View {
    let audio: AudioOutput
    @State private var hover = false

    var body: some View {
        Menu {
            Section("Sound Output") {
                ForEach(audio.devices) { d in
                    Button { audio.select(d.id) } label: {
                        if d.id == audio.current { Label(d.name, systemImage: "checkmark") } else { Label(d.name, systemImage: d.symbol) }
                    }
                }
            }
        } label: {
            Image(systemName: audio.currentDevice?.symbol ?? "hifispeaker").font(.system(size: 13, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .tint(.white)
        .fixedSize()
        .frame(width: 26, height: 26)
        .background(HoverDisc(on: hover))
        .onHover { hover = $0 }
        .help("Sound output: \(audio.currentDevice?.name ?? "none")")
        .accessibilityLabel("Sound output")
    }
}

struct Scrubber: View {
    let player: NowPlaying
    let track: Track
    let color: NSColor
    @State private var drag: Double?
    @State private var hover = false

    var body: some View {
        // Four small steps a second, too small to see one by one. Only while the panel is open and something plays.
        TimelineView(.periodic(from: track.stamp, by: track.playing && drag == nil ? 0.25 : 3600)) { context in
            let now = drag ?? track.position(at: context.date)
            let k = track.duration > 0 ? min(max(now / track.duration, 0), 1) : 0
            let held = drag != nil
            VStack(spacing: 3) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(Color(nsColor: color)).frame(width: max(k > 0 ? 4 : 0, g.size.width * k))
                    }
                    .frame(height: held ? 10 : hover ? 7 : 5)
                    .animation(held ? Move.press : Move.travel, value: held)
                    .animation(Move.travel, value: hover)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag = min(max($0.location.x / g.size.width, 0), 1) * track.duration }
                        .onEnded { _ in if let d = drag { player.seek(to: d) }; drag = nil }, including: track.duration > 0 ? .all : .none)
                }
                .frame(height: 12)
                .onHover { hover = $0 && track.duration > 0 }
                HStack {
                    Text(Clock.text(now))
                    Spacer()
                    Text(track.duration > 0 ? Clock.text(track.duration) : "Live")
                }
                .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(held ? .white : Theme.faint)
                .animation(Move.hover, value: held)
            }
            .accessibilityElement()
            .accessibilityLabel("Position")
            .accessibilityValue("\(Clock.text(now)) of \(Clock.text(track.duration))")
            .accessibilityAdjustableAction { player.seek(to: now + ($0 == .increment ? 10 : -10)) }
        }
    }
}

struct AgendaView: View {
    let hub: Hub

    var body: some View {
        let c = hub.calendar
        switch c.access {
        case .allowed:
            let (day, events) = c.agenda
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Calendar.current.isDate(day, inSameDayAs: c.now) ? "Today" : "Tomorrow").font(.system(size: 13, weight: .semibold))
                    Text(day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).font(.system(size: 12)).foregroundStyle(Theme.dim)
                }
                if events.isEmpty {
                    VStack(spacing: 5) {
                        Image(systemName: "checkmark.circle").font(.system(size: 20)).foregroundStyle(Theme.faint)
                        Text("Nothing left today or tomorrow").font(.system(size: 12)).foregroundStyle(Theme.dim)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 6) { ForEach(events) { EventRow(event: $0, calendar: c).melts() } }
                            .animation(Move.travel, value: events)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .notAsked, .denied:
            VStack(spacing: 8) {
                Image(systemName: "calendar").font(.system(size: 22)).foregroundStyle(Theme.faint)
                Text(c.access == .denied ? "Calendar access is off" : "See today’s events here").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
                PillButton(title: c.access == .denied ? "Open Privacy Settings" : "Allow Calendar…") {
                    if c.access == .denied { Privacy.open(.calendar) } else { c.set(on: true, hidden: hub.store.settings.hiddenCalendars, ask: true) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct EventRow: View {
    let event: DayEvent
    let calendar: CalendarModel

    var body: some View {
        let on = !event.allDay && event.start <= calendar.now && event.end > calendar.now
        HStack(spacing: 8) {
            Capsule().fill(Color(rgb: event.color)).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(event.allDay ? "All day" : on ? "Now, until \(event.end.formatted(date: .omitted, time: .shortened))"
                     : "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 11)).foregroundStyle(on ? Theme.accent : Theme.dim).lineLimit(1)
            }
            Spacer(minLength: 0)
            if event.join != nil { PillButton(title: "Join", strong: calendar.soon?.id == event.id || on) { calendar.join(event) } }
        }
        .help(event.title)
    }
}

struct PillButton: View {
    let title: String
    var strong = true
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(strong ? .black : .white)
                .padding(.horizontal, 10).frame(height: 22)
                .background(Capsule().fill(strong ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.white.opacity(hover ? 0.24 : 0.15))))
                .overlay(Capsule().fill(.white.opacity(strong && hover ? 0.18 : 0)).allowsHitTesting(false))
                .animation(Move.hover, value: hover)
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(scale: 0.92))
        .onHover { hover = $0 }
    }
}

// MARK: Shelf

struct ShelfView: View {
    let hub: Hub
    /// Where the AirDrop tile ends, measured from the panel's left edge (drops are hit-tested in IslandContainer).
    static let airDropEdge: CGFloat = 22 + 104 + 7
    @State private var hoverAirDrop = false

    var body: some View {
        let shelf = hub.shelf
        HStack(spacing: 14) {
            Button { let files = shelf.available; hub.closePanel(); shelf.airDrop(files) } label: {
                VStack(spacing: 7) {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 24, weight: .medium))
                    Text("AirDrop").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(hub.overAirDrop ? .black : shelf.available.isEmpty && !hub.dropTarget ? Theme.faint : .white)
                .frame(width: 104).frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(hub.overAirDrop ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.white.opacity(hoverAirDrop && !shelf.available.isEmpty ? 0.13 : 0.08))))
                .scaleEffect(hub.overAirDrop ? 1.04 : 1)
                .animation(Move.travel, value: hub.overAirDrop)
                .animation(Move.hover, value: hoverAirDrop)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.95))
            .onHover { hoverAirDrop = $0 }
            .disabled(shelf.available.isEmpty && !hub.dropTarget)
            .help(shelf.available.isEmpty ? "Drop files here to AirDrop them" : "AirDrop everything on the shelf")

            ZStack {
                if shelf.items.isEmpty { empty.melts() } else { files.melts() }
            }
            .animation(Move.melt, value: shelf.items.isEmpty)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(hub.dropTarget && !hub.overAirDrop ? Theme.accent : .white.opacity(shelf.items.isEmpty ? 0.2 : 0.08),
                              style: StrokeStyle(lineWidth: hub.dropTarget && !hub.overAirDrop ? 2 : 1, dash: shelf.items.isEmpty ? [6, 5] : [])))
            .animation(Move.hover, value: hub.dropTarget)
            .animation(Move.hover, value: hub.overAirDrop)
        }
        .overlay(alignment: .bottom) {
            if let note = shelf.note {
                Text(note).font(.system(size: 11, weight: .medium)).padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Color(white: 0.2))).padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Move.travel, value: shelf.note)
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "tray.and.arrow.down").font(.system(size: 22, weight: .medium)).foregroundStyle(hub.dropTarget ? Theme.accent : Theme.faint)
            Text(hub.shelf.receiving > 0 ? "Saving…" : hub.dropTarget ? "Let go to keep it here" : "Drop files on the notch").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.dim)
            Text("Then drag them out wherever you need them.").font(.system(size: 11)).foregroundStyle(Theme.faint)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var files: some View {
        VStack(spacing: 2) {
            HStack(spacing: 10) {
                Text(hub.shelf.receiving > 0 ? "Saving…" : "\(hub.shelf.items.count) \(hub.shelf.items.count == 1 ? "file" : "files")")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.dim)
                Spacer()
                if hub.shelf.available.count > 1 {
                    HStack(spacing: 4) { Image(systemName: "square.on.square"); Text("Drag all") }
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.dim)
                        .overlay(FileDragArea(hub: hub, ids: hub.shelf.items.map(\.id), label: "Drag all files"))
                }
                Button("Clear") { hub.shelf.clear() }.buttonStyle(PressStyle()).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.dim)
                    .help("Take everything off the shelf. Your files stay where they are.")
            }
            .padding(.horizontal, 12).padding(.top, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) { ForEach(hub.shelf.items) { ShelfTile(hub: hub, item: $0).transition(.scale(scale: 0.7).combined(with: .opacity)) } }
                    .padding(.horizontal, 8)
                    .animation(Move.travel, value: hub.shelf.items.map(\.id))
            }
            .frame(maxHeight: .infinity)
        }
    }
}

struct ShelfTile: View {
    let hub: Hub
    let item: ShelfItem
    @State private var hover = false

    var body: some View {
        let missing = hub.shelf.missing.contains(item.id)
        let name = hub.shelf.name(item)
        VStack(spacing: 5) {
            Image(nsImage: hub.shelf.thumbs[item.id] ?? NSImage(systemSymbolName: "doc", accessibilityDescription: nil) ?? NSImage())
                .resizable().scaledToFit().frame(width: 58, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .opacity(missing ? 0.3 : 1)
            Text(missing ? "Not found" : name).font(.system(size: 10.5)).foregroundStyle(missing ? Theme.faint : .white.opacity(0.85))
                .lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 6)
        .frame(width: 86, height: 88)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(hover ? 0.09 : 0)))
        .overlay(FileDragArea(hub: hub, ids: [item.id], label: name))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button { hub.shelf.remove([item.id]) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 14)).symbolRenderingMode(.palette).foregroundStyle(.black, .white.opacity(0.9))
                }
                .buttonStyle(PressStyle(scale: 0.8)).padding(3)
                .transition(.scale(scale: 0.4).combined(with: .opacity))
                .help("Take off the shelf")
                .accessibilityLabel("Take \(name) off the shelf")
            }
        }
        .onHover { hover = $0 }
        .animation(Move.hover, value: hover)
    }
}

// MARK: Mirror

struct MirrorView: View {
    let hub: Hub

    var body: some View {
        let m = hub.mirror
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card)
            switch m.status {
            case .running: picture.transition(.opacity)
            // Off is only seen on the way out: nothing to say.
            case .off: EmptyView()
            case .asking: message("web.camera", "Starting the camera…", nil, nil)
            case .denied: message("web.camera", "Camera access is off", "Open Privacy Settings") { Privacy.open(.camera) }
            case .noCamera: message("web.camera", "No camera found", nil, nil)
            case .failed: message("exclamationmark.triangle", "The camera didn’t start", "Try Again") { m.stop(); m.start() }
            }
        }
        .animation(.smooth(duration: 0.45), value: m.status == .running)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .frame(width: 256)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var picture: some View {
        #if SNAPSHOT || UITEST
        if let i = hub.mirror.demoImage { Image(nsImage: i).resizable().scaledToFill() } else { CameraLayer(mirror: hub.mirror) }
        #else
        CameraLayer(mirror: hub.mirror).accessibilityLabel("Camera mirror")
        #endif
    }

    private func message(_ symbol: String, _ text: String, _ button: String?, _ action: (() -> Void)?) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(Theme.faint)
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
            if let button, let action { PillButton(title: button, action: action) }
        }
    }
}

enum Privacy {
    case calendar, camera, accessibility, pasteboard

    @MainActor static func open(_ pane: Privacy) {
        let name = switch pane { case .calendar: "Privacy_Calendars"; case .camera: "Privacy_Camera"; case .accessibility: "Privacy_Accessibility"; case .pasteboard: "Privacy_Pasteboard" }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(name)") { NSWorkspace.shared.open(url) }
    }
}

// MARK: Timer

struct TimerView: View {
    let hub: Hub

    var body: some View {
        let t = hub.timer
        ZStack {
            if t.running != nil { running.melts() } else { choose.melts() }
        }
        .animation(Move.melt, value: t.running != nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var choose: some View {
        let t = hub.timer
        return VStack(spacing: 10) {
            HStack(spacing: 7) {
                if t.done { Bounce(symbol: "bell.fill").foregroundStyle(Theme.accent) }
                Text(t.done ? "Time’s up. Go again?" : "Start a timer")
            }
            .font(.system(size: 13, weight: .semibold))
            HStack(spacing: 12) {
                ForEach(Array(hub.store.settings.timerLengths.enumerated()), id: \.offset) { _, m in LengthTile(minutes: m) { t.start(m) } }
            }
        }
    }

    private var running: some View {
        let t = hub.timer, c = t.running ?? t.last
        let paused = c?.paused != nil
        return HStack(spacing: 26) {
            ZStack {
                TimerRing(timer: t, line: 7).padding(4)
                TimerText(timer: t).font(.system(size: 25, weight: .semibold, design: .rounded)).foregroundStyle(paused ? Theme.dim : .white).minimumScaleFactor(0.6)
            }
            .frame(width: 132, height: 132)
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int((c?.total ?? 0) / 60)) minute timer").font(.system(size: 14, weight: .semibold))
                    Text(paused ? "Paused" : "Until \((c?.end ?? .now).formatted(date: .omitted, time: .shortened))").font(.system(size: 12)).foregroundStyle(Theme.dim)
                }
                HStack(spacing: 10) {
                    RoundButton(symbol: paused ? "play.fill" : "pause.fill", title: paused ? "Resume" : "Pause", size: 19, frame: 36) { t.toggle() }
                    PillButton(title: "+1 min", strong: false) { t.add(60) }
                    PillButton(title: "Stop", strong: false) { t.stop() }
                }
                .padding(.leading, -8)
            }
        }
    }
}

struct LengthTile: View {
    let minutes: Int
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text("\(minutes)").font(.system(size: 32, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(hover ? Theme.accent : .white)
                Text(minutes == 1 ? "minute" : "minutes").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.dim)
            }
            .frame(width: 104, height: 88)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(hover ? 0.14 : 0.08)))
            .animation(Move.hover, value: hover)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.94))
        .onHover { hover = $0 }
        .accessibilityLabel("Start a \(minutes) minute timer")
    }
}

// MARK: Clipboard

struct ClipsView: View {
    let hub: Hub

    var body: some View {
        let c = hub.clips
        ZStack {
            if c.items.isEmpty { empty.melts() } else { list.melts() }
        }
        .animation(Move.melt, value: c.items.isEmpty)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "doc.on.clipboard").font(.system(size: 22, weight: .medium)).foregroundStyle(Theme.faint)
            Text(hub.clips.denied ? "macOS keeps Notchsill from reading the clipboard" : "Copy something and it shows up here").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.dim)
            if hub.clips.denied {
                PillButton(title: "Open Privacy Settings") { Privacy.open(.pasteboard) }
            } else {
                Text("It stays in memory and is gone when Notchsill quits.").font(.system(size: 11)).foregroundStyle(Theme.faint)
            }
        }
    }

    private var list: some View {
        let c = hub.clips
        return VStack(spacing: 4) {
            HStack {
                Text("Click to copy again").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.dim)
                Spacer()
                Button("Clear") { c.clear() }.buttonStyle(PressStyle()).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.dim).help("Forget everything here")
            }
            .padding(.horizontal, 8)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 2) { ForEach(c.items) { ClipRow(clips: c, clip: $0).transition(.opacity) } }
                    .animation(Move.travel, value: c.items.map(\.id))
            }
        }
    }
}

struct ClipRow: View {
    let clips: Clips
    let clip: Clip
    @State private var hover = false

    var body: some View {
        let copied = clips.copied == clip.id
        Button { clips.copy(clip) } label: {
            HStack(spacing: 9) {
                Group {
                    if let i = clip.thumb { Image(nsImage: i).resizable().scaledToFit() } else { Image(systemName: "text.alignleft").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.faint) }
                }
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                Text(clip.text).font(.system(size: 12.5)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 8)
                ZStack(alignment: .trailing) {
                    if copied { Label("Copied", systemImage: "checkmark").foregroundStyle(Theme.accent).melts() }
                    else { Text(clip.app).foregroundStyle(Theme.faint).lineLimit(1).opacity(hover ? 0 : 1).melts() }
                }
                .font(.system(size: 11, weight: .medium))
                .animation(Move.melt, value: copied)
            }
            .padding(.horizontal, 8)
            .frame(height: 27)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(hover ? 0.11 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985))
        .overlay(alignment: .trailing) {
            if hover && !copied {
                Button { clips.remove(clip.id) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.dim).frame(width: 26, height: 27).contentShape(Rectangle()) }
                    .buttonStyle(PressStyle(scale: 0.8)).transition(.opacity).help("Forget this one").accessibilityLabel("Forget this one")
            }
        }
        .animation(Move.hover, value: hover)
        .onHover { hover = $0 }
        .accessibilityLabel("Copy again: \(clip.text)")
    }
}
