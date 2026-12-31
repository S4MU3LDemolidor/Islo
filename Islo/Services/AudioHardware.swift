import AudioToolbox
import CoreAudio
import Foundation

/// The few Core Audio calls the app needs, with Swift types.
nonisolated enum AudioHardware {
    enum Direction: Sendable {
        case input, output

        var scope: AudioObjectPropertyScope { self == .input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput }
        var defaultDevice: AudioObjectPropertySelector {
            self == .input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice
        }
    }

    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value: BitwiseCopyable>(_ initial: Value, _ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Value? {
        var address = address, value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write<Value: BitwiseCopyable>(_ value: Value, _ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address, value = value
        return AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value) == noErr
    }

    private static func canWrite(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var answer: DarwinBoolean = false
        return AudioObjectHasProperty(id, &address) && AudioObjectIsPropertySettable(id, &address, &answer) == noErr && answer.boolValue
    }

    // MARK: Devices

    static func defaultDevice(_ direction: Direction) -> AudioObjectID? {
        read(AudioObjectID(0), system, address(direction.defaultDevice)).flatMap { $0 == 0 ? nil : $0 }
    }

    static func devices(_ direction: Direction) -> [AudioObjectID] {
        var list = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { id in
            var streams = address(kAudioDevicePropertyStreams, direction.scope)
            var bytes: UInt32 = 0
            return AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr && bytes > 0
        }
    }

    static func name(of id: AudioObjectID) -> String {
        var name = address(kAudioObjectPropertyName)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &name, 0, nil, &size, &value) == noErr else { return "" }
        return value?.takeRetainedValue() as String? ?? ""
    }

    static func isBluetooth(_ id: AudioObjectID) -> Bool {
        let transport = read(UInt32(0), id, address(kAudioDevicePropertyTransportType))
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    static func isInUse(_ id: AudioObjectID) -> Bool {
        read(UInt32(0), id, address(kAudioDevicePropertyDeviceIsRunningSomewhere)) == 1
    }

    // MARK: Mute and volume

    static func isMuted(_ id: AudioObjectID, _ direction: Direction) -> Bool {
        read(UInt32(0), id, address(kAudioDevicePropertyMute, direction.scope)) == 1
    }

    @discardableResult
    static func setMuted(_ muted: Bool, _ id: AudioObjectID, _ direction: Direction) -> Bool {
        let mute = address(kAudioDevicePropertyMute, direction.scope)
        return canWrite(id, mute) && write(UInt32(muted ? 1 : 0), id, mute)
    }

    static func volume(_ id: AudioObjectID, _ direction: Direction) -> Double? {
        read(Float32(0), id, address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, direction.scope)).map(Double.init)
    }

    static func canSetVolume(_ id: AudioObjectID, _ direction: Direction) -> Bool {
        canWrite(id, address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, direction.scope))
    }

    @discardableResult
    static func setVolume(_ volume: Double, _ id: AudioObjectID, _ direction: Direction) -> Bool {
        write(Float32(min(max(volume, 0), 1)), id, address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, direction.scope))
    }

    /// Calls back on the main thread when a property changes, until it's released.
    final class Listener: @unchecked Sendable {
        private let id: AudioObjectID
        private var address: AudioObjectPropertyAddress
        private let block: AudioObjectPropertyListenerBlock

        init(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ handler: @escaping @MainActor () -> Void) {
            self.id = id
            self.address = address
            block = { _, _ in MainActor.assumeIsolated { handler() } }
            AudioObjectAddPropertyListenerBlock(id, &self.address, .main, block)
        }

        deinit { AudioObjectRemovePropertyListenerBlock(id, &address, .main, block) }
    }
}
