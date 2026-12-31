import AppKit

/// Owns every long-lived object and wires them together.
final class AppCore {
    static let shared = AppCore()

    let settings = AppSettings()
    let timer = TimerEngine()
    let battery = BatteryMonitor()
    let music = MusicMonitor()
    let markets = MarketStore()
    let audio = AudioMonitor()
    let shelf = ShelfStore()
    let todos = TodoStore()
    let system = SystemMonitor()
    #if DEBUG
    /// Tests copy and paste on a clipboard of their own.
    let clipboard = ProcessInfo.processInfo.arguments.contains("-private-clipboard") ? ClipboardStore(board: NSPasteboard(name: .init("app.islo.debug.clipboard"))) : ClipboardStore()
    #else
    let clipboard = ClipboardStore()
    #endif
    let awake = KeepAwake()
    let files = FileNews()
    let weather = WeatherStore()
    let lyrics = LyricsStore()
    let updates = UpdateChecker()
    let notices = NotificationReader()
    let camera: CameraMonitor
    let calendar: CalendarMonitor
    let levels: LevelMonitor
    let hub: ActivityHub
    let tour: Tour

    private lazy var islands = IslandCoordinator(core: self)
    private let hotKey = HotKey()
    /// macOS refused the shortcut, usually because something else has it.
    let shortcut = ShortcutStatus()
    private lazy var settingsWindow = SettingsWindowController(core: self)

    private init() {
        camera = CameraMonitor(audio: audio)
        calendar = CalendarMonitor(settings: settings)
        levels = LevelMonitor(audio: audio)
        hub = ActivityHub(timer: timer, battery: battery, music: music, markets: markets, audio: audio,
                          calendar: calendar, shelf: shelf, todos: todos, awake: awake, settings: settings)
        tour = Tour(timer: timer, todos: todos, shelf: shelf, settings: settings)
    }

    func start() {
        timer.onFinish = { [unowned self] total in
            hub.present(.timerFinished(total: total), for: 90)
            NSSound(named: "Glass")?.play()
        }
        timer.onPhaseChange = { [unowned self] part in
            hub.present(.focus(part), for: 6)
            NSSound(named: part?.isBreak == false ? "Hero" : "Glass")?.play()
        }
        timer.onDialTick = { [unowned self] in Haptics.play(.dialTick, strength: settings.haptics) }
        battery.onPowerChange = { [unowned self] event in
            switch event {
            case .pluggedIn where settings.showsChargingAlert:
                hub.present(.charging, for: 3.5)
            case .low:
                // Better asleep than empty.
                if battery.level <= 10 { awake.turnOff() }
                if settings.showsLowBatteryAlert { hub.present(.lowBattery, for: 6) }
            default:
                break
            }
        }
        music.onTrackChange = { [unowned self] track in
            guard settings.showsSongChanges else { return }
            hub.present(.nowPlaying(title: track.title, artist: track.artist), for: 3)
        }

        calendar.onReminder = { [unowned self] event in
            hub.present(.meeting(event), for: 15)
            NSSound(named: "Ping")?.play()
        }
        markets.onPriceHit = { [unowned self] hit in
            hub.present(.price(hit), for: 10)
            NSSound(named: "Ping")?.play()
        }
        audio.onHeadphones = { [unowned self] name in
            if settings.showsHeadphones { hub.present(.headphones(name: name), for: 4.5) }
        }
        audio.onVolumeChange = { [unowned self] in
            if settings.showsLevels { hub.showLevel(.volume, hitsEnd: !audio.isOutputMuted && Self.isEnd(audio.volume)) }
        }
        levels.onBrightness = { [unowned self] in
            if settings.showsLevels { hub.showLevel(.brightness, hitsEnd: Self.isEnd(levels.brightness)) }
        }
        levels.canShow = { [unowned self] in islands.isAnyVisible }

        files.onScreenshot = { [unowned self] url in
            shelf.add([url])
            hub.present(.screenshot(url), for: 3.5)
        }
        files.onReady = { [unowned self] file in
            // Loading these for the first time takes a moment, so it's done before anything moves.
            NSSound(named: "Glass")?.play()
            _ = NSWorkspace.shared.icon(forFile: file.url.path).cgImage(forProposedRect: nil, context: nil, hints: nil)
            Task { hub.present(.fileReady(file), for: 8) }
        }
        weather.onRain = { [unowned self] minutes in
            if settings.warnsOfRain { hub.present(.rain(minutes: minutes), for: 7) }
        }
        updates.onNew = { [unowned self] release in hub.present(.update(release), for: 20) }
        notices.onNotice = { [unowned self] notice in hub.present(.notice(notice), for: 6) }

        timer.restore()
        shelf.restore()
        audio.start()
        calendar.start()
        levels.followBrightness()
        if settings.showsLevels && settings.replacesSystemLevels { levels.turnOn(asking: false) }
        battery.start()
        music.start()
        markets.start()
        islands.start()
        follow { [settings] in settings.theme } _: { ThemeStore.shared.theme = $0 }
        follow { [settings] in settings.keepsClipboard } _: { [clipboard] in $0 ? clipboard.start() : clipboard.stop() }
        follow { [settings] in settings.shelvesScreenshots } _: { [files] in files.followScreenshots($0) }
        follow { [settings] in settings.checksForUpdates } _: { [updates] in $0 ? updates.start() : updates.stop() }
        follow { [settings] in settings.noticeConsent } _: { [notices] in notices.turnOn(with: $0, asking: false) }
        files.start()
        weather.start()
        hotKey.onPress = { [unowned self] in quickAdd() }
        watchShortcut()
        tour.onDone = { [unowned self] in Haptics.play(.open, strength: settings.haptics) }
        tour.hasShortcut = { [unowned self] in settings.quickAddIsOn && !shortcut.isRefused }
        if !settings.hasSeenTour { startTour(after: 1) }

        #if DEBUG
        DebugRemote.shared.start(core: self, islands: islands)
        #endif
    }

