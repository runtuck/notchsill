// The Settings window, the welcome window and launch at login.

import AppKit
import AVFoundation
import ServiceManagement
import SwiftUI

@MainActor @Observable
final class LoginItem {
    var enabled = false
    var needsApproval = false
    var error: String?

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = "macOS didn’t accept the change. You can add Notchsill in System Settings › General › Login Items."
        }
        read()
    }

    func read() {
        #if !SNAPSHOT && !UITEST
        let status = SMAppService.mainApp.status
        enabled = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
        #endif
    }
}

/// What Settings and the welcome window can do.
@MainActor @Observable
final class AppActions {
    let hub: Hub
    let updater: Updater
    let login = LoginItem()
    var hotkeyTaken = false
    /// Waiting for you to press a new shortcut: the current one is let go so it can be pressed too.
    var recording = false
    @ObservationIgnored var preview: (Bool) -> Void = { _ in }
    var previewing = false
    /// Called after any setting changes.
    @ObservationIgnored var changed: () -> Void = {}

    init(hub: Hub, updater: Updater) {
        self.hub = hub
        self.updater = updater
    }

    func binding<T>(_ path: WritableKeyPath<AppSettings, T>) -> Binding<T> {
        Binding(get: { self.hub.store.settings[keyPath: path] }, set: { self.hub.store.settings[keyPath: path] = $0; self.changed() })
    }

    /// The two modules that need a permission ask for it as you switch them on, never before.
    var calendar: Binding<Bool> {
        Binding(get: { self.hub.store.settings.calendar }, set: { on in
            self.hub.store.settings.calendar = on
            if on { self.hub.calendar.set(on: true, hidden: self.hub.store.settings.hiddenCalendars, ask: true) }
            self.changed()
        })
    }

    var levels: Binding<Bool> {
        Binding(get: { self.hub.store.settings.levels }, set: { on in
            self.hub.store.settings.levels = on
            if on { self.hub.levels.set(on: true, ask: true) }
            self.changed()
        })
    }
}

struct SettingsView: View {
    @Bindable var app: AppActions
    @Bindable var updater: Updater
    @State var page = Page.contents

    enum Page: String, CaseIterable { case contents = "Contents", look = "Look", behavior = "Behavior", general = "General" }

