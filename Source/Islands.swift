// The panels that hang from the top of each display, and what keeps them there: after sleep, a display being plugged in or
// unplugged, a Space change or a user switch, `reconcile` compares what should be on screen with what is, and fixes it.

import AppKit
import Observation
import QuartzCore
import SwiftUI

@MainActor @Observable
final class IslandModel {
    var screen: ScreenInfo
    var open = false
    /// The pointer is on the closed notch.
    var hovering = false
    var activity: Activity = .none
    /// What is drawn beside the notch: stays while the wings slide back in.
    var shown: Activity = .none
    /// The open panel's content exists: from the moment you point at the notch until it has closed again.
    var mounted = false

    init(screen: ScreenInfo) { self.screen = screen }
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

/// Draws the notch and handles the pointer and drops itself, so both also work while the notch is closed.
///
/// Everything is laid out once on a still canvas (`Layout.canvas`). Only the black shape, the mask over the content and the
/// content's scale and opacity move, set directly on layers once per screen refresh, so nothing is laid out again mid-motion.
final class IslandContainer: NSView {
    weak var island: Island?
    private var area: NSTrackingArea?
    private let shape = CAShapeLayer()
    private let light = CALayer()
    private let cut = CAShapeLayer()
    private let clip = NSView()
    private let closedBox = NSView()
    private let openBox = NSView()
    /// Drawn by the window server like macOS's own blurs. If a future macOS drops it, the content just fades.
    private let blur: NSObject? = {
        guard let c = NSClassFromString("CAFilter") as? NSObject.Type, c.responds(to: Selector(("filterWithType:"))),
              let f = c.perform(Selector(("filterWithType:")), with: "gaussianBlur")?.takeUnretainedValue() as? NSObject else { return nil }
        f.setValue("blur", forKey: "name")
        f.setValue(0, forKey: "inputRadius")
        return f
    }()
    private var blurring = false
    /// When a click last opened or closed it.
    private var toggled: TimeInterval = 0
    /// Liquid Glass behind the open panel, only while you chose it (macOS 26 and later).
    private var glass: NSView?
    /// In screen coordinates.
    private(set) var canvas = CGRect.zero

    func build(closed: NSView, open: NSView) {
        for v in [self, clip, closedBox, openBox] { v.wantsLayer = true }
        autoresizesSubviews = false
        shape.fillColor = .black
        shape.shadowColor = .black
        shape.shadowRadius = 11
        shape.shadowOffset = CGSize(width: 0, height: -5)
        light.cornerCurve = .continuous
        layer?.addSublayer(shape)
        clip.layer?.mask = cut
        for (box, view) in [(closedBox, closed), (openBox, open)] {
            view.autoresizingMask = [.width, .height]
            view.frame = box.bounds
            box.addSubview(view)
            box.autoresizingMask = [.width, .height]
            box.frame = clip.bounds
            clip.addSubview(box)
        }
        addSubview(clip)
        layer?.addSublayer(light)
        shape.zPosition = -1
        light.zPosition = 1
    }

    func style(_ s: AppSettings) {
        guard #available(macOS 26, *), s.isGlass else {
            glass?.removeFromSuperview()
            glass = nil
            return
        }
        let g = glass as? NSGlassEffectView ?? {
            let g = NSGlassEffectView()
            g.contentView = NSView()
            g.wantsLayer = true
            g.isHidden = true
            addSubview(g, positioned: .below, relativeTo: clip)
            g.layer?.zPosition = -2
            glass = g
            return g
        }()
        let style: NSGlassEffectView.Style = s.glassStyle == .clear ? .clear : .regular
        if g.style != style { g.style = style }
        let tint = NSColor.black.withAlphaComponent(s.glassTint)
        if g.tintColor != tint { g.tintColor = tint }
    }

    /// The glass has the shape's sides and lower corners. Its top edge is above the screen, so it hangs from it.
    private func drawGlass(_ m: NotchMotion, _ p: Pose) -> Double {
        guard #available(macOS 26, *), let g = glass as? NSGlassEffectView else { return 0 }
        let k = m.glassiness
        if g.isHidden != (k <= 0) { g.isHidden = k <= 0 }
        guard k > 0 else { return 0 }
        let mid = shape.frame.minX + canvas.width / 2, top = shape.frame.minY + canvas.height, over = p.radius + 12
        let w = max(p.width - 2 * p.flare, 1)
        let r = CGRect(x: mid - w / 2, y: top - p.height, width: w, height: p.height + over)
        if g.frame != r { g.frame = r }
        let c = min(p.radius, w / 2)
        if abs(g.cornerRadius - c) > 0.01 { g.cornerRadius = c }
        return k
    }

