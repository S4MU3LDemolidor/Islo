import Foundation
import Observation

nonisolated enum ActivityKind: String, CaseIterable, Sendable {
    case music, timer, calendar, mirror, todo, shelf, clipboard, weather, markets, battery

    var symbol: String {
        switch self {
        case .music: "music.note"
        case .timer: "timer"
        case .calendar: "calendar"
        case .mirror: "video.fill"
        case .todo: "checklist"
        case .shelf: "tray.full.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .weather: "cloud.sun.fill"
        case .markets: "chart.line.uptrend.xyaxis"
        case .battery: "gauge.with.dots.needle.67percent"
        }
    }

    var title: String {
        switch self {
        case .music: L("Music")
        case .timer: L("Timer")
        case .calendar: L("Calendar")
        case .mirror: L("Camera and microphone")
        case .todo: L("To-do")
        case .shelf: L("File shelf")
        case .clipboard: L("Clipboard and tools")
        case .weather: L("Weather")
        case .markets: L("Markets")
        case .battery: L("Your Mac")
        }
    }
}

/// A short-lived message that takes over the island.
nonisolated enum IslandAlert: Hashable, Sendable {
    case charging
    case lowBattery
    case timerFinished(total: TimeInterval)
    case nowPlaying(title: String, artist: String)
    case meeting(CalendarEvent)
    case price(PriceHit)
    /// The part of a focus session that just began, or nil when the session is complete.
    case focus(Pomodoro?)
    case headphones(name: String)
    case volume
    case brightness
    /// Minutes until it starts.
    case rain(minutes: Int)
    case screenshot(URL)
    case fileReady(ReadyFile)
    case color(HexColor)
    case update(Release)
    case notice(AppNotice)

    /// The page that belongs to it, if there is one.
    var kind: ActivityKind? {
        switch self {
        case .charging, .lowBattery: .battery
        case .timerFinished, .focus: .timer
        case .nowPlaying, .headphones, .volume, .brightness: .music
        case .meeting: .calendar
        case .price: .markets
        case .rain: .weather
        case .screenshot, .fileReady: .shelf
        case .color: .clipboard
        case .update, .notice: nil
        }
    }

    /// A higher rank is never replaced by a lower one.
    var rank: Int {
        switch self {
        case .timerFinished: 4
        case .meeting: 3
        case .lowBattery, .price, .focus: 2
        case .charging, .headphones, .rain, .fileReady, .color, .screenshot, .notice, .update: 1
        case .nowPlaying, .volume, .brightness: 0
        }
    }

    var waitsForAnswer: Bool {
        switch self {
        case .timerFinished, .meeting, .fileReady, .update, .notice: true
        default: false
        }
    }
}

/// Decides what the island shows when several things happen at once.
@Observable
final class ActivityHub {
    private(set) var alert: IslandAlert?
    /// Volume or brightness, shown over whatever else is there while the keys are pressed.
    private(set) var level: IslandAlert?
    /// Silent, or as loud or bright as it gets. The island stretches for a moment, as if it hit something.
    private(set) var levelHitsEnd = false

    /// The pointer is on the island. A message you can click waits for you then.
    @ObservationIgnored var isHeld = false

    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    @ObservationIgnored private var levelTask: Task<Void, Never>?
    private let timer: TimerEngine
    private let battery: BatteryMonitor
    private let music: MusicMonitor
    private let markets: MarketStore
    private let audio: AudioMonitor
    private let calendar: CalendarMonitor
    private let shelf: ShelfStore
    private let todos: TodoStore
    private let awake: KeepAwake
    private let settings: AppSettings

    init(timer: TimerEngine, battery: BatteryMonitor, music: MusicMonitor, markets: MarketStore, audio: AudioMonitor,
         calendar: CalendarMonitor, shelf: ShelfStore, todos: TodoStore, awake: KeepAwake, settings: AppSettings) {
        self.awake = awake
        self.todos = todos
        self.audio = audio
        self.calendar = calendar
        self.shelf = shelf
        self.timer = timer
        self.battery = battery
        self.music = music
        self.settings = settings
        self.markets = markets
    }

    /// Ongoing activities, most important first.
    var live: [ActivityKind] {
        var going: Set<ActivityKind> = []
        if timer.isActive { going.insert(.timer) }
        if calendar.soon != nil { going.insert(.calendar) }
        if settings.showsCalls && (audio.micInUseSince != nil || audio.isMicMuted) { going.insert(.mirror) }
        if battery.isCharging && settings.keepsChargingVisible { going.insert(.battery) }
        if music.isLive { going.insert(.music) }
        if awake.isOn { going.insert(.clipboard) }
        if settings.keepsShelfVisible && !shelf.items.isEmpty { going.insert(.shelf) }
        if markets.pinnedID != nil { going.insert(.markets) }
        if settings.keepsTodosVisible && todos.openCount > 0 { going.insert(.todo) }
        return Self.rank(going)
    }

    var primary: ActivityKind? { live.first }
    var secondary: ActivityKind? { live.dropFirst().first }

    nonisolated static func rank(_ going: Set<ActivityKind>) -> [ActivityKind] {
        [.timer, .calendar, .mirror, .battery, .music, .clipboard, .shelf, .markets, .todo].filter(going.contains)
    }

    func present(_ new: IslandAlert, for seconds: Double) {
        if let alert, alert.rank > new.rank { return }
        alert = new
        dismissTask?.cancel()
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            // Half a minute at most, in case the pointer was only left there.
            for _ in 0..<50 {
                guard let self, isHeld, alert?.waitsForAnswer == true, !Task.isCancelled else { break }
                try? await Task.sleep(for: .seconds(0.6))
            }
            guard !Task.isCancelled else { return }
            self?.alert = nil
        }
    }

    func showLevel(_ new: IslandAlert, hitsEnd: Bool = false) {
        level = new
        levelHitsEnd = hitsEnd
        levelTask?.cancel()
        levelTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.13))
            guard !Task.isCancelled else { return }
            self?.levelHitsEnd = false
            try? await Task.sleep(for: .seconds(1.3))
            guard !Task.isCancelled else { return }
            self?.level = nil
        }
    }

    func dismissAlert() {
        dismissTask?.cancel()
        alert = nil
    }
}
