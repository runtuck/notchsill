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

    var showMusicClosed = true
    var animateBars = true
    var openOn: OpenOn = .hover
    var displays: DisplayChoice = .all
    var overFullScreen = false
    var hotkey = true
    var menuBarIcon = true
    var growOnDrag = true
    var removeAfterDrag = true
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
        showMusicClosed = value(.showMusicClosed, d.showMusicClosed)
        animateBars = value(.animateBars, d.animateBars)
        openOn = value(.openOn, d.openOn)
        displays = value(.displays, d.displays)
        overFullScreen = value(.overFullScreen, d.overFullScreen)
        hotkey = value(.hotkey, d.hotkey)
        menuBarIcon = value(.menuBarIcon, d.menuBarIcon)
        growOnDrag = value(.growOnDrag, d.growOnDrag)
        removeAfterDrag = value(.removeAfterDrag, d.removeAfterDrag)
        hiddenCalendars = value(.hiddenCalendars, d.hiddenCalendars)
    }

    /// The tabs of the open panel, in order. Home is there while it has something to show.
    var tabs: [HubTab] {
        var out: [HubTab] = []
        if music || calendar { out.append(.home) }
        if shelf { out.append(.shelf) }
        if mirror { out.append(.mirror) }
        return out
    }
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
