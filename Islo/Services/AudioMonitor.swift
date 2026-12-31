import AudioToolbox
import Foundation
import Observation

/// Follows the microphone, the speakers and headphones as they come and go.
@Observable
final class AudioMonitor {
    // Microphone
    private(set) var microphoneName = ""
    private(set) var isMicMuted = false
    /// When another app started listening. Nil when nobody is.
    private(set) var micInUseSince: Date?

    // Speakers
    private(set) var volume = 0.0
    private(set) var isOutputMuted = false

    /// The headphones that connected last, with their battery once macOS knows it.
    private(set) var headphones: (name: String, battery: HeadphoneBattery?)?

    @ObservationIgnored var onVolumeChange: (() -> Void)?
    @ObservationIgnored var onHeadphones: ((String) -> Void)?

    /// True while Islo itself is listening for the level meter, so that isn't mistaken for a call.
    @ObservationIgnored var isMetering = false { didSet { if oldValue && !isMetering { checkMicUse() } } }

    @ObservationIgnored private var systemListeners: [AudioHardware.Listener] = []
    @ObservationIgnored private var inputListeners: [AudioHardware.Listener] = []
    @ObservationIgnored private var outputListeners: [AudioHardware.Listener] = []
    @ObservationIgnored private var input: AudioObjectID?
    @ObservationIgnored private var output: AudioObjectID?
    @ObservationIgnored private var outputChanged = Date.distantPast
    @ObservationIgnored private var bluetoothOutputs: Set<AudioObjectID> = []
    /// Microphones Islo muted and the volume they had, so it can undo exactly that.
    @ObservationIgnored private var mutedByIslo: [AudioObjectID: Double?] = [:]
    @ObservationIgnored private var micUseTask: Task<Void, Never>?

    func start() {
        typealias Hardware = AudioHardware
        bluetoothOutputs = Set(Hardware.devices(.output).filter(Hardware.isBluetooth))
        systemListeners = [
            Hardware.Listener(Hardware.system, Hardware.address(kAudioHardwarePropertyDefaultInputDevice)) { [weak self] in self?.followInput() },
            Hardware.Listener(Hardware.system, Hardware.address(kAudioHardwarePropertyDefaultOutputDevice)) { [weak self] in self?.followOutput() },
            Hardware.Listener(Hardware.system, Hardware.address(kAudioHardwarePropertyDevices)) { [weak self] in self?.devicesChanged() },
        ]
        followInput()
        followOutput()
    }

    // MARK: Microphone

