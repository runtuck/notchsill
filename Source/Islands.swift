// The panels that hang from the top of each display, and what keeps them there: after sleep, a display being plugged in or
// unplugged, a Space change or a user switch, `reconcile` compares what should be on screen with what is, and fixes it.

import AppKit
import Observation
import SwiftUI

@MainActor @Observable
final class IslandModel {
    var screen: ScreenInfo
    var open = false
    var activity: Activity = .none
    var size: CGSize

    init(screen: ScreenInfo) {
        self.screen = screen
        size = Layout.closedSize(screen, .none)
    }
}

final class IslandPanel: NSPanel {
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onCancel: () -> Void = {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // The panel belongs at the very top, over the menu bar: AppKit must not move it down.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func keyDown(with event: NSEvent) { if !onKey(event) { super.keyDown(with: event) } }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

/// Holds the SwiftUI view, and does the pointer and drop handling itself so both also work while the notch is closed.
final class IslandContainer: NSView {
    weak var island: Island?
    private var area: NSTrackingArea?

    /// Where the black shape is (or is heading), a little larger so its edge isn't twitchy.
    var hot: NSRect {
        guard let island else { return bounds }
        let s = island.model.size
        return NSRect(x: bounds.midX - s.width / 2, y: bounds.maxY - s.height, width: s.width, height: s.height).insetBy(dx: -4, dy: -4).intersection(bounds)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let a = NSTrackingArea(rect: hot, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(a)
        area = a
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { island?.pointer(inside: true) }
    override func mouseExited(with event: NSEvent) { island?.pointer(inside: false) }
    override func mouseDown(with event: NSEvent) { island?.clicked() }

    // While closed, every click opens the panel; while open, the views get them.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let island else { return nil }
        return island.model.open ? super.hitTest(point) : (NSPointInRect(convert(point, from: superview), bounds) ? self : nil)
    }

    // MARK: Drops

    private func accepts(_ info: NSDraggingInfo) -> Bool {
        guard let hub = island?.hub, hub.store.settings.shelf, !hub.draggingOut else { return false }
        return DropReader.hasFiles(info.draggingPasteboard)
    }

    private func overAirDrop(_ info: NSDraggingInfo) -> Bool {
        guard let island, island.model.open, island.hub.tab == .shelf else { return false }
        let p = convert(info.draggingLocation, from: nil)
        let x = bounds.midX - island.model.size.width / 2
        return p.x >= x && p.x <= x + ShelfView.airDropEdge && p.y < bounds.maxY - Layout.strip(island.model.screen)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accepts(sender) else { return [] }
        island?.dropEntered()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accepts(sender) else { return [] }
        let over = overAirDrop(sender)
        if island?.hub.overAirDrop != over { island?.hub.overAirDrop = over }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { island?.dropLeft() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { accepts(sender) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let island, accepts(sender) else { return false }
        let send = overAirDrop(sender)
        let hub = island.hub
        let finish: @MainActor ([URL], Bool) -> Void = { urls, owned in
            hub.shelf.add(urls, owned: owned)
            if send { hub.shelf.airDrop(urls) }
        }
        let files = DropReader.files(sender.draggingPasteboard)
        if files.isEmpty {
            let promised = sender.draggingPasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
            hub.shelf.receive(promised) { finish($0, true) }
        } else {
            finish(files, false)
        }
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) { island?.dropped() }
}

enum DropReader {
    static let types: [NSPasteboard.PasteboardType] = [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    static func hasFiles(_ pb: NSPasteboard) -> Bool { pb.availableType(from: types) != nil }

    static func files(_ pb: NSPasteboard) -> [URL] {
        (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []).map { ($0 as NSURL).filePathURL ?? $0 }
    }
}

/// One display's panel.
@MainActor
final class Island {
    let hub: Hub
    let model: IslandModel
    let panel: IslandPanel
    private let container = IslandContainer()
    private unowned let owner: Islands
    private var hover: DispatchWorkItem?
    private var settle: DispatchWorkItem?
    private var watch: Timer?
    /// Opened with the keyboard: stays until Esc, a click elsewhere, or the pointer comes and goes.
    private var byKey = false
    private var inside = false
    private let born = ProcessInfo.processInfo.systemUptime

    init(screen: ScreenInfo, hub: Hub, owner: Islands) {
        self.hub = hub
        self.owner = owner
        model = IslandModel(screen: screen)
        panel = IslandPanel(contentRect: Layout.closedFrame(screen, .none), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.isExcludedFromWindowsMenu = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.title = "Notchsill"
        panel.setAccessibilityLabel("Notchsill")
        WindowRules.configurePanel(panel, overFullScreen: hub.store.settings.overFullScreen)
        panel.onKey = { [weak self] e in self?.key(e) ?? false }
        panel.onCancel = { [weak self] in self?.close() }

        let host = FirstMouseHost(rootView: IslandView(hub: hub, model: model))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.autoresizingMask = [.width, .height]
        container.island = self
        panel.contentView = container
        host.frame = container.bounds
        container.addSubview(host)
        container.registerForDraggedTypes(DropReader.types)
    }

    // MARK: Showing

    func show() {
        apply(animated: false)
        panel.orderFrontRegardless()
    }

    func discard() {
        hover?.cancel()
        settle?.cancel()
        watch?.invalidate()
        if model.open { model.open = false; owner.panelClosed() }
        container.island = nil
        panel.onKey = { _ in false }
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }

    var targetFrame: NSRect { model.open ? Layout.openFrame(model.screen) : Layout.closedFrame(model.screen, model.activity) }

    /// On screen, where it should be. Asked of the window server, because after sleep AppKit can believe a lost window is fine.
    var healthy: Bool {
        guard panel.isVisible, settle != nil || Layout.same(panel.frame, targetFrame) else { return false }
        // The window server needs a moment to put a new window up.
        guard ProcessInfo.processInfo.systemUptime - born > 0.5 else { return true }
        guard let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(panel.windowNumber)) as? [[String: Any]])?.first else { return false }
        return (info[kCGWindowIsOnscreen as String] as? Bool) == true
    }

    func update(screen: ScreenInfo) {
        guard screen != model.screen else { return }
        let moved = screen.frame != model.screen.frame || screen.notch != model.screen.notch || screen.menuBarHeight != model.screen.menuBarHeight
        model.screen = screen
        if moved {
            if model.open { close() }
            apply(animated: false)
        }
    }

    func update(activity: Activity) {
        guard activity != model.activity else { return }
        model.activity = activity
        if !model.open { apply(animated: true) }
    }

    /// Moves to the size the state calls for. The window first grows to fit both sizes, the shape animates inside it, and then
    /// the window shrinks to exactly the shape, so it never covers more of the screen than you can see.
    private func apply(animated: Bool) {
        let target = targetFrame
        let size = model.open ? Layout.openSize(model.screen) : Layout.closedSize(model.screen, model.activity)
        settle?.cancel()
        settle = nil
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard animated, size != model.size else {
            model.size = size
            panel.setFrame(target, display: true)
            container.updateTrackingAreas()
            return
        }
        let both = target.union(panel.frame)
        if panel.frame != both { panel.setFrame(both, display: true) }
        withAnimation(still ? .linear(duration: 0.12) : .spring(response: model.open ? 0.36 : 0.30, dampingFraction: model.open ? 0.80 : 0.92)) { model.size = size }
        container.updateTrackingAreas()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.settle = nil
                if self.panel.frame != self.targetFrame { self.panel.setFrame(self.targetFrame, display: true) }
                self.container.updateTrackingAreas()
            }
        }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (still ? 0.15 : 0.55), execute: work)
    }

    // MARK: Opening and closing

    func open(key: Bool = false) {
        hover?.cancel()
        if !model.open {
            owner.closeAll(except: self)
            hub.opened()
            byKey = key
            model.open = true
            apply(animated: true)
            startWatch()
            owner.panelOpened()
        }
        if key { panel.makeKeyAndOrderFront(nil) }
    }

    func close() {
        hover?.cancel()
        guard model.open else { return }
        watch?.invalidate()
        watch = nil
        byKey = false
        model.open = false
        apply(animated: true)
        if panel.isKeyWindow { panel.orderOut(nil); panel.orderFrontRegardless() }
        owner.panelClosed()
    }

    var holding: Bool { owner.menuOpen || hub.draggingOut || hub.dropTarget }

    private var pointerIsInside: Bool {
        let p = NSEvent.mouseLocation
        let s = model.size, f = panel.frame
        // The very top row of pixels reports a y equal to the display's top edge, which a rect doesn't contain.
        return NSRect(x: f.midX - s.width / 2, y: f.maxY - s.height, width: s.width, height: s.height + 2).insetBy(dx: -6, dy: -6).contains(p)
    }

    func pointer(inside now: Bool) {
        inside = now
        hover?.cancel()
        if now {
            if model.open { byKey = false; return }
            // Not while a button is down: that's a window or a selection being dragged past.
            guard hub.store.settings.openOn == .hover, NSEvent.pressedMouseButtons == 0 else { return }
            schedule(after: model.screen.notch == nil ? 0.22 : 0.09) { [weak self] in
                guard let self, self.pointerIsInside, NSEvent.pressedMouseButtons == 0 else { return }
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                self.open()
            }
        } else if model.open && !byKey {
            closeSoon()
        }
    }

    func closeSoon(after: Double = 0.28) {
        schedule(after: after) { [weak self] in
            guard let self, self.model.open, !self.holding, !self.byKey, !self.pointerIsInside else { return }
            self.close()
        }
    }

    func clicked() {
        guard !model.open else { return }
        open()
    }

    private func schedule(after: Double, _ body: @escaping @MainActor () -> Void) {
        hover?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { body() } }
        hover = work
        DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: work)
    }

