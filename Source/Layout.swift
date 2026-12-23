// Where Notchsill draws on each display, and what the closed notch shows. Pure, so every display setup is unit tested.
// Coordinates are AppKit's: the origin is bottom left and y grows upward.

import CoreGraphics
import Foundation

/// One connected display, as the layout sees it.
struct ScreenInfo: Equatable, Sendable {
    let id: UInt32
    let frame: CGRect
    /// The physical notch, or nil on a display without one.
    let notch: CGRect?
    let menuBarHeight: CGFloat
    /// A full-screen app has this display right now.
    var fullScreen = false
    /// The bundle ids of the apps in that full-screen Space; more than one in split view.
    var fullScreenApps: Set<String> = []

    /// The notch from what macOS reports: the areas either side of it and the safe area at the top.
    static func notchRect(frame: CGRect, safeTop: CGFloat, left: CGRect?, right: CGRect?) -> CGRect? {
        guard safeTop > 0, let left, let right, right.minX - left.maxX > 20 else { return nil }
        return CGRect(x: left.maxX, y: frame.maxY - safeTop, width: right.minX - left.maxX, height: safeTop)
    }
}

/// What the closed notch shows, most urgent first.
enum Activity: Hashable, Sendable {
    case none
    case dropHint
    case level(LevelKind)
    case event
    case media
    /// Music with its title beside the notch.
    case song
    /// A timer that is running, and one that just ran out.
    case timer
    case timerDone
    /// Plugged in, running low or headphones connected, for a moment.
    case ping
    /// The things you chose for quiet moments: the time, the date, the battery.
    case rest

    /// What is brief comes first: volume and brightness, a timer that ran out, power and headphones. Then the next event, a running
    /// timer, music and the quiet items.
    static func pick(dragging: Bool, level: LevelKind?, eventSoon: Bool, playing: Bool, title: Bool = false, rest: Bool = false,
                     timer: Bool = false, timerDone: Bool = false, ping: Bool = false) -> Activity {
        if dragging { return .dropHint }
        if let level { return .level(level) }
        if timerDone { return .timerDone }
        if ping { return .ping }
        if eventSoon { return .event }
        if timer { return .timer }
        if playing { return title ? .song : .media }
        return rest ? .rest : .none
    }
}

enum LevelKind: Hashable, Sendable { case volume, brightness }

enum Layout {
    /// The open panel, without its shadow margin.
    static let openWidth: CGFloat = 640
    static let corners: ClosedRange<Double> = 10 ... 34
    static let openBody: CGFloat = 168
    /// Room around the open panel for its shadow, and for a bouncy opening to swing past its size.
    static let shadow: CGFloat = 40
    /// The small outward curve where the panel meets the top edge of the screen.
    static let flare: CGFloat = 8
    /// How thick the invisible strip is that opens the panel on a display without a notch.
    static let edge: CGFloat = 4
    static let edgeWidth: CGFloat = 220
    /// The room between the two wings on a display without a notch: about a MacBook's notch.
    static let gap: CGFloat = 180

    /// Width of each wing beside the notch.
    static func wing(_ activity: Activity, notch: Bool) -> CGFloat {
        switch activity {
        case .none: 0
        case .dropHint: 36
        case .media: 40
        case .song: notch ? 132 : 40 // without a notch the title sits in the middle
        case .rest: 66
        case .event: notch ? 104 : 74 // beside a notch, the event's name has to fit in the wing
        case .level: 96
        case .timer: 60
        case .timerDone: 84
        case .ping: 118
        }
    }

    /// Without a notch the two wings sit as far apart as they do beside a real one. A short text can go between them.
    static func middle(_ activity: Activity) -> CGFloat {
        switch activity {
        case .none: edgeWidth
        default: gap
        }
    }

    /// The height of the strip at the top: the notch, or the menu bar on other displays.
    static func strip(_ s: ScreenInfo) -> CGFloat {
        s.notch?.height ?? min(max(s.menuBarHeight, 24), 40)
    }

    /// The black shape's size while closed.
    static func closedSize(_ s: ScreenInfo, _ activity: Activity) -> CGSize {
        if let notch = s.notch {
            let extra = activity == .none ? 0 : 2 * (wing(activity, notch: true) + flare)
            return CGSize(width: notch.width + extra, height: notch.height)
        }
        if activity == .none { return CGSize(width: edgeWidth, height: edge) }
        return CGSize(width: middle(activity) + 2 * (wing(activity, notch: false) + flare), height: strip(s))
    }

    static func openSize(_ s: ScreenInfo, width: CGFloat = openWidth) -> CGSize {
        CGSize(width: min(width, s.frame.width - 2 * shadow), height: strip(s) + openBody)
    }

