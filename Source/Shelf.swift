// The file shelf: drop files on the notch, drag them out somewhere else later, or AirDrop them. The shelf remembers where
// files are (bookmarks); it doesn't copy or move them. Only things dragged as data (a photo from Photos or a browser)
// are saved, in Notchsill's own folder, because there is no file to point to.

import AppKit
import Observation
import QuickLookThumbnailing
import SwiftUI

@MainActor @Observable
final class ShelfModel {
    private(set) var items: [ShelfItem] = []
    private(set) var urls: [UUID: URL] = [:]
    private(set) var thumbs: [UUID: NSImage] = [:]
    private(set) var missing: Set<UUID> = []
    /// A short message, such as when the shelf is full.
    private(set) var note: String?
    /// Files are being saved by the app you dragged from.
    private(set) var receiving = 0
    @ObservationIgnored private let store: Store
    @ObservationIgnored private var noteClear: DispatchWorkItem?
    @ObservationIgnored private let promises: OperationQueue = {
        let q = OperationQueue()
        q.qualityOfService = .userInitiated
        return q
    }()

    init(store: Store) { self.store = store }

    /// Loads the shelf from last time, and deletes saved copies that are no longer on it.
    func load() {
        let saved = store.loadShelf()
        items = saved ?? []
        var stale = false
        for i in items.indices {
            var old = false
            guard let url = try? URL(resolvingBookmarkData: items[i].bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil,
                                     bookmarkDataIsStale: &old) else { missing.insert(items[i].id); continue }
            urls[items[i].id] = url
            if old, let fresh = try? url.bookmarkData() { items[i].bookmark = fresh; stale = true }
        }
        if stale { store.saveShelf(items) }
        if saved != nil { purge() }
        refresh()
    }

    /// Saved copies are deleted here, at launch, never while another app may still be reading one.
    private func purge() {
        let keep = Set(items.filter(\.owned).compactMap { urls[$0.id]?.deletingLastPathComponent().lastPathComponent })
        // If an owned item couldn't be found this time, don't guess.
        guard !items.contains(where: { $0.owned && urls[$0.id] == nil }) else { return }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: store.droppedFolder.path)) ?? [] where UUID(uuidString: name) != nil && !keep.contains(name) {
            try? FileManager.default.removeItem(at: store.droppedFolder.appendingPathComponent(name))
        }
    }

    /// Notices files that were deleted, renamed or came back. Runs when the shelf opens, not on a timer.
    func refresh() {
        var gone: Set<UUID> = []
        for item in items {
            if let u = urls[item.id], FileManager.default.fileExists(atPath: u.path) { loadThumb(item.id, u); continue }
            var old = false
            if let u = try? URL(resolvingBookmarkData: item.bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &old),
               FileManager.default.fileExists(atPath: u.path) {
                urls[item.id] = u
                loadThumb(item.id, u)
            } else {
                gone.insert(item.id)
            }
        }
        if gone != missing { missing = gone }
    }

    func name(_ item: ShelfItem) -> String { urls[item.id]?.lastPathComponent ?? item.name }

    /// The files that are really there.
    var available: [URL] { items.compactMap { missing.contains($0.id) ? nil : urls[$0.id] } }

    func add(_ files: [URL], owned: Bool = false) {
        let new = files.filter(\.isFileURL).compactMap { url -> (url: URL, item: ShelfItem)? in
            guard let mark = try? url.bookmarkData() else { return nil }
            return (url, ShelfItem(id: UUID(), name: url.lastPathComponent, bookmark: mark, owned: owned))
        }
        let left = ShelfRules.add(new, to: &items, paths: &urls)
        if left > 0 { say("The shelf holds \(ShelfRules.limit) files. \(left) didn’t fit.") }
        else if new.count < files.count { say("Some items couldn’t be added.") }
        store.saveShelf(items)
        refresh()
    }

    /// Files another app writes for us when dropped (Photos, Mail, browsers).
    func receive(_ receivers: [NSFilePromiseReceiver], then: @escaping @MainActor ([URL]) -> Void) {
        for r in receivers {
            let folder = store.droppedFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
            guard (try? SafeFile.folder(folder)) != nil else { say("Couldn’t save the dropped item."); continue }
            receiving += 1
            r.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: promises) { url, error in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self.receiving = max(0, self.receiving - 1)
                        // Only a file really inside the folder we gave.
                        guard error == nil, url.standardizedFileURL.deletingLastPathComponent().path == folder.standardizedFileURL.path else {
                            self.say("Couldn’t save the dropped item.")
                            return
                        }
                        then([url])
                    }
                }
            }
        }
    }

    func remove(_ ids: Set<UUID>) {
        items.removeAll { ids.contains($0.id) }
        for id in ids { urls[id] = nil; thumbs[id] = nil; missing.remove(id) }
        store.saveShelf(items)
    }

    func clear() { remove(Set(items.map(\.id))) }

    func open(_ id: UUID) { if let u = urls[id], !missing.contains(id) { NSWorkspace.shared.open(u) } }
    func reveal(_ id: UUID) { if let u = urls[id] { NSWorkspace.shared.activateFileViewerSelecting([u]) } }

    func airDrop(_ files: [URL]) {
        guard !files.isEmpty else { return }
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: files) else {
            say("AirDrop isn’t available. Check that Wi-Fi and Bluetooth are on.")
            return
        }
        NSApp.activate()
        service.perform(withItems: files)
    }

    func say(_ text: String) {
        note = text
        noteClear?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.note = nil } }
        noteClear = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func loadThumb(_ id: UUID, _ url: URL) {
        guard thumbs[id] == nil else { return }
        thumbs[id] = NSWorkspace.shared.icon(forFile: url.path)
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 64, height: 64), scale: 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
            guard let cg = rep?.cgImage else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard self.urls[id] != nil else { return }
                    self.thumbs[id] = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
                }
            }
        }
    }

    #if SNAPSHOT || UITEST
    func demo(_ list: [(String, NSImage)]) {
        items = list.map { ShelfItem(id: UUID(), name: $0.0, bookmark: Data(), owned: false) }
        thumbs = Dictionary(uniqueKeysWithValues: zip(items.map(\.id), list.map(\.1)))
        urls = Dictionary(uniqueKeysWithValues: items.map { ($0.id, URL(fileURLWithPath: "/demo/\($0.name)")) })
        missing = []
    }
    #endif
}

