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

    /// The notch from what macOS reports: the areas either side of it and the safe area at the top.
    static func notchRect(frame: CGRect, safeTop: CGFloat, left: CGRect?, right: CGRect?) -> CGRect? {
        guard safeTop > 0, let left, let right, right.minX - left.maxX > 20 else { return nil }
        return CGRect(x: left.maxX, y: frame.maxY - safeTop, width: right.minX - left.maxX, height: safeTop)
    }
}

/// What the closed notch shows, most urgent first.
enum Activity: Equatable, Sendable {
    case none
    case dropHint
    case level(LevelKind)
    case event
    case media

    /// Volume and brightness come first (they are brief), then the next event, then music.
    static func pick(dragging: Bool, level: LevelKind?, eventSoon: Bool, playing: Bool) -> Activity {
        if dragging { return .dropHint }
        if let level { return .level(level) }
        if eventSoon { return .event }
        if playing { return .media }
        return .none
    }
}

enum LevelKind: Equatable, Sendable { case volume, brightness }

enum Layout {
    /// The open panel, without its shadow margin.
    static let openWidth: CGFloat = 640
    static let openBody: CGFloat = 168
    /// Room around the open panel for its shadow.
    static let shadow: CGFloat = 24
    /// The small outward curve where the panel meets the top edge of the screen.
    static let flare: CGFloat = 8
    /// How thick the invisible strip is that opens the panel on a display without a notch.
    static let edge: CGFloat = 4
    static let edgeWidth: CGFloat = 220

    /// Width of each wing beside the notch.
    static func wing(_ activity: Activity, notch: Bool) -> CGFloat {
        switch activity {
        case .none: 0
        case .dropHint: 36
        case .media: 40
        case .event: notch ? 104 : 74 // beside a notch, the event's name has to fit in the wing
        case .level: 96
        }
    }

    /// Without a notch the two wings sit either side of a short text instead of the camera.
    static func middle(_ activity: Activity) -> CGFloat {
        switch activity {
        case .none: edgeWidth
        case .dropHint: 130
        case .media, .event: 150
        case .level: 40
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

    static func openSize(_ s: ScreenInfo) -> CGSize {
        CGSize(width: min(openWidth, s.frame.width - 2 * shadow), height: strip(s) + openBody)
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

    /// The same place, allowing for macOS rounding a frame.
    static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= 1 && abs(a.minY - b.minY) <= 1 && abs(a.width - b.width) <= 1 && abs(a.height - b.height) <= 1
    }

    static func closedFrame(_ s: ScreenInfo, _ a: Activity) -> CGRect { hang(closedSize(s, a), on: s) }
    static func openFrame(_ s: ScreenInfo) -> CGRect { hang(openSize(s), on: s, margin: shadow) }

    /// Which displays get a panel right now.
    static func visible(_ screens: [ScreenInfo], where choice: DisplayChoice, overFullScreen: Bool) -> [ScreenInfo] {
        var seen: Set<UInt32> = []
        let unique = screens.filter { $0.frame.width >= 320 && $0.frame.height >= 200 && seen.insert($0.id).inserted }
        let chosen: [ScreenInfo] = switch choice {
        case .all: unique
        // With the lid closed there is no notch at all: use the main display, so Notchsill never just disappears.
        case .notchOnly: unique.contains { $0.notch != nil } ? unique.filter { $0.notch != nil } : Array(unique.prefix(1))
        }
        return chosen.filter { overFullScreen || !$0.fullScreen }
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

enum HubTab: String, Codable, CaseIterable, Sendable { case home, shelf, mirror }