    private var hub: Hub { app.hub }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    AppIconView().frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Notchsill").font(.title2.weight(.semibold))
                        Text("Your music, files and next meeting, in the notch.").foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            if let e = hub.store.fileError { Section { Label(e, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) } }
            Section {
                Picker("Page", selection: $page) { ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden()
            }
            switch page {
            case .contents: modules; beside
            case .look: look
            case .behavior: opening; closing
            case .general: general
            }
        }
        .formStyle(.grouped)
        .toggleStyle(SillSwitch())
        .frame(width: 540)
        .frame(minHeight: 520, idealHeight: 720)
        .modifier(WindowTint())
    }

    @ViewBuilder private var general: some View {
            Section("General") {
                Toggle("Open Notchsill at login", isOn: Binding(get: { app.login.enabled }, set: { app.login.set($0) }))
                if app.login.needsApproval { note("Allow Notchsill in System Settings › General › Login Items.") }
                if let e = app.login.error { note(e) }
                Toggle("Show the menu bar icon", isOn: app.binding(\.menuBarIcon))
                if !hub.store.settings.menuBarIcon { note("To get back here, open Notchsill again from Applications, or click the gear in the open notch.") }
            }
            updates
            Section {
                HStack {
                    Text("Notchsill \(updater.current.description) · free and open source (MIT)").foregroundStyle(.secondary)
                    Spacer()
                    Link("GitHub", destination: URL(string: "https://github.com/runtuck/notchsill")!)
                }
                .font(.callout)
                note("Everything stays on your Mac. The only network request Notchsill makes is the update check, to GitHub.")
            }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func module(_ title: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                note(detail)
            }
        }
    }

    private var modules: some View {
        Section("What’s in the notch") {
            module("Music", hub.player.status == .unavailable ? "This version of macOS doesn’t let Notchsill see what’s playing."
                   : "What’s playing on your Mac, with controls and a sound output switch.", app.binding(\.music))
            if hub.store.settings.music {
                Toggle("Show it beside the notch while music plays", isOn: app.binding(\.showMusicClosed)).padding(.leading, 12)
                Toggle("Add the song’s title", isOn: app.binding(\.showTitle)).disabled(!hub.store.settings.showMusicClosed).padding(.leading, 12)
                Toggle("Animate the bars", isOn: app.binding(\.animateBars)).disabled(!hub.store.settings.showMusicClosed).padding(.leading, 12)
            }
            module("File shelf", "Drop files on the notch, drag them out later, or AirDrop them. Files stay where they are.", app.binding(\.shelf))
            if hub.store.settings.shelf {
                Toggle("Offer the notch when a file drag starts", isOn: app.binding(\.growOnDrag)).padding(.leading, 12)
                Toggle("Take files off the shelf once dragged out", isOn: app.binding(\.removeAfterDrag)).padding(.leading, 12)
            }
            module("Calendar", "Today’s events, a countdown before the next one, and one-click Join. macOS asks for Calendar access.", app.calendar)
            if hub.store.settings.calendar {
                if hub.calendar.access == .denied {
                    fix("Calendar access is off.", .calendar)
                } else if hub.calendar.access == .notAsked {
                    LabeledContent("Calendar access is needed.") { Button("Allow…") { app.calendar.wrappedValue = true } }
                }
                Picker("Start the countdown", selection: app.binding(\.eventLead)) {
                    ForEach([2, 5, 10, 15, 30, 60], id: \.self) { Text("\($0) minutes before").tag($0) }
                }
                .padding(.leading, 12)
                ForEach(hub.calendar.calendars) { c in
                    Toggle(isOn: Binding(get: { !hub.store.settings.hiddenCalendars.contains(c.id) }, set: { on in
                        if on { hub.store.settings.hiddenCalendars.remove(c.id) } else { hub.store.settings.hiddenCalendars.insert(c.id) }
                        app.changed()
                    })) {
                        HStack(spacing: 7) {
                            Circle().fill(Color(rgb: c.color)).frame(width: 9, height: 9)
                            Text(c.title)
                            Text(c.account).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                    }
                    .padding(.leading, 12)
                }
            }
            module("Volume and brightness", "Shows them in the notch instead of macOS’s pop-up. macOS only allows that with Accessibility access. Notchsill gets only the special top-row keys, never your typing.", app.levels)
            if hub.store.settings.levels && !hub.levels.active { fix("Accessibility access is off.", .accessibility) }
            module("Timer", "Three lengths, one click to start. The time left sits beside the notch.", app.binding(\.timers))
            if hub.store.settings.timers {
                LabeledContent("Lengths") {
                    HStack(spacing: 6) { ForEach(0 ..< 3, id: \.self) { length($0) } }
                }
                .padding(.leading, 12)
                Toggle("Ring when time is up", isOn: app.binding(\.timerSound)).padding(.leading, 12)
            }
            module("Power and headphones", "Says so for a moment when you plug in, drop to 20 or 10 percent, or connect headphones.", app.binding(\.alerts))
            module("Clipboard history", "The last things you copied, one click to copy again. It is kept in memory only, never saved or sent, and gone when Notchsill quits. It skips what apps mark as secret and anything copied in the password apps it knows. A password copied somewhere else is kept like any other text.", app.binding(\.clips))
            if hub.store.settings.clips {
                Picker("Remember", selection: app.binding(\.clipLimit)) { ForEach([10, 20, 50], id: \.self) { Text("The last \($0)").tag($0) } }.padding(.leading, 12)
                if hub.clips.denied { fix("macOS keeps Notchsill from reading the clipboard.", .pasteboard) }
            }
            module("Mirror", "Check your camera before a call. The camera is on only while the Mirror tab is open.", app.binding(\.mirror))
        }
    }

    private func length(_ i: Int) -> some View {
        let now = hub.store.settings.timerLengths[i]
        return Picker("Length \(i + 1)", selection: Binding(get: { now }, set: { hub.store.settings.timerLengths[i] = $0; app.changed() })) {
            ForEach(Set([1, 2, 3, 5, 10, 15, 20, 25, 30, 45, 60, 90, 120, 180, now]).sorted(), id: \.self) { Text("\($0) min").tag($0) }
        }
        .labelsHidden().fixedSize()
    }

    private func fix(_ text: String, _ pane: Privacy) -> some View {
        LabeledContent { Button("Open Privacy Settings") { Privacy.open(pane) } } label: {
            Label(text, systemImage: "exclamationmark.triangle.fill").modifier(TintText())
        }
    }

    private var beside: some View {
        Group {
            Section("When nothing else is going on") {
                Picker("Left of the notch", selection: app.binding(\.restLeft)) { ForEach(RestItem.allCases, id: \.self) { Text($0.title).tag($0) } }
                Picker("Right of the notch", selection: app.binding(\.restRight)) { ForEach(RestItem.allCases, id: \.self) { Text($0.title).tag($0) } }
            }
            Section("Tabs") {
                let tabs = hub.store.settings.tabs
                ForEach(tabs, id: \.self) { t in
                    HStack {
                        Text(t.title)
                        Spacer()
                        Button { move(t, -1) } label: { Image(systemName: "chevron.up") }.disabled(t == tabs.first).accessibilityLabel("Move \(t.title) up")
                        Button { move(t, 1) } label: { Image(systemName: "chevron.down") }.disabled(t == tabs.last).accessibilityLabel("Move \(t.title) down")
                    }
                    .buttonStyle(.borderless)
                }
                Picker("Open on", selection: app.binding(\.rememberTab)) {
                    Text("The tab I used last").tag(true)
                    Text("The first tab").tag(false)
                }
                note("Mirror never opens by itself, so the camera only comes on when you choose it.")
            }
        }
    }

    private func move(_ t: HubTab, _ by: Int) {
        var tabs = hub.store.settings.tabs
        guard let i = tabs.firstIndex(of: t), tabs.indices.contains(i + by) else { return }
        tabs.swapAt(i, i + by)
        hub.store.settings.tabOrder = HubTab.order(tabs)
        app.changed()
    }

    private var look: some View {
        let s = hub.store.settings
        return Group {
            Section {
                NotchPreview(hub: hub)
                    .listRowInsets(EdgeInsets())
                HStack {
                    note(app.previewing ? "The notch stays open while you choose." : "Open the notch to watch your changes in it.")
                    Spacer()
                    Button(app.previewing ? "Close the Notch" : "Open the Notch") { app.preview(!app.previewing) }
                }
            }
            Section("Material") {
                if AppSettings.glassExists {
                    Picker("Panel", selection: app.binding(\.material)) { ForEach(Material.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                    if s.material == .glass {
                        Picker("Glass", selection: app.binding(\.glassStyle)) { ForEach(GlassStyle.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                        LabeledContent("Transparency") {
                            HStack {
                                Slider(value: app.binding(\.transparency), in: 0 ... 1) { Text("Transparency") }.labelsHidden().frame(width: 200)
                                Text(s.transparency.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit().frame(width: 42, alignment: .trailing)
                            }
                        }
                        note("The closed notch stays black. Text is easiest to read with Frosted glass or less transparency.")
                    }
                } else {
                    note("Liquid Glass needs macOS 26 or later.")
                }
            }
            Section("Color") {
                LabeledContent("Accent") {
                    HStack(spacing: 8) { ForEach(Accent.allCases, id: \.self) { swatch($0, $0 == s.accent) } }
                }
                Toggle("Color the music from its cover", isOn: app.binding(\.coverColors))
                Toggle("Glow behind the music", isOn: app.binding(\.glow))
            }
            Section("Shape") {
                Picker("Width", selection: app.binding(\.width)) { ForEach(PanelWidth.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                LabeledContent("Corners") {
                    Slider(value: app.binding(\.corners), in: Layout.corners) { Text("Corners") } minimumValueLabel: { Text("Square") } maximumValueLabel: { Text("Round") }
                        .labelsHidden().frame(width: 260)
                }
            }
            Section("Motion") {
                Picker("Opening and closing", selection: app.binding(\.feel)) { ForEach(Feel.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                note("With Reduce Motion on in System Settings, the panel fades instead.")
            }
        }
        .onDisappear { app.preview(false) }
    }

    private func swatch(_ a: Accent, _ on: Bool) -> some View {
        Button { app.binding(\.accent).wrappedValue = a } label: {
            Circle().fill(Color(rgb: a.rgb)).frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(.black.opacity(0.15)))
                .padding(3)
                .overlay(Circle().strokeBorder(Color.primary.opacity(on ? 0.75 : 0), lineWidth: 2).scaleEffect(on ? 1 : 0.8))
                .animation(Move.travel, value: on)
        }
        .buttonStyle(PressStyle(scale: 0.86))
        .help(a.title)
        .accessibilityLabel(a.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var opening: some View {
        Section("Opening") {
            Picker("Open it", selection: app.binding(\.openWith)) { ForEach(OpenOn.allCases, id: \.self) { Text($0.title).tag($0) } }
            note("On a display without a notch, use the middle of the top edge.")
            Toggle("Light up when you point at it", isOn: app.binding(\.hoverLight))
            Toggle("Tap the trackpad lightly too", isOn: app.binding(\.haptics))
            Toggle("Swipe with two fingers", isOn: app.binding(\.swipes))
            note("Down opens it, up closes it, sideways changes tabs.")
            Toggle("Open with a keyboard shortcut", isOn: app.binding(\.hotkey))
            if hub.store.settings.hotkey {
                ShortcutRow(app: app)
                if app.hotkeyTaken && !app.recording { note("Another app already uses \(hub.store.settings.shortcut.title).") }
            }
        }
    }

    private var closing: some View {
        Group {
            Section("Closing") {
                Picker("Close it", selection: app.binding(\.closeOn)) { ForEach(CloseOn.allCases, id: \.self) { Text($0.title).tag($0) } }
                if hub.store.settings.closeOn == .leave {
                    LabeledContent("Wait") {
                        HStack {
                            Slider(value: app.binding(\.closeDelay), in: 0.1 ... 2) { Text("Wait") }.labelsHidden().frame(width: 200)
                            Text("\(hub.store.settings.closeDelay.formatted(.number.precision(.fractionLength(1)))) s").monospacedDigit().frame(width: 38, alignment: .trailing)
                        }
                    }
                }
                note("Clicking the notch again or pressing Esc closes it too.")
            }
            Section("Displays") {
                Picker("Show on", selection: app.binding(\.displays)) { ForEach(DisplayChoice.allCases, id: \.self) { Text($0.title).tag($0) } }
                Picker("Over full-screen apps", selection: app.binding(\.inFullScreen)) { ForEach(FullScreenChoice.allCases, id: \.self) { Text($0.title).tag($0) } }
            }
        }
    }

    private var updates: some View {
        Section("Updates") {
            Toggle("Check for updates automatically (once a day)", isOn: $updater.automatic)
            HStack {
                updateStatus
                Spacer()
                if let v = updater.updateAvailable {
                    Button("What’s New") { updater.openReleasePage() }
                    // Never the default button: Return must not start an update.
                    Button("Update to \(v.description)") { updater.update() }.buttonStyle(.borderedProminent)
                } else {
                    Button("Check for Updates") { updater.check(manual: true) }.disabled(updater.state == .checking || updater.state == .downloading)
                }
            }
        }
    }

    @ViewBuilder private var updateStatus: some View {
        switch updater.state {
        case .idle:
            if let last = updater.lastCheck { Text("Last checked \(last.formatted(.relative(presentation: .named)))").foregroundStyle(.secondary) }
            else { Text("Not checked yet").foregroundStyle(.secondary) }
        case .checking: HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Checking…") }
        case .upToDate: Text("Notchsill is up to date.").foregroundStyle(.secondary)
        case .available(let v): Text("Version \(v.description) is available.")
        case .downloading: HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Updating…") }
        case .failed(let m): Text(m).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct PreviewMaterial: ViewModifier {
    let settings: AppSettings
    let shape: NotchShape

    func body(content: Content) -> some View {
        if #available(macOS 26, *), settings.isGlass {
            let tint = Color.black.opacity(settings.glassTint)
            content.clipShape(shape).glassEffect((settings.glassStyle == .clear ? Glass.clear : .regular).tint(tint), in: shape).environment(\.colorScheme, .dark)
        } else {
            content.background(.black).clipShape(shape)
        }
    }
}

/// The panel in miniature, with your color, width and corners.
struct NotchPreview: View {
    let hub: Hub

    var body: some View {
        let s = hub.store.settings, k = 0.5, w = s.width.points * k, accent = Color(rgb: s.accent.rgb)
        let music = s.coverColors ? Color(red: 0.92, green: 0.45, blue: 0.40) : accent
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.99, green: 0.72, blue: 0.45), Color(red: 0.55, green: 0.32, blue: 0.52)], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Capsule().fill(accent.opacity(0.9)).frame(width: 18, height: 9)
                    Capsule().fill(.white.opacity(0.25)).frame(width: 14, height: 9)
                    Spacer()
                    Circle().fill(.white.opacity(0.25)).frame(width: 9, height: 9)
                }
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(music).frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 7) {
                        Capsule().fill(.white.opacity(0.85)).frame(width: 74, height: 6)
                        Capsule().fill(.white.opacity(0.35)).frame(width: 52, height: 5)
                        Capsule().fill(.white.opacity(0.2)).frame(height: 4).overlay(alignment: .leading) { Capsule().fill(music).frame(width: 44) }
                    }
                }
            }
            .padding(EdgeInsets(top: 6, leading: 15, bottom: 12, trailing: 15))
            .frame(width: w, height: 103, alignment: .top)
            .background { if s.glow { RadialGradient(colors: [music.opacity(0.32), .clear], center: UnitPoint(x: 0.2, y: 0.65), startRadius: 0, endRadius: 110) } }
            .modifier(PreviewMaterial(settings: s, shape: NotchShape(flare: 4, radius: s.corners * k)))
        }
        .frame(height: 140)
        .animation(.spring(response: s.feel.opening.response, dampingFraction: s.feel.opening.damping), value: s)
        .accessibilityHidden(true)
    }
}

/// Shows the shortcut and records a new one.
struct ShortcutRow: View {
    let app: AppActions
    @State private var monitor: Any?
    @State private var hint = false

    var body: some View {
        LabeledContent("Shortcut") {
            HStack {
                if hint && app.recording { Text("Add ⌘, ⌃ or ⌥").font(.callout).foregroundStyle(.secondary) }
                Button(app.recording ? "Press the keys…" : app.hub.store.settings.shortcut.title) { app.recording ? stop() : start() }
                    .accessibilityLabel(app.recording ? "Press the new shortcut, or Escape to cancel" : "Shortcut \(app.hub.store.settings.shortcut.title), click to change")
                if app.hub.store.settings.shortcut != .standard && !app.recording {
                    Button("Reset") { app.binding(\.shortcut).wrappedValue = .standard }
                }
            }
        }
        .onDisappear { stop() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        hint = false
        app.recording = true
        app.changed()
        // Only this window's own key presses, only until one is recorded.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            MainActor.assumeIsolated {
                if e.keyCode == 53 && e.modifierFlags.isDisjoint(with: [.command, .control, .option]) { stop(); return }
                let new = Shortcut(event: e)
                guard new.usable else { hint = true; return }
                app.hub.store.settings.shortcut = new
                stop()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard app.recording else { return }
        app.recording = false
        app.changed()
    }
}

extension NSEvent.ModifierFlags {
    private static let pairs: [(NSEvent.ModifierFlags, UInt32)] = [(.command, 0x100), (.shift, 0x200), (.option, 0x800), (.control, 0x1000)]
    /// To and from the modifier bits Carbon uses for shortcuts.
    var carbon: UInt32 { Self.pairs.reduce(0) { contains($1.0) ? $0 | $1.1 : $0 } }
    init(carbon: UInt32) { self = Self.pairs.reduce([]) { carbon & $1.1 != 0 ? $0.union($1.0) : $0 } }
}

extension Shortcut {
    init(event e: NSEvent) {
        let names: [UInt16: String] = [49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 117: "Forward Delete", 53: "Esc", 123: "←", 124: "→", 125: "↓", 126: "↑",
                                       115: "Home", 119: "End", 116: "Page Up", 121: "Page Down", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7",
                                       100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20"]
        let plain = e.characters(byApplyingModifiers: [])?.uppercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)) ?? ""
        self.init(key: UInt32(e.keyCode), modifiers: e.modifierFlags.carbon, label: names[e.keyCode] ?? plain)
    }
}

/// Windows follow light and dark; the amber needs to be deeper on white.
struct WindowTint: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View { content.tint(scheme == .dark ? Theme.brand : Theme.accentDeep) }
}

/// A switch in Notchsill's amber, read by VoiceOver as a standard switch.
struct SillSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { SillToggle(configuration: configuration) }
}

/// The knob slides first and the setting changes right after it lands: redrawing the page for the new setting takes longer
/// than a frame, and done together it made the slide stutter.
private struct SillToggle: View {
    static let slide = 0.18

    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var enabled
    /// Where you put the switch, until the setting has followed.
    @State private var chosen: Bool?
    @State private var follow: DispatchWorkItem?

    var body: some View {
        let on = chosen ?? configuration.isOn
        HStack(spacing: 8) {
            configuration.label.opacity(enabled ? 1 : 0.5)
            Spacer(minLength: 8)
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule().fill(on ? Color(red: 0.94, green: 0.60, blue: 0.13) : Color.secondary.opacity(0.28))
                Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5).padding(2)
            }
            .frame(width: 30, height: 18)
            .opacity(enabled ? 1 : 0.45)
        }
        .contentShape(Rectangle())
        .onTapGesture { if enabled { flip(to: !on) } }
        .onDisappear { settle() }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }

    private func flip(to value: Bool) {
        withAnimation(.snappy(duration: Self.slide)) { chosen = value }
        follow?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { settle() } }
        follow = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.slide + 0.04, execute: work)
    }

    private func settle() {
        follow?.cancel()
        follow = nil
        guard let value = chosen else { return }
        withAnimation(.snappy(duration: Self.slide)) {
            if configuration.isOn != value { configuration.isOn = value }
            chosen = nil
        }
    }
}

