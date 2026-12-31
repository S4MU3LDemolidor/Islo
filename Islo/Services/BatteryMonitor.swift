import Foundation
import IOKit.ps
import Observation

@Observable
final class BatteryMonitor {
    enum Event { case pluggedIn, low }

    private(set) var hasBattery = false
    private(set) var level = 100
    private(set) var isPluggedIn = false
    private(set) var isCharging = false
    /// Minutes until full while charging, or until empty on battery. Nil while macOS is still estimating.
    private(set) var minutesLeft: Int?

    @ObservationIgnored var onPowerChange: ((Event) -> Void)?
    @ObservationIgnored private var hasReading = false
    #if DEBUG
    @ObservationIgnored private var isSimulated = false
    #endif

    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.refresh() }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        refresh()
    }

    private func refresh() {
        #if DEBUG
        if isSimulated { return }
        #endif
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return }

        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }

            let oldLevel = level
            let wasPluggedIn = isPluggedIn

            hasBattery = true
            level = info[kIOPSCurrentCapacityKey] as? Int ?? level
            isPluggedIn = info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            isCharging = info[kIOPSIsChargingKey] as? Bool ?? false
            let minutes = info[isPluggedIn ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int ?? -1
            minutesLeft = minutes > 0 ? minutes : nil

            if hasReading {
                if isPluggedIn && !wasPluggedIn {
                    onPowerChange?(.pluggedIn)
                } else if !isPluggedIn, Self.crossedLowLevel(from: oldLevel, to: level) {
                    onPowerChange?(.low)
                }
            }
            hasReading = true
        }
    }

    nonisolated static func crossedLowLevel(from old: Int, to new: Int) -> Bool {
        [20, 10, 5].contains { old > $0 && new <= $0 }
    }

    #if DEBUG
    func simulate(level: Int, pluggedIn: Bool, minutes: Int?) {
        isSimulated = true
        hasBattery = true
        self.level = level
        isPluggedIn = pluggedIn
        isCharging = pluggedIn
        minutesLeft = minutes
    }

    func endSimulation() {
        isSimulated = false
        refresh()
    }
    #endif
}
