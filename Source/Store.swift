// Notchsill's settings and shelf list: two JSON files in ~/Library/Application Support/Notchsill, readable only by you.
// Pure Foundation, so it's unit tested.

import Foundation
import Observation

struct AppSettings: Codable, Equatable, Sendable {
    var onboarded = false
    var autoCheckUpdates = true
    var lastUpdateCheck: Date?

    var music = true
    var shelf = true
    var mirror = true
    /// Off until you turn them on: these two need a permission.
    var calendar = false
    var levels = false
    /// Off until you turn it on: it remembers what you copy.
    var clips = false
    var clipLimit = 20
    var timers = true
    /// The three lengths on the Timer tab, in minutes.
    var timerLengths = [5, 15, 25]
    var timerSound = true
    /// The timer that is running, so it survives an update.
    var countdown: Countdown?
    /// Plugged in, running low, headphones connected.
    var alerts = true

    var showMusicClosed = true
    var animateBars = true
    /// 1.0 opened on pointing and saved that as "openOn"; the new name lets everyone start with a click.
    var openWith: OpenOn = .click
    var closeOn: CloseOn = .leave
    var closeDelay = 0.4
    var swipes = true
    var hoverLight = true
    var haptics = true
    var displays: DisplayChoice = .all
    /// Saved as "fullScreen" up to 1.3, where the default was to show nothing until you point.
    var inFullScreen: FullScreenChoice = .live
    var hotkey = true
    var shortcut = Shortcut.standard
    var menuBarIcon = true
    var growOnDrag = true
    var removeAfterDrag = true
    var feel: Feel = .smooth
    var accent: Accent = .amber
    var coverColors = true
    var glow = true
    /// Liquid Glass needs macOS 26; before that the panel stays black whatever is saved here.
    var material: Material = .black
    var glassStyle: GlassStyle = .frosted
    /// How much shows through the glass, 0 to 1.
    var transparency = 0.6
    var width: PanelWidth = .regular
    var corners = 26.0
    /// The song's name beside the notch, not just its cover.
    var showTitle = false
    var restLeft: RestItem = .nothing
    var restRight: RestItem = .nothing
    /// Minutes before an event that its countdown starts.
    var eventLead = 10
    var tabOrder = HubTab.allCases
    /// Open on the tab you used last instead of the first one.
    var rememberTab = true
    /// Calendars you switched off.
    var hiddenCalendars: Set<String> = []

    init() {}

    // Missing or wrong keys fall back to defaults, so older or hand-edited files still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback }
        onboarded = value(.onboarded, d.onboarded)
        autoCheckUpdates = value(.autoCheckUpdates, d.autoCheckUpdates)
        lastUpdateCheck = (try? c.decodeIfPresent(Date.self, forKey: .lastUpdateCheck)) ?? nil
        music = value(.music, d.music)
        shelf = value(.shelf, d.shelf)
        mirror = value(.mirror, d.mirror)
        calendar = value(.calendar, d.calendar)
        levels = value(.levels, d.levels)
        clips = value(.clips, d.clips)
        clipLimit = min(max(value(.clipLimit, d.clipLimit), 5), 50)
        timers = value(.timers, d.timers)
        let lengths = value(.timerLengths, d.timerLengths)
        timerLengths = lengths.count == 3 && lengths.allSatisfy(Countdown.minutes.contains) ? lengths : d.timerLengths
        timerSound = value(.timerSound, d.timerSound)
        countdown = (try? c.decodeIfPresent(Countdown.self, forKey: .countdown)) ?? nil
        alerts = value(.alerts, d.alerts)
        showMusicClosed = value(.showMusicClosed, d.showMusicClosed)
        animateBars = value(.animateBars, d.animateBars)
        openWith = value(.openWith, d.openWith)
        closeOn = value(.closeOn, d.closeOn)
        closeDelay = min(max(value(.closeDelay, d.closeDelay), 0.1), 3)
        swipes = value(.swipes, d.swipes)
        hoverLight = value(.hoverLight, d.hoverLight)
        haptics = value(.haptics, d.haptics)
        let keys = value(.shortcut, d.shortcut)
        shortcut = keys.usable ? keys : d.shortcut
        feel = value(.feel, d.feel)
        accent = value(.accent, d.accent)
        coverColors = value(.coverColors, d.coverColors)
        glow = value(.glow, d.glow)
        material = value(.material, d.material)
        glassStyle = value(.glassStyle, d.glassStyle)
        transparency = min(max(value(.transparency, d.transparency), 0), 1)
        width = value(.width, d.width)
        corners = min(max(value(.corners, d.corners), Layout.corners.lowerBound), Layout.corners.upperBound)
        showTitle = value(.showTitle, d.showTitle)
        restLeft = value(.restLeft, d.restLeft)
        restRight = value(.restRight, d.restRight)
        eventLead = min(max(value(.eventLead, d.eventLead), 1), 120)
        tabOrder = HubTab.order(value(.tabOrder, d.tabOrder))
        rememberTab = value(.rememberTab, d.rememberTab)
        displays = value(.displays, d.displays)
        // "Same" and "never" were choices, "quiet" was the default everyone had saved: only that one moves to the new default.
        let older = (try? decoder.container(keyedBy: OlderKeys.self)).flatMap { try? $0.decodeIfPresent(FullScreenChoice.self, forKey: .fullScreen) }
        inFullScreen = value(.inFullScreen, older == .same || older == .never ? older! : d.inFullScreen)
        hotkey = value(.hotkey, d.hotkey)
        menuBarIcon = value(.menuBarIcon, d.menuBarIcon)
        growOnDrag = value(.growOnDrag, d.growOnDrag)
        removeAfterDrag = value(.removeAfterDrag, d.removeAfterDrag)
        hiddenCalendars = value(.hiddenCalendars, d.hiddenCalendars)
    }

    private enum OlderKeys: String, CodingKey { case fullScreen }

    /// The tabs of the open panel, in your order. Home is there while it has something to show.
    var tabs: [HubTab] {
        var out: [HubTab] = []
        if music || calendar { out.append(.home) }
        if shelf { out.append(.shelf) }
        if mirror { out.append(.mirror) }
        if timers { out.append(.timer) }
        if clips { out.append(.clips) }
        return HubTab.order(tabOrder).filter(out.contains)
    }

    static var glassExists: Bool { if #available(macOS 26, *) { true } else { false } }
    var isGlass: Bool { material == .glass && Self.glassExists }
    /// The dark tint in the glass. Even fully see-through keeps a trace of it, so white text stays readable.
    var glassTint: Double { 0.08 + 0.77 * (1 - transparency) }

    var resting: Bool { restLeft != .nothing || restRight != .nothing }
    var showsBattery: Bool { restLeft == .battery || restRight == .battery }
    var watchesBattery: Bool { showsBattery || alerts }
}

