// The rules behind each module: now playing messages, events and their Join links, volume and brightness steps, the
// shelf's list. Pure Foundation, unit tested.

import CoreGraphics
import Foundation

// MARK: - Now playing

struct Track: Equatable, Sendable {
    var title: String
    var artist: String
    var album: String
    var app: String
    var playing: Bool
    var duration: Double
    /// Where playback was at `stamp`.
    var elapsed: Double
    var stamp: Date
    var rate: Double

    /// Where playback is now, worked out from the last report, so nothing needs to poll the player.
    func position(at now: Date) -> Double {
        let moved = playing ? max(0, now.timeIntervalSince(stamp)) * (rate > 0 ? rate : 1) : 0
        let p = max(0, elapsed + moved)
        return duration > 0 ? min(p, duration) : p
    }

    var id: String { [app, title, artist, album].joined(separator: "\u{1}") }
}

enum PlayerMessage: Equatable, Sendable {
    case track(Track?)
    case art(Data?)
    case ready
    case unavailable

    static let artLimit = 12_000_000

    /// Reads one line from the player helper.
    static func parse(_ line: Data, now: Date) -> PlayerMessage? {
        guard line.count <= artLimit * 2, let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let kind = json["kind"] as? String else { return nil }
        switch kind {
        case "ready": return .ready
        case "unavailable": return .unavailable
        case "none": return .track(nil)
        case "art":
            guard let text = json["data"] as? String, !text.isEmpty else { return .art(nil) }
            guard let data = Data(base64Encoded: text), data.count <= artLimit else { return .art(nil) }
            return .art(data)
        case "track":
            func text(_ key: String) -> String {
                String(((json[key] as? String) ?? "").split(whereSeparator: \.isNewline).joined(separator: " ").prefix(300))
            }
            func number(_ key: String) -> Double {
                let n = (json[key] as? NSNumber)?.doubleValue ?? 0
                return n.isFinite && n >= 0 && n < 1e7 ? n : 0
            }
            let title = text("title")
            guard !title.isEmpty else { return .track(nil) }
            let playing = (json["playing"] as? NSNumber)?.boolValue ?? false
            // A player's own timestamp, unless it's missing or nonsense.
            var stamp = now
            if let t = (json["stamp"] as? NSNumber)?.doubleValue, t.isFinite, t > 0 {
                let d = Date(timeIntervalSince1970: t)
                if d <= now, now.timeIntervalSince(d) < 86_400 { stamp = d }
            }
            return .track(Track(title: title, artist: text("artist"), album: text("album"), app: text("app"), playing: playing,
                                duration: number("duration"), elapsed: number("elapsed"), stamp: stamp, rate: number("rate")))
        default: return nil
        }
    }
}

/// Splits a stream into lines, dropping a line that grows past the limit instead of keeping it in memory.
struct LineBuffer {
    private var buffer = Data()
    private var dropping = false
    let limit: Int

    init(limit: Int) { self.limit = limit }

    mutating func append(_ data: Data) -> [Data] {
        var lines: [Data] = []
        var rest = data[...]
        while let nl = rest.firstIndex(of: 0x0A) {
            if !dropping, buffer.count + (nl - rest.startIndex) <= limit { lines.append(buffer + rest[rest.startIndex ..< nl]) }
            buffer = Data()
            dropping = false
            rest = rest[(nl + 1)...]
        }
        if dropping || buffer.count + rest.count > limit {
            buffer = Data()
            dropping = true
        } else {
            buffer.append(contentsOf: rest)
        }
        return lines.filter { !$0.isEmpty }
    }
}

enum Clock {
    /// 3:07 or 1:02:33.
    static func text(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        let (h, m, r) = (s / 3600, (s % 3600) / 60, s % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
    }
}

/// How long to wait before starting the player helper again after it stopped. Nil: give up until you turn Music off and on.
enum Backoff {
    static func delay(failures: Int) -> Double? { failures >= 6 ? nil : [1, 2, 5, 15, 60, 300][max(0, failures)] }
}

// MARK: - Calendar

struct DayEvent: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    /// Calendar color as sRGB.
    let color: [Double]
    let join: URL?
}

enum Agenda {
    /// A countdown shows from this long before an event unless you choose otherwise...
    static let lead: TimeInterval = 10 * 60
    /// ...until this long after it starts.
    static let tail: TimeInterval = 5 * 60

    /// What's left today, soonest first; all-day events last. Tomorrow's if today is done.
    static func upcoming(_ events: [DayEvent], now: Date, calendar: Calendar) -> (day: Date, events: [DayEvent]) {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        let after = calendar.date(byAdding: .day, value: 2, to: today) ?? today.addingTimeInterval(172_800)
        func sorted(_ list: [DayEvent]) -> [DayEvent] {
            list.sorted { a, b in
                if a.allDay != b.allDay { return !a.allDay }
                return (a.start, a.title, a.id) < (b.start, b.title, b.id)
            }
        }
        let left = events.filter { $0.end > now && $0.start < tomorrow }
        if left.contains(where: { !$0.allDay }) { return (today, sorted(left)) }
        let next = events.filter { $0.start < after && $0.end > tomorrow }
        if left.isEmpty || next.contains(where: { !$0.allDay }) { return next.isEmpty ? (today, sorted(left)) : (tomorrow, sorted(next)) }
        return (today, sorted(left))
    }

    /// The event to count down to: the closest start between `lead` before and `tail` after now.
    static func soon(_ events: [DayEvent], now: Date, dismissed: Set<String>, lead: TimeInterval = lead) -> DayEvent? {
        events.filter { !$0.allDay && !dismissed.contains($0.id) && $0.end > now
            && $0.start.timeIntervalSince(now) <= lead && now.timeIntervalSince($0.start) < tail }
            .min { abs($0.start.timeIntervalSince(now)) < abs($1.start.timeIntervalSince(now)) }
    }