    /// Only while open: catches a pointer that left without macOS saying so.
    private func startWatch() {
        watch?.invalidate()
        let t = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model.open, !self.byKey, !self.holding, !self.pointerIsInside else { return }
                self.close()
            }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        watch = t
    }

    private func key(_ e: NSEvent) -> Bool {
        guard model.open else { return false }
        switch e.keyCode {
        case 53: close()
        case 123: hub.step(-1)
        case 124: hub.step(1)
        case 49 where hub.tab == .home && hub.player.track != nil: hub.player.toggle()
        default: return false
        }
        return true
    }

    func lostKey() { if byKey { close() } }

    // MARK: Drops

    func dropEntered() {
        hub.dropTarget = true
        hub.show(.shelf)
        open()
    }

    func dropLeft() {
        hub.dropTarget = false
        hub.overAirDrop = false
        closeSoon(after: 0.4)
    }

    func dropped() {
        hub.dropTarget = false
        hub.overAirDrop = false
        hub.dragging = false
        // Long enough to see the file land.
        closeSoon(after: 1.2)
    }
}

/// Lets the first click on a button work even though Notchsill isn't the active app.
final class FirstMouseHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class Islands {
    let hub: Hub
    private(set) var islands: [UInt32: Island] = [:]
    private(set) var menuOpen = false
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private var pending: [DispatchWorkItem] = []
    private var monitors: [Any] = []
    private var dragEnd: Timer?
    private var dragCount = NSPasteboard(name: .drag).changeCount
    private var dragLooked: TimeInterval = 0
    /// How often something was missing or misplaced and put back.
    private(set) var repairs = 0

