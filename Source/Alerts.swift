// The timer, and the brief notices when you plug in, run low or connect headphones. macOS says when power or sound devices
// change; nothing polls.

import AppKit
import CoreAudio
import Observation

@MainActor @Observable
final class TimerModel {
    private(set) var running: Countdown?
    /// The last one, for the notch while it closes and for starting it again.
    private(set) var last: Countdown?
    /// It ran out and you haven't looked yet.
    private(set) var done = false
    @ObservationIgnored private let store: Store
    @ObservationIgnored private var alarm: Timer?
    @ObservationIgnored private var bell: Timer?
    @ObservationIgnored private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    init(store: Store) { self.store = store }

    /// Picks up a timer that was running when Notchsill quit, for example to update.
    func load() {
        guard store.settings.timers, let c = store.settings.countdown else { return }
        if c.usable(at: Date()) { set(c) } else { store.settings.countdown = nil }
    }

    func start(_ minutes: Int) {
        dismiss()
        set(Countdown(minutes: minutes, now: Date()))
    }

    func toggle() { change { $0.toggle(at: Date()) } }
    func add(_ seconds: Double) { change { $0.add(seconds, at: Date()) } }

    func stop() {
        set(nil)
        dismiss()
    }

    /// Stops the sound but keeps saying that time is up.
    func hush() { bell?.invalidate(); bell = nil }

    func dismiss() {
        hush()
        if done { done = false }
    }

    private func change(_ body: (inout Countdown) -> Void) {
        guard var c = running else { return }
        body(&c)
        set(c)
    }

    private func set(_ c: Countdown?) {
        if let c { last = c }
        running = c
        store.settings.countdown = c
        alarm?.invalidate()
        alarm = nil
        guard let c, c.paused == nil else { watch(false); return }
        watch(true)
        let t = Timer(fire: c.end, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        alarm = t
    }

    /// Timers stand still while a Mac sleeps, and the clock can be set: look again after both.
    private func watch(_ on: Bool) {
        guard on != !tokens.isEmpty else { return }
        tokens.forEach { $0.0.removeObserver($0.1) }
        tokens = []
        guard on else { return }
        for (center, name) in [(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification), (NotificationCenter.default, Notification.Name.NSSystemClockDidChange)] {
            tokens.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }))
        }
    }

    private func check() {
        guard let c = running, c.paused == nil else { return }
        if c.left(at: Date()) > 0.1 { set(c); return }
        set(nil)
        done = true
        ring()
    }

    /// Three soft rings, then only the notch says so, for a minute.
    private func ring() {
        var n = 0
        let sound = store.settings.timerSound
        if sound { NSSound(named: "Glass")?.play() }
        let t = Timer(timeInterval: 1.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                n += 1
                if sound && n < 3 { NSSound(named: "Glass")?.play() }
                if n >= 43 { self?.dismiss() }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        bell = t
    }

    #if SNAPSHOT || UITEST
    func demo(_ c: Countdown?, done d: Bool = false) { running = c; if let c { last = c }; done = d }
    func finishNow() { change { $0.end = Date().addingTimeInterval(1) } }
    #endif
}

@MainActor @Observable
final class Alerts {
    /// Stays after it is over, so the notch can close on it.
    private(set) var ping: Ping?
    private(set) var showing = false
    @ObservationIgnored private var hide: DispatchWorkItem?
    @ObservationIgnored private var listening = false
    @ObservationIgnored private var arrivals = Arrivals()
    @ObservationIgnored private lazy var changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.devices() }
    }

    func set(on: Bool) {
        guard on != listening else { return }
        listening = on
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        if on {
            arrivals = Arrivals()
            AudioObjectAddPropertyListenerBlock(system, &a, .main, changed)
            devices()
        } else {
            AudioObjectRemovePropertyListenerBlock(system, &a, .main, changed)
            hide?.cancel()
            showing = false
        }
    }

    private func devices() {
        guard listening else { return }
        let all = AudioOutput.outputs().filter(\.headphones)
        let new = arrivals.update(Set(all.map(\.name)), at: Date())
        if let d = all.first(where: { new.contains($0.name) }) { show(.headphones(name: d.name, symbol: d.symbol)) }
    }

    func show(_ p: Ping) {
        hide?.cancel()
        ping = p
        showing = true
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.showing = false } }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: work)
    }
}