    /// Does something now, and again each time the value changes.
    private func follow<Value>(_ value: @escaping @MainActor @Sendable () -> Value, _ action: @escaping @MainActor @Sendable (Value) -> Void) {
        action(withObservationTracking(value) { [weak self] in
            Task { @MainActor in self?.follow(value, action) }
        })
    }

    /// Shows Apple's magnifying glass. The color you click is copied.
    func pickColor() {
        NSColorSampler().show { [weak self] color in
            guard let color = color.flatMap({ HexColor($0) }) else { return }
            Task { @MainActor in self?.picked(color) }
        }
    }

    func picked(_ color: HexColor) {
        clipboard.copy(color, as: settings.colorStyle)
        hub.present(.color(color), for: 2.5)
        Haptics.play(.dialTick, strength: settings.haptics)
    }

    private static func isEnd(_ level: Double) -> Bool { level < 0.001 || level > 0.999 }

    func stop() {
        camera.turnOff()
        audio.undoMute()
        awake.turnOff()
    }

    /// Opens the mirror on the screen the pointer is on.
    func checkCamera() { islands.current?.model.openMirror() }

    /// Opens the to-do list on the screen the pointer is on, ready to type.
    func quickAdd() {
        // During the tour it happens where you're reading, wherever the pointer is.
        let island = islands.controllers.first { $0.model.tourHint != nil } ?? islands.current
        island?.model.toggleQuickAdd()
    }

    /// Shows how Islo works, on the screen the pointer is on.
    func startTour(after delay: Double = 0) {
        Task {
            // Lets a click on a menu or in Settings finish first.
            try? await Task.sleep(for: .seconds(delay))
            if let island = islands.current?.model { tour.start(on: island) }
        }
    }

    private func watchShortcut() {
        withObservationTracking {
            if settings.quickAddIsOn && !shortcut.isRecording {
                let combo = settings.quickAdd
                shortcut.isRefused = !hotKey.register(combo)
            } else {
                hotKey.unregister()
            }
        } onChange: { [weak self] in
            Task { @MainActor in self?.watchShortcut() }
        }
    }

    func showSettings(_ pane: SettingsPane? = nil) {
        if let pane { UserDefaults.standard.set(pane.rawValue, forKey: SettingsPane.key) }
        settingsWindow.show()
    }
}