    init(hub: Hub) {
        self.hub = hub
        hub.closePanel = { [weak self] in self?.closeAll(except: nil) }
        hub.dragOutEnded = { [weak self] in self?.islands.values.forEach { $0.closeSoon(after: 0.6) } }
    }

    func start() {
        let app = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
        on(app, NSApplication.didChangeScreenParametersNotification) { $0.schedule([0.05, 0.6, 2]) }
        on(ws, NSWorkspace.activeSpaceDidChangeNotification) { $0.schedule([0, 0.4]) }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            on(ws, name) { $0.hub.calendar.wake(); $0.schedule([0.1, 1, 4]) }
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            on(ws, name) { $0.closeAll(except: nil) }
        }
        // Locking the Mac closes the panel too, so the camera can't stay on behind the lock screen.
        on(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked")) { $0.closeAll(except: nil) }
        on(app, NSMenu.didBeginTrackingNotification) { $0.menuOpen = true }
        on(app, NSMenu.didEndTrackingNotification) { me in
            me.menuOpen = false
            me.islands.values.forEach { $0.closeSoon() }
        }
        on(app, NSWindow.didResignKeyNotification) { me in me.islands.values.filter { !$0.panel.isKeyWindow }.forEach { $0.lostKey() } }
        reconcile()
        observe()
        settingsChanged()
    }

