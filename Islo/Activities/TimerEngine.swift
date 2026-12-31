import Foundation
import Observation

nonisolated struct PomodoroPlan: Codable, Hashable, Sendable {
    var focus = 25
    var shortBreak = 5
    var longBreak = 15
    var rounds = 4
}

/// Where a focus session is: rounds of work with short breaks, then one long break.
nonisolated struct Pomodoro: Codable, Hashable, Sendable {
    enum Phase: String, Codable, Sendable { case focus, shortBreak, longBreak }

    var plan: PomodoroPlan
    var round = 1
    var phase = Phase.focus

    var isBreak: Bool { phase != .focus }

    var minutes: Int {
        switch phase {
        case .focus: plan.focus
        case .shortBreak: plan.shortBreak
        case .longBreak: plan.longBreak
        }
    }

    /// Nil once the long break is over.
    var next: Pomodoro? {
        switch phase {
        case .focus: Pomodoro(plan: plan, round: round, phase: round < plan.rounds ? .shortBreak : .longBreak)
        case .shortBreak: Pomodoro(plan: plan, round: round + 1, phase: .focus)
        case .longBreak: nil
        }
    }

    var title: String {
        switch phase {
        case .focus: L("Focus \(round) of \(plan.rounds)")
        case .shortBreak: L("Short break")
        case .longBreak: L("Long break")
        }
    }
}

@Observable
final class TimerEngine {
    nonisolated enum State: Codable, Equatable, Sendable {
        case idle
        case running(end: Date, total: TimeInterval)
        case paused(remaining: TimeInterval, total: TimeInterval)
    }

    private(set) var state: State = .idle {
        didSet { save() }
    }

    /// Set while a focus session is going.
    private(set) var pomodoro: Pomodoro? {
        didSet { defaults.set(pomodoro.flatMap { try? JSONEncoder().encode($0) }, forKey: "timer.pomodoro") }
    }

    /// Whether the card offers a focus session instead of a plain timer.
    var prefersPomodoro: Bool { didSet { defaults.set(prefersPomodoro, forKey: "timer.prefersPomodoro") } }

    /// Minutes chosen on the dial before starting.
    var draftMinutes: Int {
        didSet { defaults.set(draftMinutes, forKey: "timer.minutes") }
    }

    static let minuteRange = 1...180

    @ObservationIgnored var onFinish: ((TimeInterval) -> Void)?
    /// Called with the part that just began, or nil when the whole session is done.
    @ObservationIgnored var onPhaseChange: ((Pomodoro?) -> Void)?
    @ObservationIgnored var onDialTick: (() -> Void)?
    @ObservationIgnored private var finishTask: Task<Void, Never>?
    @ObservationIgnored private var napGuard: NSObjectProtocol?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.integer(forKey: "timer.minutes")
        draftMinutes = Self.minuteRange.contains(saved) ? saved : 5
        prefersPomodoro = defaults.object(forKey: "timer.prefersPomodoro") as? Bool ?? false
    }

    var isActive: Bool { state != .idle }

    var isRunning: Bool {
        if case .running = state { true } else { false }
    }

    var total: TimeInterval {
        switch state {
        case .idle: 0
        case .running(_, let total), .paused(_, let total): total
        }
    }

    func remaining(at now: Date = .now) -> TimeInterval {
        switch state {
        case .idle: 0
        case .running(let end, _): max(0, end.timeIntervalSince(now))
        case .paused(let remaining, _): remaining
        }
    }

    func fraction(at now: Date = .now) -> Double {
        total > 0 ? min(1, remaining(at: now) / total) : 0
    }

    func start(_ seconds: TimeInterval, now: Date = .now) {
        pomodoro = nil
        begin(seconds, now: now)
    }

    func startPomodoro(_ plan: PomodoroPlan) {
        let session = Pomodoro(plan: plan)
        pomodoro = session
        begin(TimeInterval(session.minutes * 60))
    }

    /// Moves on to the next part of the focus session, whether or not this one is over.
    func advance() {
        guard let pomodoro else { return }
        let next = pomodoro.next
        if let next {
            self.pomodoro = next
            begin(TimeInterval(next.minutes * 60))
        } else {
            cancel()
        }
        onPhaseChange?(next)
    }

    private func begin(_ seconds: TimeInterval, now: Date = .now) {
        state = .running(end: now.addingTimeInterval(seconds), total: seconds)
        scheduleFinish()
    }

    func toggle(now: Date = .now) {
        switch state {
        case .idle:
            break
        case .running(_, let total):
            state = .paused(remaining: remaining(at: now), total: total)
        case .paused(let remaining, let total):
            state = .running(end: now.addingTimeInterval(remaining), total: total)
        }
        scheduleFinish()
    }

    func cancel() {
        pomodoro = nil
        state = .idle
        scheduleFinish()
    }

    /// Picks up a timer that was going when the app last quit.
    func restore() {
        guard let data = defaults.data(forKey: "timer.state"),
              let saved = try? JSONDecoder().decode(State.self, from: data) else { return }
        if case .running(let end, _) = saved, end <= .now { return }
        if saved != .idle {
            pomodoro = defaults.data(forKey: "timer.pomodoro").flatMap { try? JSONDecoder().decode(Pomodoro.self, from: $0) }
        }
        state = saved
        scheduleFinish()
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(state), forKey: "timer.state")
    }

    private func scheduleFinish() {
        finishTask?.cancel()
        if let napGuard { ProcessInfo.processInfo.endActivity(napGuard) }
        napGuard = nil

        guard case .running(let end, let total) = state else { return }
        // Without this, macOS may slow a background app down and ring late.
        napGuard = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Timer running")
        finishTask = Task { [weak self] in
            while end > .now {
                try? await Task.sleep(for: .seconds(max(0.01, end.timeIntervalSinceNow)), clock: .continuous)
                if Task.isCancelled { return }
            }
            guard let self else { return }
            guard pomodoro == nil else { return advance() }
            cancel()
            onFinish?(total)
        }
    }
}

extension TimerEngine {
    /// Moves the dial, announcing each change so it can be felt on the trackpad.
    func nudgeDraft(by minutes: Int) {
        setDraft(draftMinutes + minutes)
    }

    func setDraft(_ minutes: Int) {
        let clamped = min(max(minutes, Self.minuteRange.lowerBound), Self.minuteRange.upperBound)
        guard clamped != draftMinutes else { return }
        draftMinutes = clamped
        onDialTick?()
    }
}
