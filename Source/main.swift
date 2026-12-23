// Notchsill: music, files, your next meeting, volume and a mirror in the Mac's notch, and at the top of displays without one.

import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    // NOTCHSILL_DATA_DIR keeps test runs away from your real settings.
    let store = Store(folder: ProcessInfo.processInfo.environment["NOTCHSILL_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? Store.defaultFolder)
    #if UITEST
    lazy var hub = Hub(store: store, board: NSPasteboard(name: .init("io.github.runtuck.notchsill.uitest")))
    #else
    lazy var hub = Hub(store: store)
    #endif
    lazy var updater = Updater(store: store)
    lazy var actions = AppActions(hub: hub, updater: updater)
    lazy var islands = Islands(hub: hub)
    lazy var hotkey = Hotkey { [weak self] in self?.islands.toggle() }
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    private var signalSources: [DispatchSourceSignal] = []
    private var firstRunObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        actions.changed = { [weak self] in self?.settingsChanged() }
        actions.preview = { [weak self] on in self?.islands.preview(on, near: self?.settingsWindow) }
        islands.previewChanged = { [weak self] on in self?.actions.previewing = on }
        hub.openSettings = { [weak self] in self?.showSettings() }
        hub.start()
        islands.start()
        settingsChanged()
        observe()
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }
        #if UITEST
        UITest.start(self)
        #else
        if !store.settings.onboarded { showWelcomeWhenNotFullScreen() }
        #endif
    }

    func applicationWillTerminate(_ notification: Notification) {
        hub.mirror.stop()
        hub.player.set(on: false)
        hub.levels.set(on: false)
        hub.alerts.set(on: false)
        store.save()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // Back from System Settings: a permission may have changed.
        hub.levels.checkTrust()
        if store.settings.calendar { hub.calendar.wake() }
    }

    func settingsChanged() {
        hub.apply()
        islands.settingsChanged()
        actions.hotkeyTaken = !hotkey.set(store.settings.hotkey && !actions.recording ? store.settings.shortcut : nil)
        updateStatusItem()
    }

    private func observe() {
        withObservationTracking { _ = updater.updateAvailable } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observe() } }
        }
        updateStatusItem()
    }

    // MARK: Menu bar icon

    private func updateStatusItem() {
        // An update waiting is worth showing the icon for, even if you hid it.
        guard store.settings.menuBarIcon || updater.updateAvailable != nil else {
            if let s = statusItem { NSStatusBar.system.removeStatusItem(s) }
            statusItem = nil
            return
        }
        if statusItem == nil {
            let s = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            s.autosaveName = "Notchsill"
            let menu = NSMenu()
            menu.delegate = self
            s.menu = menu
            statusItem = s
        }
        statusItem?.button?.image = StatusIcon.image(dot: updater.updateAvailable != nil)
        statusItem?.button?.toolTip = updater.updateAvailable.map { "Notchsill · version \($0.description) is available" } ?? "Notchsill"
        statusItem?.button?.setAccessibilityLabel("Notchsill")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, _ key: String = "", mask: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = mask
            item.target = self
            menu.addItem(item)
            return item
        }
        let hot = store.settings.hotkey && !actions.hotkeyTaken
        let keys = store.settings.shortcut
        let mask = NSEvent.ModifierFlags(carbon: keys.modifiers)
        // A menu can only draw single characters; other keys go in the title.
        let plain = keys.label.count == 1
        add("Open the Notch" + (hot && !plain ? "  (\(keys.title))" : ""), #selector(menuOpen), hot && plain ? keys.label.lowercased() : "", mask: mask).isEnabled = !islands.islands.isEmpty
        menu.addItem(.separator())
        if let v = updater.updateAvailable {
            add("Update to Notchsill \(v.description)", #selector(menuUpdate)).image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        }
        _ = add("Settings…", #selector(menuSettings), ",")
        add("Check for Updates…", #selector(menuCheck)).isEnabled = updater.state != .checking && updater.state != .downloading
        menu.addItem(.separator())
        _ = add("Quit Notchsill", #selector(menuQuit), "q")
    }

    @objc private func menuOpen() {
        // After the menu has closed, so its end doesn't close the panel again.
        DispatchQueue.main.async { MainActor.assumeIsolated { self.islands.toggle() } }
    }
    @objc private func menuUpdate() { updater.update() }
    @objc private func menuSettings() { showSettings() }
    @objc private func menuCheck() {
        updater.check(manual: true)
        showSettings()
    }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    // MARK: Windows

    /// The welcome waits until you're out of a full-screen app instead of pulling you out of it.
    private func showWelcomeWhenNotFullScreen() {
        if Spaces.fullScreen().isEmpty { showWelcome(); return }
        guard firstRunObserver == nil else { return }
        firstRunObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Spaces.fullScreen().isEmpty else { return }
                if let token = self.firstRunObserver { NSWorkspace.shared.notificationCenter.removeObserver(token) }
                self.firstRunObserver = nil
                if !self.store.settings.onboarded { self.showWelcome() }
            }
        }
    }

    private func makeWindow(_ content: NSViewController, title: String, autosave: String) -> NSWindow {
        let w = NSWindow(contentViewController: content)
        w.title = title
        w.styleMask = [.titled, .closable, .miniaturizable]
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        w.setFrameAutosaveName(autosave)
        WindowRules.configureSettings(w)
        return w
    }

    private func present(_ w: NSWindow?) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        w?.makeKeyAndOrderFront(nil)
    }

    func showWelcome() {
        store.settings.onboarded = true
        if welcomeWindow == nil {
            let view = WelcomeView(app: actions, hasNotch: NSScreen.screens.contains { $0.safeAreaInsets.top > 0 },
                                   openSettings: { [weak self] in self?.showSettings() }, close: { [weak self] in self?.welcomeWindow?.performClose(nil) })
            welcomeWindow = makeWindow(NSHostingController(rootView: view), title: "Welcome to Notchsill", autosave: "NotchsillWelcome")
        }
        present(welcomeWindow)
    }

    func showSettings() {
        actions.login.read()
        hub.levels.checkTrust()
        if settingsWindow == nil {
            settingsWindow = makeWindow(NSHostingController(rootView: SettingsView(app: actions, updater: updater)), title: "Notchsill Settings", autosave: "NotchsillSettings")
        }
        present(settingsWindow)
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        if closing === settingsWindow { islands.preview(false, near: nil) }
        let others = [settingsWindow, welcomeWindow].compactMap { $0 }.filter { $0 !== closing && $0.isVisible }
        // Back to a menu bar–only app once its windows close.
        if others.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }
}

/// The menu bar icon: a screen with a notch and a sill under it, with a dot when an update is waiting.
enum StatusIcon {
    @MainActor static func image(dot: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 20, height: 16), flipped: true) { _ in
            NSColor.black.set()
            let screen = NSBezierPath(roundedRect: NSRect(x: 1.75, y: 1.75, width: 16.5, height: 12.5), xRadius: 3, yRadius: 3)
            screen.lineWidth = 1.5
            screen.stroke()
            NSBezierPath(roundedRect: NSRect(x: 6, y: 1, width: 8, height: 5), xRadius: 1.8, yRadius: 1.8).fill()
            NSBezierPath(roundedRect: NSRect(x: 5, y: 8, width: 10, height: 1.6), xRadius: 0.8, yRadius: 0.8).fill()
            if dot {
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(ovalIn: NSRect(x: 12.5, y: 9, width: 7.5, height: 7.5)).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
                NSBezierPath(ovalIn: NSRect(x: 14, y: 10.5, width: 5, height: 5)).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

#if SNAPSHOT
MainActor.assumeIsolated { _ = NSApplication.shared; Snapshot.run() }
#else
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
#endif