    func setCanvas(_ r: CGRect) {
        canvas = r
        place()
    }

    /// Keeps the canvas still on the screen, whatever the window around it does.
    func place() {
        guard let window else { return }
        let r = CGRect(x: canvas.minX - window.frame.minX, y: canvas.minY - window.frame.minY, width: canvas.width, height: canvas.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if clip.frame != r { clip.frame = r }
        shape.frame = r
        cut.frame = clip.bounds
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        place()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        for l in [shape, cut, light] { l.contentsScale = window?.backingScaleFactor ?? 2 }
    }

    func draw(_ m: NotchMotion, accent: CGColor) {
        let p = m.pose, h = canvas.height, mid = canvas.width / 2
        // Measured down from the top edge of the screen, then turned the way layers count.
        var turn = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
        let path = NotchShape(flare: p.flare, radius: p.radius).path(in: CGRect(x: mid - p.width / 2, y: 0, width: p.width, height: p.height)).cgPath.copy(using: &turn)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.path = path
        cut.path = path
        let clear = drawGlass(m, p)
        shape.opacity = Float(m.shade * (1 - clear))
        shape.shadowPath = path
        shape.shadowOpacity = Float(0.45 * min(max(p.out, 0), 1))
        fade(closedBox, m.besideOpacity)
        fade(openBox, m.contentOpacity)
        focus(m.moving && m.contentOpacity > 0 ? m.contentBlur : 0)
        let k = m.contentScale
        openBox.layer?.sublayerTransform = k == 1 ? CATransform3DIdentity
            : CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(mid, h, 0), k, k, 1), -mid, -h, 0)
        let w = 12 + 18 * p.light
        light.bounds = CGRect(x: 0, y: 0, width: w, height: 3)
        light.cornerRadius = 1.5
        light.position = CGPoint(x: shape.frame.minX + mid, y: shape.frame.minY + h - p.height + 5)
        light.backgroundColor = accent
        light.opacity = Float(p.light)
        CATransaction.commit()
    }

    /// No filter at all at rest, so text is exactly as sharp as anywhere else.
    private func focus(_ radius: Double) {
        guard let blur, let l = openBox.layer, blurring || radius > 0 else { return }
        if radius <= 0 { l.filters = nil; blurring = false; return }
        if !blurring { l.filters = [blur]; blurring = true }
        l.setValue(radius, forKeyPath: "filters.blur.inputRadius")
    }

    private func fade(_ v: NSView, _ a: Double) {
        if v.isHidden != (a <= 0.004) { v.isHidden = a <= 0.004 }
        v.alphaValue = a
    }

    /// Builds and lays out the panel's content now, so the first frames of the opening aren't spent on it.
    func warm() { openBox.subviews.first?.layoutSubtreeIfNeeded() }

    /// Where the black shape is (or is heading), a little larger so its edge isn't twitchy.
    var hot: NSRect {
        guard let island, let window else { return bounds }
        return window.convertFromScreen(island.touchable).insetBy(dx: -4, dy: -4).intersection(bounds)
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
    // The second click of a double click, however slow, must not undo what the first one did.
    // An open panel closes only on the notch: a click that just misses a button does nothing.
    override func mouseDown(with event: NSEvent) {
        guard let island, Layout.clickCounts(since: event.timestamp - toggled, doubleClick: NSEvent.doubleClickInterval) else { return }
        if island.model.open, !Layout.hits(island.notchOnScreen, window?.convertPoint(toScreen: event.locationInWindow) ?? .zero) { return }
        toggled = event.timestamp
        island.clicked()
    }
    override func scrollWheel(with event: NSEvent) { if island?.swiped(event) != true { super.scrollWheel(with: event) } }

    // While closed, every click opens the panel. While open, the views get them, except on the notch itself.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let island else { return nil }
        let p = convert(point, from: superview)
        guard island.model.open else { return Layout.hits(hot, p) ? self : nil }
        if Layout.hits(island.notchOnScreen, window?.convertPoint(toScreen: convert(p, to: nil)) ?? .zero) { return self }
        return super.hitTest(point)
    }

    // MARK: Drops

    private func accepts(_ info: NSDraggingInfo) -> Bool {
        guard let hub = island?.hub, hub.store.settings.shelf, !hub.draggingOut else { return false }
        return DropReader.hasFiles(info.draggingPasteboard)
    }

    private func overAirDrop(_ info: NSDraggingInfo) -> Bool {
        guard let island, island.model.open, island.hub.tab == .shelf else { return false }
        let p = convert(info.draggingLocation, from: nil)
        let x = hot.minX + 4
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
final class Island: NSObject {
    let hub: Hub
    let model: IslandModel
    let panel: IslandPanel
    private let container = IslandContainer()
    private unowned let owner: Islands
    private var motion: NotchMotion
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var overdue: DispatchWorkItem?
    private var hover: DispatchWorkItem?
    private var watch: Timer?
    private var elsewhere: Any?
    private var moves: Any?
    /// Opened with the keyboard: stays until Esc, a click elsewhere, or the pointer comes and goes.
    private var byKey = false
    /// One swipe does one thing.
    private var swipe = CGSize.zero
    private var swipeDone = true
    /// How far two fingers have pulled the notch down (or pushed the panel up) without letting it go yet.
    private var pull = 0.0
    private let born = ProcessInfo.processInfo.systemUptime
    #if UITEST
    var frames: [(CFTimeInterval, Pose)] = []
    var stage: NSView { container }
    #endif

    private var settings: AppSettings { hub.store.settings }
    /// Where the pointer is. Tests put it where they need it.
    static var pointer: () -> CGPoint = { NSEvent.mouseLocation }

    init(screen: ScreenInfo, hub: Hub, owner: Islands) {
        self.hub = hub
        self.owner = owner
        model = IslandModel(screen: screen)
        motion = NotchMotion(Layout.pose(screen, .none, open: false, hover: false))
        panel = IslandPanel(contentRect: Layout.closedFrame(screen, .none), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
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
        WindowRules.configurePanel(panel, overFullScreen: hub.store.settings.inFullScreen != .never)
        panel.onKey = { [weak self] e in self?.key(e) ?? false }
        panel.onCancel = { [weak self] in self?.close() }

        container.island = self
        panel.contentView = container
        container.build(closed: host(ClosedStage(hub: hub, model: model)), open: host(OpenStage(hub: hub, model: model)))
        container.registerForDraggedTypes(DropReader.types)
        container.style(hub.store.settings)
    }

    private func host<V: View>(_ v: V) -> NSView {
        let h = FirstMouseHost(rootView: v)
        h.sizingOptions = []
        h.safeAreaRegions = []
        return h
    }

    // MARK: Showing

    func show() {
        apply(animated: false)
        panel.orderFrontRegardless()
    }

    func discard() {
        hover?.cancel()
        stopLink()
        stopWatch()
        if model.open { model.open = false; owner.panelClosed(); hub.settled() }
        container.island = nil
        panel.onKey = { _ in false }
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }

    /// The window is just the closed notch at rest, and has the open panel's room while anything is out or moving.
    var targetFrame: NSRect {
        model.open || model.hovering || link != nil ? Layout.openFrame(model.screen, width: settings.width.points) : Layout.closedFrame(model.screen, model.activity)
    }

    /// On screen, where it should be. Asked of the window server, because after sleep AppKit can believe a lost window is fine.
    var healthy: Bool {
        guard panel.isVisible, Layout.same(panel.frame, targetFrame) else { return false }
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
            model.hovering = false
            apply(animated: false)
        }
    }

    func update(activity all: Activity) {
        let activity = Layout.activity(all, on: model.screen, over: settings.inFullScreen, player: hub.player.track?.app)
        guard activity != model.activity else { return }
        model.activity = activity
        apply(animated: true)
    }

    /// A setting changed: the new size, corners or color show right away, even while open.
    func restyle() { container.style(settings); apply(animated: true) }

    /// The black shape's size for where it is heading, on the screen.
    var shapeOnScreen: NSRect {
        let p = motion.target, s = model.screen
        return NSRect(x: Layout.centerX(s) - p.width / 2, y: s.frame.maxY - p.height, width: p.width, height: p.height)
    }

    /// Where the pointer counts as on it. On a display without a notch the lit shape is narrower than the strip that lights it.
    var touchable: NSRect {
        model.open ? shapeOnScreen : shapeOnScreen.union(Layout.closedFrame(model.screen, model.activity))
    }

    /// The camera housing, or the same place on a display without one: clicking it closes the open panel.
    var notchOnScreen: NSRect {
        let s = model.screen, w = s.notch?.width ?? Layout.edgeWidth
        return NSRect(x: Layout.centerX(s) - w / 2, y: s.frame.maxY - Layout.strip(s), width: w, height: Layout.strip(s) + 2)
    }

    /// Heads for the look the state calls for. The window takes its full size before anything moves and gives it back when
    /// everything has stopped, and the canvas stays put on the screen through both.
    private func apply(animated: Bool) {
        let s = settings
        var pose = Layout.pose(model.screen, model.activity, open: model.open, hover: model.hovering, light: s.hoverLight, width: s.width.points, corners: s.corners)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if pull != 0, !still { pose = Layout.pulled(pose, by: pull) }
        if model.activity != .none && !model.open { model.shown = model.activity }
        if model.open || model.hovering { model.mounted = true }
        let canvas = Layout.canvas(model.screen, width: s.width.points)
        if canvas != container.canvas { container.setCanvas(canvas) }
        guard animated else {
            stopLink()
            motion.jump(to: pose)
            settle()
            return
        }
        guard pose != motion.target else { container.draw(motion, accent: accent); return }
        startLink()
        fit()
        if model.open { container.warm() }
        motion.aim(at: pose, feel: s.feel, reduceMotion: still, following: pull != 0)
        container.draw(motion, accent: accent)
        container.updateTrackingAreas()
    }

    private var accent: CGColor { CGColor(srgbRed: settings.accent.rgb[0], green: settings.accent.rgb[1], blue: settings.accent.rgb[2], alpha: 1) }

    private func fit() {
        if panel.frame != targetFrame { panel.setFrame(targetFrame, display: true) }
        container.place()
        aimClicks()
    }

    private func settle() {
        fit()
        if !model.open {
            if !model.hovering { model.mounted = false }
            owner.settled()
            model.shown = model.activity
            // Gives the keyboard back. Only now: hiding the window for an instant would show in the middle of the closing.
            if panel.isKeyWindow { panel.orderOut(nil); panel.orderFrontRegardless() }
        }
        container.draw(motion, accent: accent)
        container.updateTrackingAreas()
    }

    // MARK: The clock

    private func startLink() {
        overdue?.cancel()
        // A display that is asleep never ticks: don't wait for it forever.
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.link != nil else { return }
                self.stopLink()
                self.motion.finish()
                self.settle()
            }
        }
        overdue = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
        guard link == nil else { return }
        last = 0
        let l = container.displayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stopLink() {
        overdue?.cancel()
        overdue = nil
        link?.invalidate()
        link = nil
    }

    @objc private func tick(_ l: CADisplayLink) {
        // Aimed at when the frame will be seen, not at when this ran, so a late callback doesn't show as a wobble.
        let now = l.targetTimestamp
        motion.step(last == 0 ? l.duration : now - last)
        last = now
        #if UITEST
        frames.append((CACurrentMediaTime(), motion.pose))
        #endif
        if motion.moving {
            container.draw(motion, accent: accent)
            pointerMoved()
        } else {
            stopLink()
            settle()
        }
    }

    #if SNAPSHOT
    /// Moves on by hand, for pictures of the motion without a screen.
    func advance(_ dt: Double) {
        overdue?.cancel()
        link?.isPaused = true
        motion.step(dt)
        if motion.moving { container.draw(motion, accent: accent); pointerMoved() } else { stopLink(); settle() }
    }
    var stage: IslandContainer { container }
    var pose: Pose { motion.pose }
    #endif

    // MARK: Opening and closing

    func open(key: Bool = false) {
        hover?.cancel()
        hover = nil
        if !model.open {
            owner.closeAll(except: self)
            hub.opened()
            byKey = key
            pull = 0
            model.open = true
            apply(animated: true)
            aimClicks()
            startWatch()
            owner.panelOpened()
        }
        if key { panel.makeKeyAndOrderFront(nil) }
    }

    func close() {
        hover?.cancel()
        hover = nil
        guard model.open else { return }
        byKey = false
        pull = 0
        model.open = false
        // Closed with the pointer still on the notch: it stays lit, ready to open again.
        model.hovering = Layout.hits(notchOnScreen, Self.pointer())
        if !model.hovering { stopWatch() }
        apply(animated: true)
        owner.panelClosed()
    }

    var holding: Bool { owner.previewing || owner.menuOpen || hub.draggingOut || hub.dropTarget }

    /// Stays when the pointer leaves: opened with the keyboard, or because you chose to close it yourself.
    private var staying: Bool { byKey || settings.closeOn == .click }

    private var pointerIsInside: Bool {
        Layout.hits(touchable.insetBy(dx: -6, dy: -6), Self.pointer())
    }

    func pointer(inside now: Bool) {
        hover?.cancel()
        hover = nil
        defer { aimClicks() }
        if now {
            if model.open { byKey = false; return }
            // Not while a button is down: that's a window or a selection being dragged past.
            guard !model.hovering, NSEvent.pressedMouseButtons == 0 else { return }
            model.hovering = true
            apply(animated: true)
            startWatch()
            if settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            guard settings.openWith == .hover else { return }
            schedule(after: model.screen.notch == nil ? 0.22 : 0.12) { [weak self] in
                guard let self, self.pointerIsInside, NSEvent.pressedMouseButtons == 0 else { return }
                self.open()
            }
        } else if model.open {
            closeSoon()
        } else {
            unhover()
        }
    }

    /// Near enough to click. A little less than where the pointer counts as gone, so the two never take turns.
    private var pointerIsOn: Bool { Layout.hits(touchable.insetBy(dx: -3, dy: -3), Self.pointer()) }

    /// Says outright whether the window takes clicks. Left alone, macOS works it out from what is drawn, but keeps an old answer
    /// when the window grows: the notch lit up and the click went to whatever was behind it. While the window is larger than
    /// what you see of it, it takes clicks only with the pointer on the notch or the panel, so nothing around it is blocked.
    private func aimClicks() {
        let takes = Layout.takesClicks(small: Layout.same(panel.frame, Layout.closedFrame(model.screen, model.activity)), pointerOn: pointerIsOn,
                                       dragging: hub.dragging || hub.draggingOut || hub.dropTarget)
        if panel.ignoresMouseEvents == takes || !aimed { panel.ignoresMouseEvents = !takes; aimed = true }
    }
    private var aimed = false

    /// A window that ignores clicks isn't told about the pointer either, so this looks: on every frame while it moves, and
    /// whenever the pointer moves while it is lit or open.
    func pointerMoved() {
        let ignored = panel.ignoresMouseEvents
        aimClicks()
        if ignored, !panel.ignoresMouseEvents, pointerIsOn { pointer(inside: true) }
    }

    private func unhover() {
        guard model.hovering, !model.open else { return }
        pull = 0
        model.hovering = false
        stopWatch()
        apply(animated: true)
    }

    func closeSoon(after: Double? = nil) {
        // After a drop it always closes by itself: you never clicked to open it.
        let own = after != nil
        guard model.open, !(own ? byKey : staying) else { return }
        schedule(after: after ?? settings.closeDelay) { [weak self] in
            guard let self, self.model.open, !self.holding, !(own ? self.byKey : self.staying), !self.pointerIsInside else { return }
            self.close()
        }
    }

    func clicked() { if model.open { close() } else { open() } }

    /// Two fingers on a trackpad: down opens, up closes, sideways changes tabs. Returns whether it was for us.
    func swiped(_ e: NSEvent) -> Bool {
        guard settings.swipes, e.hasPreciseScrollingDeltas else { return false }
        if e.phase == .began || e.phase == .mayBegin { swipe = .zero; swipeDone = false }
        if e.phase == .ended || e.phase == .cancelled { swipeDone = true; pulled(0) }
        guard !swipeDone, e.phase != [] else { return true }
        // The way the fingers move, whichever way you have scrolling set.
        let way: CGFloat = e.isDirectionInvertedFromDevice ? 1 : -1
        swipe.width += e.scrollingDeltaX * way
        swipe.height += e.scrollingDeltaY * way
        if abs(swipe.height) > 30, abs(swipe.height) > abs(swipe.width) * 1.5 {
            if swipe.height > 0, !model.open { swipeDone = true; open() } else if swipe.height < 0, model.open { swipeDone = true; close() }
        } else if model.open, abs(swipe.width) > 44, abs(swipe.width) > abs(swipe.height) * 1.5 {
            swipeDone = true
            pulled(0)
            hub.step(swipe.width < 0 ? 1 : -1)
            if settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        } else if abs(swipe.height) > abs(swipe.width) * 1.2 {
            pulled(model.open ? min(swipe.height, 0) : max(swipe.height, 0))
        }
        return true
    }

    private func pulled(_ d: Double) {
        guard d != pull else { return }
        pull = d
        apply(animated: true)
    }

    private func schedule(after: Double, _ body: @escaping @MainActor () -> Void) {
        hover?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.hover = nil; body() } }
        hover = work
        DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: work)
    }

    /// Only while lit or open: catches a pointer that left without macOS saying so, and a click in another app.
    private func startWatch() {
        if elsewhere == nil {
            elsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.model.open, !self.holding, !self.pointerIsInside else { return }
                    self.close()
                }
            }
        }
        if moves == nil {
            moves = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
                MainActor.assumeIsolated { self?.pointerMoved() }
            }
        }
        watch?.invalidate()
        let t = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pointerMoved()
                guard !self.pointerIsInside else { return }
                if !self.model.open { self.unhover() } else if self.hover == nil, !self.holding { self.closeSoon() }
            }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        watch = t
    }

    private func stopWatch() {
        watch?.invalidate()
        watch = nil
        if let elsewhere { NSEvent.removeMonitor(elsewhere) }
        elsewhere = nil
        if let moves { NSEvent.removeMonitor(moves) }
        moves = nil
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
    /// Held open next to Settings, so you can see a change as you make it.
    private(set) var previewing = false

    func preview(_ on: Bool, near window: NSWindow?) {
        guard on != previewing else { return }
        previewing = on
        if on {
            let id = window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            (id.flatMap { islands[$0] } ?? islands.values.first)?.open()
        } else {
            closeAll(except: nil)
        }
        previewChanged(on)
    }
    var previewChanged: (Bool) -> Void = { _ in }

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
        let full = Spaces.fullScreenApps()
        return NSScreen.screens.compactMap { s in
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            let notch = ScreenInfo.notchRect(frame: s.frame, safeTop: s.safeAreaInsets.top, left: s.auxiliaryTopLeftArea, right: s.auxiliaryTopRightArea)
            let bar = s.frame.maxY - s.visibleFrame.maxY
            return ScreenInfo(id: id, frame: s.frame, notch: notch, menuBarHeight: bar > 1 ? bar : NSStatusBar.system.thickness, fullScreen: full[id] != nil, fullScreenApps: full[id] ?? [])
        }
    }

    func reconcile() {
        let s = hub.store.settings
        let on = !s.tabs.isEmpty || s.levels || s.alerts
        let want = on ? Layout.visible(Self.screens(), where: s.displays, over: s.inFullScreen) : []
        let ids = Set(want.map(\.id))
        for (id, island) in islands where !ids.contains(id) {
            island.discard()
            islands[id] = nil
        }
        let activity = hub.activity
        for screen in want {
            if let island = islands[screen.id] {
                island.update(screen: screen)
                island.update(activity: activity)
                if island.healthy { continue }
                island.discard()
                repairs += 1
            }
            let island = Island(screen: screen, hub: hub, owner: self)
            islands[screen.id] = island
            island.model.activity = Layout.activity(activity, on: screen, over: s.inFullScreen, player: hub.player.track?.app)
            island.show()
        }
    }

    private func observe() {
        withObservationTracking { _ = hub.activity; _ = hub.player.track?.app } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observe() } }
        }
        let a = hub.activity
        islands.values.forEach { $0.update(activity: a) }
    }

    func settingsChanged() {
        let s = hub.store.settings
        islands.values.forEach { WindowRules.configurePanel($0.panel, overFullScreen: s.inFullScreen != .never); $0.restyle() }
        reconcile()
        watchDrags(s.shelf && s.growOnDrag)
    }

    // MARK: Open state

    func closeAll(except: Island?) { for i in islands.values where i !== except { i.close() } }
    func panelOpened() {}
    func panelClosed() {
        if previewing { previewing = false; previewChanged(false) }
        if !islands.values.contains(where: { $0.model.open }) { hub.closed() }
    }

    func settled() { if !islands.values.contains(where: { $0.model.open }) { hub.settled() } }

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
