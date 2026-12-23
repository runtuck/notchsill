// Clipboard history: the last things you copied, one click to copy again. Off until you turn it on. It lives in memory only and
// is gone when Notchsill quits or you switch it off. macOS doesn't tell apps when the clipboard changes, so while this is on
// Notchsill compares one number about twice a second; it only reads what you copied when that number has changed.

import AppKit
import ImageIO
import Observation

struct Clip: Identifiable {
    enum Kind { case text, image, file }
    let id = UUID()
    let kind: Kind
    let text: String
    let payload: [[NSPasteboard.PasteboardType: Data]]
    let thumb: NSImage?
    let app: String

    var size: Int { payload.reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.count } } }
}

@MainActor @Observable
final class Clips {
    private(set) var items: [Clip] = []
    /// Just copied again: its row says so for a moment.
    private(set) var copied: UUID?
    private(set) var denied = false
    @ObservationIgnored private var limit = 20
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var count = 0
    @ObservationIgnored private var done: DispatchWorkItem?
    @ObservationIgnored private let board: NSPasteboard

    /// Everything a copy can carry that is worth putting back.
    private static let types: [NSPasteboard.PasteboardType] = [.string, .rtf, .html, .png, .tiff, .fileURL, .URL]

    init(board: NSPasteboard = .general) { self.board = board }

    func set(on: Bool, limit: Int) {
        self.limit = limit
        trim()
        guard on != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard on else { items = []; copied = nil; return }
        // Starts with your next copy, not with what is there already.
        count = board.changeCount
        checkAccess()
        let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        t.tolerance = 0.25
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// macOS can keep an app from reading what others copied.
    func checkAccess() {
        var no = false
        if #available(macOS 15.4, *) { no = board.accessBehavior == .alwaysDeny }
        if no != denied { denied = no }
    }

    func look() {
        guard timer != nil, board.changeCount != count else { return }
        count = board.changeCount
        checkAccess()
        guard !denied else { return }
        let types = Set((board.types ?? []).map(\.rawValue) + (board.pasteboardItems ?? []).flatMap { $0.types.map(\.rawValue) })
        let front = NSWorkspace.shared.frontmostApplication
        guard ClipRules.keeps(types: types, app: front?.bundleIdentifier), let clip = read(from: front?.localizedName ?? "") else { return }
        items.removeAll { $0.payload == clip.payload }
        items.insert(clip, at: 0)
        trim()
    }

    private func read(from app: String) -> Clip? {
        var payload: [[NSPasteboard.PasteboardType: Data]] = [], size = 0
        for item in (board.pasteboardItems ?? []).prefix(200) {
            var one: [NSPasteboard.PasteboardType: Data] = [:]
            for t in Self.types where item.types.contains(t) {
                // The same picture twice is enough once.
                if t == .tiff && one[.png] != nil { continue }
                guard let d = item.data(forType: t), !d.isEmpty else { continue }
                size += d.count
                guard size <= ClipRules.most else { return nil }
                one[t] = d
            }
            if !one.isEmpty { payload.append(one) }
        }
        guard let first = payload.first else { return nil }
        let files = payload.compactMap { $0[.fileURL].flatMap { URL(dataRepresentation: $0, relativeTo: nil) } }
        if let f = files.first {
            let name = ClipRules.preview(f.lastPathComponent)
            return Clip(kind: .file, text: files.count > 1 ? "\(name) and \(files.count - 1) more" : name, payload: payload, thumb: NSWorkspace.shared.icon(forFile: f.path), app: app)
        }
        if let d = first[.string], let s = String(data: d, encoding: .utf8) {
            let line = ClipRules.preview(s)
            return line.isEmpty ? nil : Clip(kind: .text, text: line, payload: payload, thumb: nil, app: app)
        }
        if let d = first[.png] ?? first[.tiff], let (image, w, h) = Self.thumb(d) {
            return Clip(kind: .image, text: "Image, \(w) × \(h)", payload: payload, thumb: image, app: app)
        }
        return nil
    }

    private static func thumb(_ d: Data) -> (NSImage, Int, Int)? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int,
              let c = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 96] as CFDictionary) else { return nil }
        return (NSImage(cgImage: c, size: NSSize(width: c.width / 2, height: c.height / 2)), w, h)
    }

    /// Puts it back on the clipboard, with its formatting.
    func copy(_ clip: Clip) {
        board.clearContents()
        let ok = board.writeObjects(clip.payload.map { one in
            let i = NSPasteboardItem()
            for (t, d) in one { i.setData(d, forType: t) }
            return i
        })
        count = board.changeCount
        guard ok else { return }
        copied = clip.id
        done?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.copied = nil
                // Only now, so the row doesn't run away from the pointer.
                if let k = self.items.firstIndex(where: { $0.id == clip.id }), k > 0 { self.items.insert(self.items.remove(at: k), at: 0) }
            }
        }
        done = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: work)
    }

    func remove(_ id: UUID) { items.removeAll { $0.id == id } }
    func clear() { items = [] }

    private func trim() {
        let n = ClipRules.fits(items.map(\.size), limit: limit)
        if n < items.count { items.removeLast(items.count - n) }
    }

    #if SNAPSHOT || UITEST
    func demo(_ list: [Clip], copied id: UUID? = nil) { items = list; copied = id }
    #endif
}
