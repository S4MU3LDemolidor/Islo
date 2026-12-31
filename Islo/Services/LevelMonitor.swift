import AppKit
import Observation

/// Brightness of the built-in display. Apple has no public way to read or set it, so this uses the same private
/// framework as the brightness keys. If a macOS update removes it, the keys go back to Apple's own pop-up.
nonisolated enum Backlight {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let functions: (get: Get, set: Set)? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let get = dlsym(library, "DisplayServicesGetBrightness"), let set = dlsym(library, "DisplayServicesSetBrightness")
        else { return nil }
        return (unsafeBitCast(get, to: Get.self), unsafeBitCast(set, to: Set.self))
    }()

    private static var display: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static var level: Double? {
        guard let functions, let display else { return nil }
        var value: Float = 0
        return functions.get(display, &value) == 0 ? Double(value) : nil
    }

    static func set(_ level: Double) -> Bool {
        guard let functions, let display else { return false }
        return functions.set(display, Float(min(max(level, 0), 1))) == 0
    }
}

/// Catches the volume and brightness keys, so the island can show the level instead of Apple's pop-up.
@Observable
final class LevelMonitor {
    enum Key: Int { case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7 }

    private(set) var brightness = 0.0
    private(set) var isAllowed = AXIsProcessTrusted()

    @ObservationIgnored var onBrightness: (() -> Void)?
    /// Leaves the keys alone when no island is on screen to show the level.
    @ObservationIgnored var canShow: () -> Bool = { true }
    @ObservationIgnored private let audio: AudioMonitor
    @ObservationIgnored private var tap: CFMachPort?
    @ObservationIgnored private var source: CFRunLoopSource?
    @ObservationIgnored private var waiting: Task<Void, Never>?

    init(audio: AudioMonitor) { self.audio = audio }

    func turnOn(asking: Bool) {
        isAllowed = AXIsProcessTrusted()
        guard !isAllowed else { return listen() }
        if asking { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
        // macOS doesn't announce the permission, so look for it until it arrives.
        waiting?.cancel()
        waiting = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2), tolerance: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                if AXIsProcessTrusted() {
                    isAllowed = true
                    return listen()
                }
            }
        }
    }

    func turnOff() {
        waiting?.cancel()
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        (tap, source) = (nil, nil)
    }

    private func listen() {
        guard tap == nil else { return }
        // 14 is the "system defined" event that carries the media keys.
        tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << 14,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<LevelMonitor>.fromOpaque(context).takeUnretainedValue()
                let isDisabled = type == .tapDisabledByTimeout || type == .tapDisabledByUserInput
                let key = isDisabled ? nil : NSEvent(cgEvent: event)
                let (subtype, data) = (key?.subtype.rawValue ?? 0, key?.data1 ?? 0)
                let isFine = event.flags.contains([.maskShift, .maskAlternate])
                let isHandled = MainActor.assumeIsolated {
                    if isDisabled { monitor.resume() }
                    return subtype == 8 && monitor.handle(data: data, isFine: isFine)
                }
                return isHandled ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return }
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func resume() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    nonisolated static func decode(_ data: Int) -> (key: Key, isDown: Bool)? {
        Key(rawValue: (data & 0xFFFF_0000) >> 16).map { ($0, (data & 0xFF00) >> 8 == 0xA) }
    }

    /// Returns true when the key has been dealt with and Apple shouldn't see it.
    private func handle(data: Int, isFine: Bool) -> Bool {
        guard let (key, isDown) = Self.decode(data), canShow() else { return false }
        guard isDown else { return canHandle(key) }
        return press(key, isFine: isFine)
    }

    private func canHandle(_ key: Key) -> Bool {
        switch key {
        case .volumeUp, .volumeDown, .mute: audio.canChangeVolume
        case .brightnessUp, .brightnessDown: Backlight.level != nil
        }
    }

    /// Sixteen steps from end to end, like Apple's. Shift and Option make them four times finer.
    @discardableResult
    func press(_ key: Key, isFine: Bool = false) -> Bool {
        let step = isFine ? 1.0 / 64 : 1.0 / 16
        switch key {
        case .volumeUp: return audio.changeVolume(by: step)
        case .volumeDown: return audio.changeVolume(by: -step)
        case .mute: return audio.toggleOutputMute()
        case .brightnessUp, .brightnessDown:
            guard let now = Backlight.level else { return false }
            let target = min(max(now + (key == .brightnessUp ? step : -step), 0), 1)
            guard Backlight.set(target) else { return false }
            brightness = target
            onBrightness?()
            return true
        }
    }
}
