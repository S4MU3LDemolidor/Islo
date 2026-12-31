import Foundation
import IOKit.pwr_mgt
import Observation

/// Stops the screen from turning off and the Mac from sleeping by itself. Closing the lid still puts it to sleep.
@Observable
final class KeepAwake {
    enum Length: Hashable, CaseIterable {
        case halfHour, hour, twoHours, always

        var minutes: Int? {
            switch self {
            case .halfHour: 30
            case .hour: 60
            case .twoHours: 120
            case .always: nil
            }
        }
    }

    private(set) var isOn = false
    /// Nil while it stays on until you stop it.
    private(set) var end: Date?

    @ObservationIgnored private var assertion: IOPMAssertionID?
    @ObservationIgnored private var ending: Task<Void, Never>?

    func turnOn(for minutes: Int?, now: Date = .now) {
        turnOff()
        var id = IOPMAssertionID(0)
        guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                          "Islo is keeping this Mac awake" as CFString, &id) == kIOReturnSuccess else { return }
        assertion = id
        isOn = true
        guard let minutes else { return }
        let end = now.addingTimeInterval(Double(minutes) * 60)
        self.end = end
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow), tolerance: .seconds(1))
            if !Task.isCancelled { self?.turnOff() }
        }
    }

    func turnOff() {
        ending?.cancel()
        if let assertion { IOPMAssertionRelease(assertion) }
        (assertion, end, isOn) = (nil, nil, false)
    }
}
