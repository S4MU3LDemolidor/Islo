import AppKit

/// Taps felt through the trackpad. macOS offers no strength control, so Strong is a quick burst of firm taps.
enum Haptics {
    nonisolated enum Strength: String, CaseIterable, Sendable { case off, light, strong }
    nonisolated enum Moment: Sendable { case hover, open, dialTick }

    nonisolated struct Tap: Equatable, Sendable {
        var delay: Double
        var pattern: NSHapticFeedbackManager.FeedbackPattern
    }

    nonisolated static func taps(for moment: Moment, strength: Strength) -> [Tap] {
        switch (strength, moment) {
        case (.off, _): []
        case (.light, _): [Tap(delay: 0, pattern: .alignment)]
        // The dial ticks many times a second, so a burst per minute would blur together.
        case (.strong, .dialTick): [Tap(delay: 0, pattern: .levelChange)]
        // Touching the island comes just before opening it, so it stays the smaller of the two.
        case (.strong, .hover): [Tap(delay: 0, pattern: .levelChange)]
        case (.strong, .open): [0, 0.045, 0.09].map { Tap(delay: $0, pattern: .levelChange) }
        }
    }

    #if DEBUG
    static var played = 0
    #endif

    static func play(_ moment: Moment, strength: Strength) {
        let taps = taps(for: moment, strength: strength)
        guard !taps.isEmpty else { return }
        Task {
            var elapsed = 0.0
            for tap in taps {
                if tap.delay > elapsed { try? await Task.sleep(for: .seconds(tap.delay - elapsed), tolerance: .zero) }
                elapsed = tap.delay
                NSHapticFeedbackManager.defaultPerformer.perform(tap.pattern, performanceTime: .now)
                #if DEBUG
                played += 1
                #endif
            }
        }
    }
}