/// Writes a Codable value owner-only and atomically (temp file, then rename).
enum SafeFile {
    static func folder(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    static func write<T: Encodable>(_ value: T, to url: URL) throws {
        try folder(url.deletingLastPathComponent())
        let data = try JSONEncoder.notchsill.encode(value)
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent)-\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        if rename(temp.path, url.path) != 0 {
            try? FileManager.default.removeItem(at: temp)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

@MainActor @Observable
final class Store {
    var settings: AppSettings { didSet { if settings != oldValue { scheduleSave() } } }
    private(set) var fileError: String?
    private var readOnly = false
    @ObservationIgnored let folder: URL
    @ObservationIgnored let url: URL
    @ObservationIgnored var shelfURL: URL { folder.appendingPathComponent("shelf.json") }
    @ObservationIgnored var droppedFolder: URL { folder.appendingPathComponent("Dropped", isDirectory: true) }
    @ObservationIgnored private var pending: DispatchWorkItem?

    static var defaultFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Notchsill", isDirectory: true)
    }

    init(folder: URL = Store.defaultFolder) {
        self.folder = folder
        url = folder.appendingPathComponent("settings.json")
        settings = AppSettings()
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let data = try? Data(contentsOf: url) else {
            // Present but unreadable (permissions): never overwrite it, keep changes in memory only.
            readOnly = true
            fileError = "Notchsill can’t read its settings file, so changes won’t be saved this time."
            return
        }
        if let decoded = try? JSONDecoder.notchsill.decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            fileError = "Your settings file couldn’t be read, so Notchsill started fresh. The old file is \(setAside(url))."
        }
    }

    /// Keeps an unreadable file for you instead of overwriting it. Returns its new name.
    private func setAside(_ file: URL) -> String {
        let name = "\(file.deletingPathExtension().lastPathComponent)-unreadable-\(Int(Date().timeIntervalSince1970)).json"
        try? FileManager.default.moveItem(at: file, to: folder.appendingPathComponent(name))
        return name
    }

    private func scheduleSave() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.save() } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func save() {
        pending?.cancel()
        pending = nil
        guard !readOnly else { return }
        do {
            try SafeFile.write(settings, to: url)
        } catch {
            fileError = "Notchsill couldn’t save its settings: \(error.localizedDescription)"
        }
    }

    /// Nil when there is a shelf file but it can't be read (so nothing it points to is cleaned up).
    func loadShelf() -> [ShelfItem]? {
        guard FileManager.default.fileExists(atPath: shelfURL.path) else { return [] }
        guard let data = try? Data(contentsOf: shelfURL), data.count < 10_000_000 else { return nil }
        guard let items = try? JSONDecoder.notchsill.decode([ShelfItem].self, from: data) else {
            _ = setAside(shelfURL)
            return nil
        }
        return Array(items.prefix(ShelfRules.limit))
    }

    func saveShelf(_ items: [ShelfItem]) {
        do {
            if items.isEmpty {
                if FileManager.default.fileExists(atPath: shelfURL.path) { try FileManager.default.removeItem(at: shelfURL) }
            } else {
                try SafeFile.write(items, to: shelfURL)
            }
        } catch {
            fileError = "Notchsill couldn’t save the shelf: \(error.localizedDescription)"
        }
    }
}

extension JSONEncoder {
    static var notchsill: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }
}

extension JSONDecoder {
    static var notchsill: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