    /// The next moment the closed notch or the list can change: one timer is set for it instead of checking all the time.
    static func nextChange(_ events: [DayEvent], now: Date, dismissed: Set<String>, calendar: Calendar, lead: TimeInterval = lead) -> Date {
        var times: [Date] = []
        for e in events {
            if !e.allDay {
                times.append(e.start.addingTimeInterval(-lead))
                times.append(e.start.addingTimeInterval(tail))
                times.append(e.start)
            }
            times.append(e.end)
        }
        if let s = soon(events, now: now, dismissed: dismissed, lead: lead) {
            // While a countdown shows, the next whole minute before the start.
            let left = s.start.timeIntervalSince(now)
            if left > 0 { times.append(s.start.addingTimeInterval(-((left / 60).rounded(.up) - 1) * 60)) }
        }
        let today = calendar.startOfDay(for: now)
        times.append(calendar.date(byAdding: .day, value: 1, to: today) ?? now.addingTimeInterval(3600))
        return times.filter { $0.timeIntervalSince(now) > 0.5 }.min() ?? now.addingTimeInterval(3600)
    }

    /// "4m", "now".
    static func countdown(to start: Date, now: Date) -> String {
        let left = start.timeIntervalSince(now)
        return left <= 0 ? "now" : "\(Int((left / 60).rounded(.up)))m"
    }
}

/// Finds a video call link in an event, only over https and only on the known services' own domains.
enum JoinLink {
    struct Service: Sendable { let host: String; let path: String }

    static let services: [Service] = [
        .init(host: "zoom.us", path: "/j/"), .init(host: "zoom.us", path: "/my/"), .init(host: "zoom.us", path: "/s/"), .init(host: "zoom.us", path: "/w/"),
        .init(host: "zoomgov.com", path: "/j/"),
        .init(host: "meet.google.com", path: "/"),
        .init(host: "teams.microsoft.com", path: "/l/meetup-join/"), .init(host: "teams.microsoft.com", path: "/meet/"), .init(host: "teams.live.com", path: "/meet/"),
        .init(host: "webex.com", path: "/"),
        .init(host: "facetime.apple.com", path: "/join"),
        .init(host: "whereby.com", path: "/"), .init(host: "meet.jit.si", path: "/"),
        .init(host: "app.slack.com", path: "/huddle/"), .init(host: "discord.gg", path: "/"),
        .init(host: "gotomeeting.com", path: "/join/"), .init(host: "meet.goto.com", path: "/"), .init(host: "bluejeans.com", path: "/"),
        .init(host: "around.co", path: "/"), .init(host: "chime.aws", path: "/"),
    ]

    static func accepts(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil, url.port == nil,
              let host = url.host?.lowercased() else { return false }
        return services.contains { s in
            (host == s.host || host.hasSuffix("." + s.host)) && url.path.hasPrefix(s.path) && url.path.count > 1
        }
    }

    static func find(in texts: [String?]) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for case let text? in texts where !text.isEmpty {
            let part = String(text.prefix(20_000))
            for m in detector.matches(in: part, range: NSRange(part.startIndex..., in: part)) {
                if let url = m.url, accepts(url) { return url }
            }
        }
        return nil
    }
}

// MARK: - Volume and brightness

enum LevelStep {
    /// macOS moves in sixteenths, or quarters of that with Shift and Option.
    static func next(_ value: Double, up: Bool, fine: Bool) -> Double {
        let steps: Double = fine ? 64 : 16
        let at = value * steps
        let near = at.rounded()
        // Land on whole steps, wherever the level was.
        let target = up ? (abs(at - near) < 0.01 ? near + 1 : at.rounded(.up)) : (abs(at - near) < 0.01 ? near - 1 : at.rounded(.down))
        return min(max(target / steps, 0), 1)
    }
}

/// The special keys on the top row, as macOS reports them in a system-defined event.
enum MediaKey: Equatable, Sendable {
    case volumeUp, volumeDown, mute, brightnessUp, brightnessDown

    /// `data1` and `subtype` of an NSEvent of type systemDefined. Nil for anything else (play, eject, caps lock...).
    static func decode(subtype: Int, data1: Int) -> (key: MediaKey, down: Bool)? {
        guard subtype == 8 else { return nil }
        let key: MediaKey
        switch (data1 >> 16) & 0xFFFF {
        case 0: key = .volumeUp
        case 1: key = .volumeDown
        case 2: key = .brightnessUp
        case 3: key = .brightnessDown
        case 7: key = .mute
        default: return nil
        }
        let state = (data1 >> 8) & 0xFF
        guard state == 0x0A || state == 0x0B else { return nil }
        return (key, state == 0x0A)
    }
}

// MARK: - Shelf

struct ShelfItem: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var name: String
    /// Finds the file again after it's renamed or moved.
    var bookmark: Data
    /// A copy Notchsill made itself (a photo dragged from Photos or a browser), deleted when it leaves the shelf.
    var owned: Bool
}

enum ShelfRules {
    static let limit = 60

    /// Adds files, skipping ones already there. Returns how many didn't fit.
    static func add(_ new: [(url: URL, item: ShelfItem)], to items: inout [ShelfItem], paths: inout [UUID: URL]) -> Int {
        var known = Set(paths.values.map(\.standardizedFileURL.path))
        var left = 0
        for (url, item) in new where known.insert(url.standardizedFileURL.path).inserted {
            if items.count >= limit { left += 1; continue }
            items.append(item)
            paths[item.id] = url
        }
        return left
    }
}
