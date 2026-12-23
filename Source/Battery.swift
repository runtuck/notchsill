// The battery level for beside the notch. macOS says when it changes; nothing polls, and it is off unless you show it.

import Foundation
import IOKit.ps
import Observation

@MainActor @Observable
final class Battery {
    /// 0 to 100, or nil on a Mac without a battery.
    private(set) var level: Int?
    private(set) var charging = false
    @ObservationIgnored private var source: CFRunLoopSource?

    func set(on: Bool) {
        guard on != (source != nil) else { return }
        if on {
            let me = Unmanaged.passUnretained(self).toOpaque()
            source = IOPSNotificationCreateRunLoopSource({ c in
                guard let c else { return }
                let b = Unmanaged<Battery>.fromOpaque(c).takeUnretainedValue()
                MainActor.assumeIsolated { b.read() }
            }, me)?.takeRetainedValue()
            if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
            read()
        } else {
            if let source { CFRunLoopSourceInvalidate(source) }
            source = nil
        }
    }

    private func read() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for s in list {
            guard let d = IOPSGetPowerSourceDescription(info, s)?.takeUnretainedValue() as? [String: Any], d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Int, let full = d[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            let l = min(max(now * 100 / full, 0), 100), c = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            if l != level { level = l }
            if c != charging { charging = c }
            return
        }
        level = nil
    }

    var symbol: String {
        if charging { return "battery.100percent.bolt" }
        return switch level ?? 100 { case ..<13: "battery.0percent"; case ..<38: "battery.25percent"; case ..<63: "battery.50percent"; case ..<88: "battery.75percent"; default: "battery.100percent" }
    }

    #if SNAPSHOT || UITEST
    func demo(_ l: Int, charging c: Bool) { level = l; charging = c }
    #endif
}