    private func on(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor (Islands) -> Void) {
        tokens.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { body(self) } }
        }))
    }

    /// Display changes arrive in bursts and settle over a second or two, so look right away and again after.
    func schedule(_ delays: [Double]) {
        pending.forEach { $0.cancel() }
        pending = delays.map { d in
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.reconcile() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + d, execute: work)
            return work
        }
    }

    static func screens() -> [ScreenInfo] {
        let full = Spaces.fullScreen()
        return NSScreen.screens.compactMap { s in
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            let notch = ScreenInfo.notchRect(frame: s.frame, safeTop: s.safeAreaInsets.top, left: s.auxiliaryTopLeftArea, right: s.auxiliaryTopRightArea)
            let bar = s.frame.maxY - s.visibleFrame.maxY
            return ScreenInfo(id: id, frame: s.frame, notch: notch, menuBarHeight: bar > 1 ? bar : NSStatusBar.system.thickness, fullScreen: full.contains(id))
        }
    }

    func reconcile() {
        let s = hub.store.settings
        let on = !s.tabs.isEmpty || s.levels
        let want = on ? Layout.visible(Self.screens(), where: s.displays, overFullScreen: s.overFullScreen) : []
        let ids = Set(want.map(\.id))
        for (id, island) in islands where !ids.contains(id) {
            island.discard()
            islands[id] = nil
        }
        let activity = hub.activity
        for screen in want {
            if let island = islands[screen.id] {
                island.update(screen: screen)
                if island.healthy { continue }
                island.discard()
                repairs += 1
            }
            let island = Island(screen: screen, hub: hub, owner: self)
            islands[screen.id] = island
            island.model.activity = activity
            island.show()
        }
    }

    private func observe() {
        withObservationTracking { _ = hub.activity } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observe() } }
        }
        let a = hub.activity
        islands.values.forEach { $0.update(activity: a) }
    }

    func settingsChanged() {
        let s = hub.store.settings
        islands.values.forEach { WindowRules.configurePanel($0.panel, overFullScreen: s.overFullScreen) }
        reconcile()
        watchDrags(s.shelf && s.growOnDrag)
    }

    // MARK: Open state

    func closeAll(except: Island?) { for i in islands.values where i !== except { i.close() } }
    func panelOpened() {}
    func panelClosed() { if !islands.values.contains(where: { $0.model.open }) { hub.closed() } }

    /// The keyboard shortcut: opens on the display with the pointer.
    func toggle() {
        if let open = islands.values.first(where: { $0.model.open }) { open.close(); return }
        let p = NSEvent.mouseLocation
        let here = islands.values.first { NSMouseInRect(p, $0.model.screen.frame, false) } ?? islands.values.first
        here?.open(key: true)
    }

    // MARK: Noticing a file drag

    /// While a mouse button drags, looks (a few times a second at most) whether the drag carries files, so the notch can
    /// offer itself. Mouse movement alone wakes nothing.
    private func watchDrags(_ on: Bool) {
        if !on {
            monitors.forEach { NSEvent.removeMonitor($0) }
            monitors = []
            endDrag()
            return
        }
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] e in
            let t = e.timestamp
            MainActor.assumeIsolated { self?.dragged(t) }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.endDrag() }
        }) { monitors.append(m) }
    }

    private func dragged(_ t: TimeInterval) {
        guard !hub.dragging, t - dragLooked > 0.12 else { return }
        dragLooked = t
        let pb = NSPasteboard(name: .drag)
        guard pb.changeCount != dragCount else { return }
        dragCount = pb.changeCount
        guard !hub.draggingOut, DropReader.hasFiles(pb) else { return }
        hub.dragging = true
        // In case the mouse-up goes to another app without us hearing of it.
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if NSEvent.pressedMouseButtons & 1 == 0 { self?.endDrag() } }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragEnd = timer
    }

    private func endDrag() {
        dragEnd?.invalidate()
        dragEnd = nil
        if hub.dragging { hub.dragging = false }
        if hub.dropTarget { hub.dropTarget = false; hub.overAirDrop = false; islands.values.forEach { $0.closeSoon(after: 1.2) } }
    }
}