    /// The middle of the notch, or of the display.
    static func centerX(_ s: ScreenInfo) -> CGFloat { s.notch?.midX ?? s.frame.midX }

    /// A window frame that hangs from the top edge of the display, on whole points.
    static func hang(_ size: CGSize, on s: ScreenInfo, margin: CGFloat = 0) -> CGRect {
        let w = size.width + 2 * margin, h = size.height + margin
        // Windows sit on whole points: a frame on a half point would never compare equal to the one macOS gives back.
        var x = (centerX(s) - w / 2).rounded(.down)
        x = min(max(x, s.frame.minX), max(s.frame.minX, s.frame.maxX - w))
        return CGRect(x: x, y: s.frame.maxY - h, width: w, height: h)
    }

    /// Whether a point is in a rect that touches the top of the screen. The very top row of pixels, where a pointer thrown at the
    /// edge ends up, reports a y equal to the rect's top, which `contains` leaves out.
    static func hits(_ r: CGRect, _ p: CGPoint) -> Bool {
        p.x >= r.minX && p.x <= r.maxX && p.y >= r.minY && p.y <= r.maxY
    }

    /// Whether a click on the notch does something. Right after one that opened or closed it, a second click is the rest of a
    /// double click (or impatience), and would only undo the first.
    static func clickCounts(since last: Double, doubleClick: Double) -> Bool {
        last > max(doubleClick, 0.35) || last < 0
    }

    /// Whether the window should take clicks. At rest it is exactly the notch, so always. Larger, only for a pointer on what
    /// you see of it, or for files being dragged there.
    static func takesClicks(small: Bool, pointerOn: Bool, dragging: Bool) -> Bool { small || pointerOn || dragging }

    /// The same place, allowing for macOS rounding a frame.
    static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1 && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    static func closedFrame(_ s: ScreenInfo, _ a: Activity) -> CGRect { hang(closedSize(s, a), on: s) }
    static func openFrame(_ s: ScreenInfo, width: CGFloat = openWidth) -> CGRect { hang(openSize(s, width: width), on: s, margin: shadow) }

    /// The still sheet everything is drawn on, centered on the notch to the half point. The window moves over it and never
    /// moves it, so a window changing size can't push the picture sideways.
    static func canvas(_ s: ScreenInfo, width: CGFloat = openWidth) -> CGRect {
        let o = openSize(s, width: width), w = o.width + 2 * shadow, h = o.height + shadow
        return CGRect(x: centerX(s) - w / 2, y: s.frame.maxY - h, width: w, height: h)
    }

    /// The shape for a state: at rest, under the pointer, or open.
    static func pose(_ s: ScreenInfo, _ activity: Activity, open: Bool, hover: Bool, light: Bool = true, width: CGFloat = openWidth, corners: Double = 26) -> Pose {
        if open {
            let o = openSize(s, width: width)
            return Pose(width: o.width, height: o.height, flare: flare, radius: corners, out: 1, content: 1)
        }
        let c = closedSize(s, activity), idle = activity == .none
        var p = Pose(width: c.width, height: c.height, flare: idle ? 0 : flare, radius: idle ? (s.notch == nil ? 0 : 10) : 11, idle: idle, beside: idle ? 0 : 1)
        guard hover, light else { return p }
        // The swell: big enough to notice, small enough not to cover anything.
        if idle && s.notch == nil {
            (p.width, p.height, p.flare, p.radius) = (180, 14, 6, 9)
        } else {
            p.width += idle ? 2 * flare + 10 : 12
            p.height += 9
            p.flare = flare
            p.radius = 14
        }
        p.idle = false
        p.light = 1
        return p
    }

    /// The shape follows two fingers a little before it lets go: longer and wider when pulled down, shorter when pushed up.
    static func pulled(_ p: Pose, by d: Double) -> Pose {
        let give = d * 0.6 / (1 + abs(d) / 70)
        var p = p
        p.height += give
        p.width += give * 1.4
        return p
    }

    /// What the closed notch shows on this display. Over a full-screen app always what is brief: a volume key, a drag, a timer
    /// that ran out, power and headphones. A running timer, the next event and music too, unless you chose to keep it clear.
    /// Music stays away from the app that plays it: that is a film or a video call, and you're looking at it.
    static func activity(_ a: Activity, on s: ScreenInfo, over: FullScreenChoice, player: String? = nil) -> Activity {
        guard s.fullScreen, over != .same else { return a }
        switch a {
        case .level, .dropHint, .timerDone, .ping: return a
        case .event, .timer: return over == .live ? a : .none
        case .media, .song: return over == .live && !(player.map(s.fullScreenApps.contains) ?? false) ? a : .none
        case .none, .rest: return .none
        }
    }

