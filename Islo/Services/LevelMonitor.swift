import AppKit
import Observation

/// Brightness of the built-in display. Apple has no public way to read or set it, so this uses the same private
/// framework as the brightness keys. If a macOS update removes it, the keys go back to Apple's own pop-up.
nonisolated enum Backlight {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private typealias Watch = @convention(c) (CGDirectDisplayID, UnsafeRawPointer?, CFNotificationCallback) -> Int32
    private typealias Unwatch = @convention(c) (CGDirectDisplayID, UnsafeRawPointer?) -> Int32

    nonisolated(unsafe) private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    private static let functions: (get: Get, set: Set)? = {
        guard let library, let get = dlsym(library, "DisplayServicesGetBrightness"), let set = dlsym(library, "DisplayServicesSetBrightness")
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

    /// Glides there over a quarter of a second, like Apple's keys. The new level reads back right away, so quick presses add up.
    static func glide(by change: Double) -> Bool {
        guard let library, let display, let glide = dlsym(library, "DisplayServicesSetBrightnessSmooth") else {
            return level.map { set($0 + change) } ?? false
        }
        return unsafeBitCast(glide, to: Set.self)(display, Float(change)) == 0
    }

    /// Calls back, on any thread, each time the brightness changes. Returns the display it follows.
    static func watch(_ observer: UnsafeRawPointer, _ callback: CFNotificationCallback) -> CGDirectDisplayID? {
        guard let library, let display, let watch = dlsym(library, "DisplayServicesRegisterForBrightnessChangeNotifications") else { return nil }
        return unsafeBitCast(watch, to: Watch.self)(display, observer, callback) == 0 ? display : nil
    }

    static func unwatch(_ display: CGDirectDisplayID, _ observer: UnsafeRawPointer) {
        guard let library, let unwatch = dlsym(library, "DisplayServicesUnregisterForBrightnessChangeNotifications") else { return }
        _ = unsafeBitCast(unwatch, to: Unwatch.self)(display, observer)
    }
}

/// Follows the brightness, and can catch the volume and brightness keys so Apple's own pop-up stays away.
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
    @ObservationIgnored private var permission: NSObjectProtocol?
    @ObservationIgnored private var followed: CGDirectDisplayID?

    init(audio: AudioMonitor) { self.audio = audio }

    // MARK: Brightness

    /// macOS announces every change, so this needs no permission.
    func followBrightness() {
        watchDisplay()
        // Closing the lid or plugging in a monitor can take the built-in display away and bring it back.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchDisplay() }
        }
    }

    private func watchDisplay() {
        let me = UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque())
        if let followed { Backlight.unwatch(followed, me) }
        brightness = Backlight.level ?? brightness
        followed = Backlight.watch(me) { _, observer, _, _, info in
            guard let observer, let level = (info as? [String: Any])?["value"] as? Double else { return }
            let monitor = Unmanaged<LevelMonitor>.fromOpaque(observer).takeUnretainedValue()
            DispatchQueue.main.async { monitor.brightnessChanged(to: level) }
        }
    }

    private func brightnessChanged(to level: Double) {
        let change = level - brightness
        brightness = level
        func since(_ types: CGEventType...) -> Double {
            types.map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? .infinity
        }
        if Self.isByHand(change: change, sinceKey: since(CGEventType(rawValue: 14)!), sinceClick: since(.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp),
                         sinceDrag: since(.leftMouseDragged)) { onBrightness?() }
    }

    /// Automatic brightness changes the level all day long, and that shouldn't make the island pop up.
    nonisolated static func isByHand(change: Double, sinceKey: Double, sinceClick: Double, sinceDrag: Double) -> Bool {
        guard abs(change) > 0.001 else { return false }
        // One step of the brightness keys.
        if abs(abs(change) - 1.0 / 16) < 0.002 { return true }
        // macOS counts clicks as this kind of key too, so it has to be newer than the last click.
        if sinceKey < 1 && sinceKey < sinceClick - 0.05 { return true }
        // The slider in Control Center.
        return sinceDrag < 0.3
    }

    // MARK: Keys

    func turnOn(asking: Bool) {
        followPermission()
        isAllowed = AXIsProcessTrusted()
        guard !isAllowed else { return listen() }
        if asking { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
        // Look for the permission until it arrives.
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

    /// macOS says that some app's permission changed, but not which. If it was taken from Islo, let go of the keys
    /// at once: a tap without permission can hold them up for every app.
    private func followPermission() {
        guard permission == nil else { return }
        permission = DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                self?.checkPermission()
            }
        }
    }

    private func checkPermission() {
        guard tap != nil, !AXIsProcessTrusted() else { return }
        turnOff()
        turnOn(asking: false)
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
        checkPermission()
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
            guard Backlight.glide(by: target - now) else { return false }
            brightness = target
            onBrightness?()
            return true
        }
    }
}