struct AppIconView: View {
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage ?? NSImage()).resizable().interpolation(.high).accessibilityHidden(true)
    }
}

// MARK: - Welcome

struct WelcomeView: View {
    @Bindable var app: AppActions
    let hasNotch: Bool
    let openSettings: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                AppIconView().frame(width: 60, height: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to Notchsill").font(.title2.weight(.semibold))
                    Text("Your music, files and next meeting, in the notch.").foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 12) {
                Image(systemName: "cursorarrow.motionlines").font(.system(size: 20)).modifier(TintText()).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hasNotch ? "Try it: click the notch" : "Try it: click the middle of the top edge").fontWeight(.semibold)
                    Text(hasNotch ? "It lights up when you point at it. On displays without a notch, click the middle of the top edge. Or press \(app.hub.store.settings.shortcut.title)." : "Move the pointer all the way up and it lights up. Or press \(app.hub.store.settings.shortcut.title).")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.09)))

            VStack(alignment: .leading, spacing: 13) {
                row("music.note", "Music", "Works right away, no permission needed.", app.binding(\.music))
                row("tray.full", "File shelf", "Drop files on the notch, drag them out later.", app.binding(\.shelf))
                row("web.camera", "Mirror", "macOS asks for the camera the first time you open it.", app.binding(\.mirror))
                row("calendar", "Calendar", "Today’s events and one-click Join. Needs Calendar access.", app.calendar)
                row("speaker.wave.2", "Volume and brightness", "Replaces macOS’s pop-up. Needs Accessibility access.", app.levels)
            }

            HStack {
                Button("Settings…", action: openSettings)
                Spacer()
                Button("Done", action: close).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .toggleStyle(SillSwitch())
        .padding(24)
        .frame(width: 480)
        .modifier(WindowTint())
    }

    private func row(_ symbol: String, _ title: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 16)).modifier(TintText()).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.medium)
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct TintText: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View { content.foregroundStyle(scheme == .dark ? Theme.brand : Theme.accentDeep) }
}
