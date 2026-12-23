// The Mac's sound output: which device plays, its volume and mute, and switching between devices. No permission needed.

import AudioToolbox
import CoreAudio
import Foundation
import Observation

struct OutputDevice: Equatable, Identifiable, Sendable {
    let id: AudioObjectID
    let name: String
    let symbol: String
    var headphones = false
}

@MainActor @Observable
final class AudioOutput {
    private(set) var devices: [OutputDevice] = []
    private(set) var current: AudioObjectID = 0
    @ObservationIgnored private var listening = false
    @ObservationIgnored private lazy var changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.refresh() }
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    /// Keeps the device list current while something shows it.
    func set(on: Bool) {
        guard on != listening else { return }
        listening = on
        for sel in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var a = Self.address(sel)
            if on { AudioObjectAddPropertyListenerBlock(Self.system, &a, .main, changed) }
            else { AudioObjectRemovePropertyListenerBlock(Self.system, &a, .main, changed) }
        }
        if on { refresh() }
    }

    func refresh() {
        let id = Self.defaultOutput() ?? 0
        if id != current { current = id }
        let list = Self.outputs()
        if list != devices { devices = list }
    }

    func select(_ id: AudioObjectID) {
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        var value = id
        AudioObjectSetPropertyData(Self.system, &a, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value)
        refresh()
    }

    var currentDevice: OutputDevice? { devices.first { $0.id == current } }

    // MARK: Volume of the default output

    /// 0...1, or nil when the device has no volume macOS can set (many HDMI and DisplayPort screens).
    static func volume() -> Double? {
        guard let id = defaultOutput() else { return nil }
        var a = volumeAddress
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(id, &a), AudioObjectIsPropertySettable(id, &a, &settable) == noErr, settable.boolValue else { return nil }
        var v: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr, v.isFinite else { return nil }
        return Double(min(max(v, 0), 1))
    }

    @discardableResult
    static func setVolume(_ value: Double) -> Bool {
        guard let id = defaultOutput() else { return false }
        var a = volumeAddress
        var v = Float32(min(max(value, 0), 1))
        return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
    }

    static func muted() -> Bool? {
        guard let id = defaultOutput() else { return nil }
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(id, &a), AudioObjectIsPropertySettable(id, &a, &settable) == noErr, settable.boolValue else { return nil }
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr else { return nil }
        return v != 0
    }

    @discardableResult
    static func setMuted(_ on: Bool) -> Bool {
        guard let id = defaultOutput() else { return false }
        var a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        var v: UInt32 = on ? 1 : 0
        return AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr
    }

    // MARK: CoreAudio

    private static let volumeAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                                 mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func defaultOutput() -> AudioObjectID? {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }

    private static func number(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var a = address(s, scope)
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : nil
    }

    static func outputs() -> [OutputDevice] {
        var a = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        ids = Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
        return ids.compactMap { id in
            var streams = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
            var n: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &n) == noErr, n > 0,
                  number(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, kAudioDevicePropertyScopeOutput) == 1,
                  number(id, kAudioDevicePropertyIsHidden) != 1 else { return nil }
            var na = address(kAudioObjectPropertyName)
            var name: Unmanaged<CFString>?
            var ns = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &na, 0, nil, &ns, &name) == noErr, let text = name?.takeRetainedValue() as String? else { return nil }
            let transport = number(id, kAudioDevicePropertyTransportType)
            // The headphone jack is the built-in output with another "data source".
            let jack = transport == kAudioDeviceTransportTypeBuiltIn && number(id, kAudioDevicePropertyDataSource, kAudioDevicePropertyScopeOutput) == 0x6864_706E // 'hdpn'
            let wireless = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
            return OutputDevice(id: id, name: text, symbol: jack ? "headphones" : symbol(transport, text), headphones: jack || wireless)
        }
    }

    private static func symbol(_ transport: UInt32?, _ name: String) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: "laptopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: name.localizedCaseInsensitiveContains("airpods") ? "airpods" : "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "display"
        case kAudioDeviceTransportTypeAirPlay: "airplayaudio"
        default: "hifispeaker"
        }
    }

    #if SNAPSHOT || UITEST
    func demo(_ list: [OutputDevice], current: AudioObjectID) { devices = list; self.current = current }
    #endif
}
