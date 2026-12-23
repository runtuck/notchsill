// Volume and brightness in the notch. With this module on, Notchsill catches the volume and brightness keys, makes the change
// itself and shows it in the notch, so macOS's own pop-up doesn't appear too. macOS only allows that with the Accessibility
// permission, which is why the module is off until you turn it on. Every other key is passed on untouched and never looked at:
// the tap only receives "system-defined" events, not typing.

import AppKit
import Observation

/// The built-in display's brightness (macOS has no public call for it).
@MainActor
enum Brightness {
    private typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (UInt32, Float) -> Int32
    private typealias Can = @convention(c) (UInt32) -> Bool
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let handle, let s = dlsym(handle, name) else { return nil }
        return unsafeBitCast(s, to: type)
    }

    private static let get = symbol("DisplayServicesGetBrightness", Get.self)
    private static let set = symbol("DisplayServicesSetBrightness", Set.self)
    private static let can = symbol("DisplayServicesCanChangeBrightness", Can.self)

    /// The active display whose brightness can be set: the built-in one first.
    private static func display() -> CGDirectDisplayID? {
        guard let can else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return nil }
        return ids.prefix(Int(n)).filter { can($0) }.max { CGDisplayIsBuiltin($0) < CGDisplayIsBuiltin($1) }
    }

    static func value() -> Double? {
        guard let get, let id = display() else { return nil }
        var v: Float = 0
        return get(id, &v) == 0 && v.isFinite ? Double(min(max(v, 0), 1)) : nil
    }

    static func setValue(_ v: Double) -> Bool {
        guard let set, let id = display() else { return false }
        return set(id, Float(min(max(v, 0), 1))) == 0
    }
}

struct LevelState: Equatable, Sendable {
    var kind: LevelKind
    var value: Double
    var muted = false
}

@MainActor @Observable
final class Levels {
    /// What the notch shows right now; clears itself a moment after the last key press.
    private(set) var shown: LevelState?
    private(set) var trusted = false
    private(set) var active = false
    @ObservationIgnored private var wanted = false
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var hide: DispatchWorkItem?
    @ObservationIgnored private var recheck: Timer?
    /// Keys whose press Notchsill handled, so their release is swallowed too (and only theirs).
    @ObservationIgnored private var held: Swift.Set<Int> = []
    @ObservationIgnored private lazy var tick: NSSound? = NSSound(contentsOfFile: "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff", byReference: true)

    /// `ask` shows macOS's Accessibility prompt; only ever from a click.
    func set(on: Bool, ask: Bool = false) {
        wanted = on
        if on {
            trusted = ask ? AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) : AXIsProcessTrusted()
            install()
        } else {
            remove()
            shown = nil
        }
        watchTrust()
    }

    /// While the permission is missing, look again now and then so it starts working once you allow it.
    private func watchTrust() {
        recheck?.invalidate()
        recheck = nil
        guard wanted, !active else { return }
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkTrust() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        recheck = t
    }

    func checkTrust() {
        guard wanted else { return }
        trusted = AXIsProcessTrusted()
        if trusted && !active { install() }
        if active, let tap, !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
        if active { recheck?.invalidate(); recheck = nil }
    }

    private func install() {
        guard trusted, tap == nil else { return }
        let callback: CGEventTapCallBack = { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            let levels = Unmanaged<Levels>.fromOpaque(info).takeUnretainedValue()
            nonisolated(unsafe) let e = event
            let swallow = MainActor.assumeIsolated { levels.handle(type, e) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        let systemDefined = CGEventMask(1) << CGEventMask(NSEvent.EventType.systemDefined.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: systemDefined, callback: callback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else { active = false; return }
        tap = t
        source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        active = true
    }

    private func remove() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        active = false
        held = []
    }

    /// Returns true if Notchsill dealt with the key itself.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if AXIsProcessTrusted(), let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            } else {
                // The permission was taken away: let go of the tap and wait for it to come back.
                trusted = false
                DispatchQueue.main.async { MainActor.assumeIsolated { self.remove(); self.watchTrust() } }
            }
            return false
        }
        guard type.rawValue == UInt32(NSEvent.EventType.systemDefined.rawValue), let ns = NSEvent(cgEvent: event),
              let (key, down) = MediaKey.decode(subtype: Int(ns.subtype.rawValue), data1: ns.data1) else { return false }
        let code = (ns.data1 >> 16) & 0xFFFF
        if !down { return held.remove(code) != nil }
        let flags = ns.modifierFlags
        // Option alone opens Sound or Displays settings: that stays macOS's.
        if flags.contains(.option) && !flags.contains(.shift) { return false }
        guard press(key, fine: flags.contains(.option) && flags.contains(.shift), quietToggle: flags.contains(.shift)) else { return false }
        held.insert(code)
        return true
    }

    /// Makes the change and shows it. False if this Mac can't (a screen with no volume): macOS then gets the key.
    func press(_ key: MediaKey, fine: Bool, quietToggle: Bool) -> Bool {
        switch key {
        case .volumeUp, .volumeDown:
            guard let now = AudioOutput.volume() else { return false }
            let wasMuted = AudioOutput.muted() == true
            // Turning up from mute starts from the level it was at.
            let value = LevelStep.next(now, up: key == .volumeUp, fine: fine)
            guard AudioOutput.setVolume(value) else { return false }
            if wasMuted && key == .volumeUp { AudioOutput.setMuted(false) }
            let muted = AudioOutput.muted() == true
            show(LevelState(kind: .volume, value: value, muted: muted))
            if !muted { click(quietToggle && !fine) }
        case .mute:
            guard let muted = AudioOutput.muted() else { return false }
            guard AudioOutput.setMuted(!muted) else { return false }
            show(LevelState(kind: .volume, value: AudioOutput.volume() ?? 0, muted: !muted))
        case .brightnessUp, .brightnessDown:
            guard let now = Brightness.value() else { return false }
            let value = LevelStep.next(now, up: key == .brightnessUp, fine: fine)
            guard Brightness.setValue(value) else { return false }
            show(LevelState(kind: .brightness, value: value))
        }
        return true
    }

    /// The feedback sound follows "Play feedback when volume is changed" in Sound settings; Shift flips it, as in macOS.
    private func click(_ flip: Bool) {
        let on = UserDefaults.standard.integer(forKey: "com.apple.sound.beep.feedback") == 1
        guard on != flip, let tick else { return }
        tick.stop()
        tick.play()
    }

    func show(_ s: LevelState) {
        shown = s
        hide?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.shown = nil } }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }

    #if SNAPSHOT || UITEST
    func demo(_ s: LevelState?) { hide?.cancel(); shown = s }
    #endif
}
