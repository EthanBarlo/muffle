// System audio input routing via CoreAudio.
//
// Why this exists: when any app records from Bluetooth headphones, macOS switches them from
// the high-quality A2DP profile to the headset (HFP) profile, and music/call audio drops to
// phone-call quality. Keeping the system default input on the Mac's own microphone avoids
// that for every app that follows the system default (FaceTime, Safari, most others).
// Apps that pick a specific microphone in their own settings (Zoom, Teams, Discord) need
// that setting changed once, inside the app.
import CoreAudio
import Foundation

public struct AudioDevice: Equatable, Sendable {
    public let id: AudioObjectID
    /// Stable across reconnects and reboots, unlike `id`. Use this to remember a device.
    public let uid: String
    public let name: String
    public let transport: UInt32

    public var isBluetooth: Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }
    public var isBuiltIn: Bool { transport == kAudioDeviceTransportTypeBuiltIn }
    /// Software devices (Wave Link, Teams, loopback drivers…) rather than real microphones.
    public var isVirtual: Bool {
        transport == kAudioDeviceTransportTypeVirtual
            || transport == kAudioDeviceTransportTypeAggregate
            || transport == kAudioDeviceTransportTypeAutoAggregate
            || transport == kAudioDeviceTransportTypeUnknown
    }
}

public final class AudioDevices {
    private let system = AudioObjectID(kAudioObjectSystemObject)
    private var listenerBlocks: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    public init() {}

    deinit {
        for (address, block) in listenerBlocks {
            var a = address
            AudioObjectRemovePropertyListenerBlock(system, &a, DispatchQueue.main, block)
        }
    }

    // MARK: queries

    public func defaultInput() -> AudioDevice? {
        var address = Self.address(kAudioHardwarePropertyDefaultInputDevice)
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &id) == noErr, id != 0 else {
            return nil
        }
        return device(id)
    }

    public func inputDevices() -> [AudioDevice] {
        var address = Self.address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter(hasInput).compactMap(device)
    }

    public func builtInMicrophone() -> AudioDevice? {
        inputDevices().first { $0.isBuiltIn }
    }

    @discardableResult
    public func setDefaultInput(_ device: AudioDevice) -> Bool {
        var address = Self.address(kAudioHardwarePropertyDefaultInputDevice)
        var id = device.id
        return AudioObjectSetPropertyData(system, &address, 0, nil,
                                          UInt32(MemoryLayout<AudioObjectID>.size), &id) == noErr
    }

    // MARK: change notifications

    public enum Change: Sendable { case defaultInput, devices }

    /// Calls `handler` on the main queue whenever the default input or the device list changes
    /// (e.g. headphones connecting and macOS making them the default).
    public func observeChanges(_ handler: @escaping (Change) -> Void) {
        let watched: [(AudioObjectPropertySelector, Change)] = [
            (kAudioHardwarePropertyDefaultInputDevice, .defaultInput),
            (kAudioHardwarePropertyDevices, .devices),
        ]
        for (selector, change) in watched {
            var address = Self.address(selector)
            let block: AudioObjectPropertyListenerBlock = { _, _ in handler(change) }
            if AudioObjectAddPropertyListenerBlock(system, &address, DispatchQueue.main, block) == noErr {
                listenerBlocks.append((address, block))
            }
        }
    }

    // MARK: helpers

    private func device(_ id: AudioObjectID) -> AudioDevice? {
        guard let name = string(id, kAudioObjectPropertyName),
              let uid = string(id, kAudioDevicePropertyDeviceUID) else { return nil }

        var transportAddress = Self.address(kAudioDevicePropertyTransportType)
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &transportAddress, 0, nil, &size, &transport)

        return AudioDevice(id: id, uid: uid, name: name, transport: transport)
    }

    private func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = Self.address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private func hasInput(_ id: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }
}