    private func followInput() {
        input = AudioHardware.defaultDevice(.input)
        guard let input else {
            (inputListeners, microphoneName, isMicMuted) = ([], "", false)
            return
        }
        microphoneName = AudioHardware.name(of: input)
        inputListeners = [
            AudioHardware.Listener(input, AudioHardware.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)) { [weak self] in self?.readMute() },
            AudioHardware.Listener(input, AudioHardware.address(kAudioDevicePropertyDeviceIsRunningSomewhere)) { [weak self] in self?.checkMicUse() },
        ]
        // Plugging in a headset mid-call shouldn't quietly unmute you.
        if !mutedByIslo.isEmpty { setMicMuted(true) }
        readMute()
        checkMicUse()
    }

    private func readMute() {
        isMicMuted = input.map { AudioHardware.isMuted($0, .input) || mutedByIslo[$0].flatMap { $0 } != nil } ?? false
    }

    func toggleMicMute() { setMicMuted(!isMicMuted) }

    /// Mutes the hardware, so it applies to every app at once.
    func setMicMuted(_ muted: Bool) {
        guard muted else {
            for device in AudioHardware.devices(.input) { AudioHardware.setMuted(false, device, .input) }
            return undoMute()
        }
        for device in AudioHardware.devices(.input) where mutedByIslo[device] == nil && !AudioHardware.isMuted(device, .input) {
            if AudioHardware.setMuted(true, device, .input) {
                mutedByIslo[device] = .some(nil)
            } else if AudioHardware.canSetVolume(device, .input), let volume = AudioHardware.volume(device, .input) {
                // Some headsets have no mute switch, but silence works just as well.
                AudioHardware.setVolume(0, device, .input)
                mutedByIslo[device] = volume
            }
        }
        readMute()
    }

    /// Also called when quitting: a muted microphone with no visible mute button would be a nasty surprise.
    func undoMute() {
        for (device, volume) in mutedByIslo {
            if let volume { AudioHardware.setVolume(volume, device, .input) } else { AudioHardware.setMuted(false, device, .input) }
        }
        mutedByIslo = [:]
        readMute()
    }

    private func checkMicUse() {
        guard !isMetering else { return }
        let isInUse = input.map(AudioHardware.isInUse) ?? false
        micUseTask?.cancel()
        guard isInUse != (micInUseSince != nil) else { return }
        // Apps often open the microphone for a moment without a call starting.
        micUseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(isInUse ? 2 : 0.5))
            guard !Task.isCancelled else { return }
            self?.micInUseSince = isInUse ? .now : nil
        }
    }

    // MARK: Speakers

    private func followOutput() {
        outputChanged = .now
        output = AudioHardware.defaultDevice(.output)
        guard let output else { return outputListeners = [] }
        outputListeners = [
            AudioHardware.Listener(output, AudioHardware.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)) { [weak self] in self?.volumeChanged() },
            AudioHardware.Listener(output, AudioHardware.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)) { [weak self] in self?.volumeChanged() },
        ]
        readVolume()
    }

    private func readVolume() {
        guard let output else { return }
        volume = AudioHardware.volume(output, .output) ?? 0
        isOutputMuted = AudioHardware.isMuted(output, .output)
    }

    private func volumeChanged() {
        let before = (volume, isOutputMuted)
        readVolume()
        // Headphones bring their own volume when they connect. Nobody pressed anything, so there's nothing to show.
        guard outputChanged.distance(to: .now) > 1.5 else { return }
        if abs(before.0 - volume) > 0.001 || before.1 != isOutputMuted { onVolumeChange?() }
    }

    var canChangeVolume: Bool { output.map { AudioHardware.canSetVolume($0, .output) } ?? false }

    /// Returns false when the current speakers can't be controlled, such as most HDMI monitors.
    func changeVolume(by step: Double) -> Bool {
        guard let output, AudioHardware.canSetVolume(output, .output) else { return false }
        if step > 0 && isOutputMuted { AudioHardware.setMuted(false, output, .output) }
        AudioHardware.setVolume(volume + step, output, .output)
        readVolume()
        onVolumeChange?()
        return true
    }

    func toggleOutputMute() -> Bool {
        guard let output, AudioHardware.setMuted(!isOutputMuted, output, .output) else { return false }
        readVolume()
        onVolumeChange?()
        return true
    }

    private func devicesChanged() {
        let now = Set(AudioHardware.devices(.output).filter(AudioHardware.isBluetooth))
        for device in now.subtracting(bluetoothOutputs) { connected(AudioHardware.name(of: device)) }
        bluetoothOutputs = now
    }

    private func connected(_ name: String) {
        headphones = (name, nil)
        onHeadphones?(name)
        Task {
            // The battery level arrives a moment after the headphones do.
            for _ in 0..<4 {
                if let battery = await HeadphoneBattery.read(for: name) {
                    if headphones?.name == name { headphones = (name, battery) }
                    return
                }
                try? await Task.sleep(for: .seconds(0.7))
            }
        }
    }

    #if DEBUG
    func simulateHeadphones(_ name: String, _ battery: HeadphoneBattery?) {
        headphones = (name, battery)
        onHeadphones?(name)
    }

    func simulateCall(_ inUse: Bool) { micInUseSince = inUse ? .now.addingTimeInterval(-724) : nil }
    #endif
}
