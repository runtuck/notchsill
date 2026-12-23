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
            modules
            opening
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
        .formStyle(.grouped)
        .toggleStyle(SillSwitch())
        .frame(width: 540)
        .frame(minHeight: 520, idealHeight: 720)
        .modifier(WindowTint())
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
            module("Mirror", "Check your camera before a call. The camera is on only while the Mirror tab is open.", app.binding(\.mirror))
        }
    }

    private func fix(_ text: String, _ pane: Privacy) -> some View {
        LabeledContent { Button("Open Privacy Settings") { Privacy.open(pane) } } label: {
            Label(text, systemImage: "exclamationmark.triangle.fill").modifier(TintText())
        }
    }

    private var opening: some View {
        Section("Opening") {
            Picker("Open it", selection: app.binding(\.openOn)) { ForEach(OpenOn.allCases, id: \.self) { Text($0.title).tag($0) } }
            Picker("Show on", selection: app.binding(\.displays)) { ForEach(DisplayChoice.allCases, id: \.self) { Text($0.title).tag($0) } }
            note("On a display without a notch, point at the middle of the top edge.")
            Toggle("Open with ⌃⌥N", isOn: app.binding(\.hotkey))
            if app.hotkeyTaken { note("Another app already uses ⌃⌥N.") }
            Toggle("Show over full-screen apps", isOn: app.binding(\.overFullScreen))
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

/// Windows follow light and dark; the amber needs to be deeper on white.
struct WindowTint: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View { content.tint(scheme == .dark ? Theme.accent : Theme.accentDeep) }
}

/// A switch in Notchsill's amber, read by VoiceOver as a standard switch.
struct SillSwitch: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label.opacity(enabled ? 1 : 0.5)
            Spacer(minLength: 8)
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? Color(red: 0.94, green: 0.60, blue: 0.13) : Color.secondary.opacity(0.28))
                Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5).padding(2)
            }
            .frame(width: 30, height: 18)
            .opacity(enabled ? 1 : 0.45)
        }
        .contentShape(Rectangle())
        .onTapGesture { if enabled { withAnimation(.snappy(duration: 0.18)) { configuration.isOn.toggle() } } }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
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
                    Text(hasNotch ? "Try it: point at the notch" : "Try it: point at the middle of the top edge").fontWeight(.semibold)
                    Text(hasNotch ? "On displays without a notch, point at the middle of the top edge. Or press ⌃⌥N." : "Move the pointer all the way up. Or press ⌃⌥N.")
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
    func body(content: Content) -> some View { content.foregroundStyle(scheme == .dark ? Theme.accent : Theme.accentDeep) }
}