/// Starts real file drags from the shelf (one file, or all of them), and handles double-click and the context menu.
struct FileDragArea: NSViewRepresentable {
    let hub: Hub
    let ids: [UUID]
    var label: String

    func makeNSView(context: Context) -> FileDragView { FileDragView() }

    func updateNSView(_ v: FileDragView, context: Context) {
        v.hub = hub
        v.ids = ids
        v.toolTip = label
        v.setAccessibilityElement(true)
        v.setAccessibilityRole(.button)
        v.setAccessibilityLabel(label)
    }
}

@MainActor
final class FileDragView: NSView, NSDraggingSource {
    weak var hub: Hub?
    var ids: [UUID] = []
    private var start: NSPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        start = event.locationInWindow
        if event.clickCount == 2, ids.count == 1 { hub?.shelf.open(ids[0]) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let hub, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 3 else { return }
        self.start = nil
        let files = ids.filter { !hub.shelf.missing.contains($0) }.compactMap { id in hub.shelf.urls[id].map { (id, $0) } }
        guard !files.isEmpty else { return }
        let point = convert(event.locationInWindow, from: nil)
        let items = files.enumerated().map { i, f in
            let item = NSDraggingItem(pasteboardWriter: f.1 as NSURL)
            let image = hub.shelf.thumbs[f.0] ?? NSWorkspace.shared.icon(forFile: f.1.path)
            let k = 48 / max(image.size.width, image.size.height, 1)
            let size = NSSize(width: image.size.width * k, height: image.size.height * k)
            let shift = CGFloat(min(i, 4)) * 4
            item.setDraggingFrame(NSRect(x: point.x - size.width / 2 + shift, y: point.y - size.height / 2 - shift, width: size.width, height: size.height), contents: image)
            return item
        }
        hub.draggingOut = true
        let session = beginDraggingSession(with: items, event: event, source: self)
        session.draggingFormation = .pile
        dragged = files.map(\.0)
    }

    private var dragged: [UUID] = []

    override func mouseUp(with event: NSEvent) { start = nil }

    override func accessibilityPerformPress() -> Bool {
        guard ids.count == 1 else { return false }
        hub?.shelf.open(ids[0])
        return true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        guard let hub else { return }
        let done = dragged
        dragged = []
        if operation != [], hub.store.settings.removeAfterDrag { hub.shelf.remove(Set(done)) }
        else { hub.shelf.refresh() }
        hub.draggingOut = false
        hub.dragOutEnded()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard ids.count == 1 else { return nil }
        let menu = NSMenu()
        for (title, action) in [("Open", #selector(openFile)), ("Show in Finder", #selector(revealFile)), ("AirDrop…", #selector(airDropFile)),
                                ("Remove from Shelf", #selector(removeFile))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    @objc private func openFile() { if let id = ids.first { hub?.shelf.open(id) } }
    @objc private func revealFile() { if let id = ids.first { hub?.shelf.reveal(id) } }
    @objc private func airDropFile() { if let id = ids.first, let u = hub?.shelf.urls[id] { hub?.shelf.airDrop([u]) } }
    @objc private func removeFile() { if let id = ids.first { hub?.shelf.remove([id]) } }
}