    /// Which displays get a panel right now.
    static func visible(_ screens: [ScreenInfo], where choice: DisplayChoice, over: FullScreenChoice) -> [ScreenInfo] {
        var seen: Set<UInt32> = []
        let unique = screens.filter { $0.frame.width >= 320 && $0.frame.height >= 200 && seen.insert($0.id).inserted }
        let chosen: [ScreenInfo] = switch choice {
        case .all: unique
        // With the lid closed there is no notch at all: use the main display, so Notchsill never just disappears.
        case .notchOnly: unique.contains { $0.notch != nil } ? unique.filter { $0.notch != nil } : Array(unique.prefix(1))
        }
        return chosen.filter { over != .never || !$0.fullScreen }
    }
}

/// What the open panel is made of. The closed notch is always black, like the hardware it continues.
enum Material: String, Codable, CaseIterable, Sendable {
    case black, glass

    var title: String {
        switch self {
        case .black: "Black"
        case .glass: "Liquid Glass"
        }
    }
}

enum GlassStyle: String, Codable, CaseIterable, Sendable {
    case frosted, clear

    var title: String {
        switch self {
        case .frosted: "Frosted"
        case .clear: "Clear"
        }
    }
}

/// What happens on a display while a full-screen app has it.
enum FullScreenChoice: String, Codable, CaseIterable, Sendable {
    case live, quiet, same, never

    var title: String {
        switch self {
        case .live: "Timer, events and music"
        case .quiet: "Only when you point at it"
        case .same: "Same as on the desktop"
        case .never: "Never"
        }
    }
}

enum DisplayChoice: String, Codable, CaseIterable, Sendable {
    case all, notchOnly

    var title: String {
        switch self {
        case .all: "Every display"
        case .notchOnly: "The display with a notch"
        }
    }
}

enum OpenOn: String, Codable, CaseIterable, Sendable {
    case hover, click

    var title: String {
        switch self {
        case .hover: "Point at the notch"
        case .click: "Click the notch"
        }
    }
}

/// When the open panel goes away by itself.
enum CloseOn: String, Codable, CaseIterable, Sendable {
    case leave, click

    var title: String {
        switch self {
        case .leave: "When the pointer leaves"
        case .click: "When you click elsewhere"
        }
    }
}

enum PanelWidth: String, Codable, CaseIterable, Sendable {
    case compact, regular, wide

    var points: CGFloat { switch self { case .compact: 560; case .regular: 640; case .wide: 760 } }
    var title: String { rawValue.capitalized }
}

/// What can sit beside the notch when nothing else is going on.
enum RestItem: String, Codable, CaseIterable, Sendable {
    case nothing, time, date, battery

    var title: String { rawValue.capitalized }
}

/// The highlight color in the notch. All are light enough for black text.
enum Accent: String, Codable, CaseIterable, Sendable {
    case amber, coral, pink, violet, blue, teal, green, white

    var rgb: [Double] {
        switch self {
        case .amber: [1, 0.698, 0.243]
        case .coral: [1, 0.52, 0.42]
        case .pink: [1, 0.55, 0.76]
        case .violet: [0.74, 0.63, 1]
        case .blue: [0.42, 0.72, 1]
        case .teal: [0.36, 0.85, 0.83]
        case .green: [0.48, 0.87, 0.50]
        case .white: [0.94, 0.94, 0.94]
        }
    }

    var title: String { rawValue.capitalized }
}

enum HubTab: String, Codable, CaseIterable, Sendable {
    case home, shelf, mirror, timer, clips

    var title: String { self == .clips ? "Clipboard" : rawValue.capitalized }

    /// Your order, with anything missing or repeated put right.
    static func order(_ list: [HubTab]) -> [HubTab] {
        var out: [HubTab] = []
        for t in list + allCases where !out.contains(t) { out.append(t) }
        return out
    }
}

/// A keyboard shortcut: the key, Carbon's modifier bits, and how the key is written.
struct Shortcut: Codable, Equatable, Sendable {
    var key: UInt32
    var modifiers: UInt32
    var label: String

    static let standard = Shortcut(key: 45, modifiers: 0x1800, label: "N") // ⌃⌥N

    var title: String {
        let marks: [(UInt32, String)] = [(0x1000, "⌃"), (0x800, "⌥"), (0x200, "⇧"), (0x100, "⌘")]
        return marks.filter { modifiers & $0.0 != 0 }.map(\.1).joined() + label
    }

    /// Needs ⌘, ⌃ or ⌥, unless it's a function key: a plain letter would take that letter away from every app.
    var usable: Bool { key < 128 && !label.isEmpty && label.count <= 12 && (modifiers & 0x1900 != 0 || Self.functionKeys.contains(key)) }
    static let functionKeys: Set<UInt32> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
}
