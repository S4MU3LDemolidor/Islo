import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Observation
import Testing
@testable import Islo

/// Settings that live only in memory, so tests leave nothing on disk.
private nonisolated final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? true }
    override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
}

private func freshDefaults() -> UserDefaults { MemoryDefaults() }

struct TimerTests {
    @Test func countsDownPausesAndResumes() {
        let timer = TimerEngine(defaults: freshDefaults())
        let start = Date.now
        timer.start(600, now: start)
        #expect(timer.remaining(at: start.addingTimeInterval(100)) == 500)
        timer.toggle(now: start.addingTimeInterval(100))
        #expect(!timer.isRunning)
        #expect(timer.remaining(at: start.addingTimeInterval(400)) == 500)
        timer.toggle(now: start.addingTimeInterval(400))
        #expect(timer.remaining(at: start.addingTimeInterval(450)) == 450)
        #expect(timer.fraction(at: start.addingTimeInterval(600)) == 0.5)
        timer.cancel()
        #expect(!timer.isActive)
    }

    @Test func finishesOnTime() async throws {
        let timer = TimerEngine(defaults: freshDefaults())
        var finished: TimeInterval?
        timer.onFinish = { finished = $0 }
        timer.start(0.3)
        try await Task.sleep(for: .seconds(0.8))
        #expect(finished == 0.3)
        #expect(timer.state == .idle)
    }

    @Test func survivesRelaunchButNotAfterItEnded() {
        let defaults = freshDefaults()
        TimerEngine(defaults: defaults).start(600)
        let relaunched = TimerEngine(defaults: defaults)
        relaunched.restore()
        #expect(relaunched.isRunning)

        let old = freshDefaults()
        TimerEngine(defaults: old).start(10, now: .now.addingTimeInterval(-60))
        let late = TimerEngine(defaults: old)
        late.restore()
        #expect(!late.isActive)
    }

    @Test func dialStaysInRange() {
        let timer = TimerEngine(defaults: freshDefaults())
        timer.setDraft(999)
        #expect(timer.draftMinutes == 180)
        timer.setDraft(-4)
        #expect(timer.draftMinutes == 1)
    }
}

struct HubTests {
    @Test func timerAndChargingComeFirst() {
        #expect(ActivityHub.rank([.markets, .music, .battery, .timer]) == [.timer, .battery, .music, .markets])
        #expect(ActivityHub.rank([.markets, .shelf, .music]) == [.music, .shelf, .markets])
        #expect(ActivityHub.rank([.battery, .mirror, .calendar]) == [.calendar, .mirror, .battery])
        #expect(ActivityHub.rank([]).isEmpty)
    }

    @Test func lowBatteryWarnsOncePerLevel() {
        #expect(BatteryMonitor.crossedLowLevel(from: 21, to: 20))
        #expect(!BatteryMonitor.crossedLowLevel(from: 20, to: 19))
        #expect(BatteryMonitor.crossedLowLevel(from: 12, to: 9))
        #expect(!BatteryMonitor.crossedLowLevel(from: 50, to: 49))
    }
}

struct HapticsTests {
    @Test func strengthsFeelDifferentAndOffIsSilent() {
        #expect(Haptics.taps(for: .open, strength: .off).isEmpty && Haptics.taps(for: .dialTick, strength: .off).isEmpty)
        #expect(Haptics.taps(for: .open, strength: .light).count == 1)
        #expect(Haptics.taps(for: .open, strength: .strong).count == 3)
        #expect(Haptics.taps(for: .dialTick, strength: .strong).count == 1)
    }

    @Test func dialTicksOnlyWhenTheMinuteChanges() {
        let timer = TimerEngine(defaults: freshDefaults())
        var ticks = 0
        timer.onDialTick = { ticks += 1 }
        timer.setDraft(6)
        timer.setDraft(6)
        timer.nudgeDraft(by: 1)
        #expect(ticks == 2)
    }

    @Test func choicesAreRemembered() {
        let defaults = freshDefaults()
        let settings = AppSettings(defaults: defaults)
        #expect(settings.haptics == .light && settings.openGesture == .hover)
        settings.haptics = .strong
        settings.openGesture = .click
        let reopened = AppSettings(defaults: defaults)
        #expect(reopened.haptics == .strong && reopened.openGesture == .click)
    }
}

struct PomodoroTests {
    init() { Localizer.shared.show(.english) }

    @Test func runsEveryRoundThenALongBreak() {
        var part: Pomodoro? = Pomodoro(plan: PomodoroPlan(focus: 25, shortBreak: 5, longBreak: 15, rounds: 3))
        var minutes: [Int] = []
        while let current = part {
            minutes.append(current.minutes)
            part = current.next
        }
        #expect(minutes == [25, 5, 25, 5, 25, 15])
    }

    @Test func skippingMovesOnAndEndsTheSession() {
        let timer = TimerEngine(defaults: freshDefaults())
        var parts: [String] = []
        timer.onPhaseChange = { parts.append($0?.title ?? "done") }
        timer.startPomodoro(PomodoroPlan(focus: 10, shortBreak: 2, longBreak: 4, rounds: 2))
        #expect(timer.total == 600)
        timer.toggle()
        for _ in 0..<4 { timer.advance() }
        #expect(parts == ["Short break", "Focus 2 of 2", "Long break", "done"])
        #expect(!timer.isActive && timer.pomodoro == nil)
    }

    @Test func plainTimerEndsASessionAndRelaunchKeepsIt() {
        let defaults = freshDefaults()
        let timer = TimerEngine(defaults: defaults)
        timer.startPomodoro(PomodoroPlan())
        let relaunched = TimerEngine(defaults: defaults)
        relaunched.restore()
        #expect(relaunched.pomodoro?.title == "Focus 1 of 4" && relaunched.isRunning)
        relaunched.start(60)
        #expect(relaunched.pomodoro == nil)
    }

    @Test func breakStartsByItselfWhenFocusEnds() async throws {
        let timer = TimerEngine(defaults: freshDefaults())
        var finished = false
        timer.onFinish = { _ in finished = true }
        timer.startPomodoro(PomodoroPlan(focus: 0, shortBreak: 5, longBreak: 15, rounds: 2))
        try await Task.sleep(for: .seconds(0.4))
        #expect(timer.pomodoro?.phase == .shortBreak && timer.isRunning && !finished)
    }
}

struct PriceAlertTests {
    private func quote(_ price: Double) -> Quote {
        Quote(name: "Tesla", price: price, reference: 390, currency: "USD", points: [390, price], fetchedAt: .now)
    }

    @Test func goesOffOnceWhenThePriceArrives() {
        let markets = MarketStore(defaults: freshDefaults())
        let tesla = Holding(ticker: "TSLA", kind: .stock)
        var hits: [PriceHit] = []
        markets.onPriceHit = { hits.append($0) }
        markets.simulate(quote(390), for: tesla)
        markets.setAlert(tesla, at: 400)
        #expect(markets.alerts[tesla.id]?.isAbove == true)
        markets.simulate(quote(399.99), for: tesla)
        #expect(hits.isEmpty)
        markets.simulate(quote(400), for: tesla)
        markets.simulate(quote(410), for: tesla)
        #expect(hits.count == 1 && markets.alerts.isEmpty)
        markets.setAlert(tesla, at: 380)
        #expect(markets.alerts[tesla.id]?.isAbove == false)
        markets.simulate(quote(379), for: tesla)
        #expect(hits.count == 2)
    }

    @Test func suggestsRoundAmounts() {
        #expect(PriceAlert.step(for: 390) == 2 && PriceAlert.suggestion(for: 390) == 398)
        #expect(PriceAlert.step(for: 90_000) == 500 && PriceAlert.suggestion(for: 90_000) == 92_000)
        #expect(PriceAlert.step(for: 0) == 1)
    }

    @Test func survivesRelaunch() {
        let defaults = freshDefaults()
        let tesla = Holding(ticker: "TSLA", kind: .stock)
        let markets = MarketStore(defaults: defaults)
        markets.simulate(quote(390), for: tesla)
        markets.setAlert(tesla, at: 420)
        #expect(MarketStore(defaults: defaults).alerts[tesla.id]?.target == 420)
    }
}

struct CalendarTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 1
        return calendar
    }
    private let noon = Date(timeIntervalSince1970: 1_798_718_400) // 31 December 2026, 12:00 UTC

    private func event(_ id: String, in minutes: Double, length: Double = 30, link: Bool = true, allDay: Bool = false) -> CalendarEvent {
        CalendarEvent(id: id, title: id, start: noon.addingTimeInterval(minutes * 60), end: noon.addingTimeInterval((minutes + length) * 60),
                      isAllDay: allDay, link: link ? URL(string: "https://zoom.us/j/1") : nil)
    }

    @Test func findsTheCallWhereverItIs() {
        #expect(MeetingLink.find(in: [nil, "Room 4", "Join: https://us02web.zoom.us/j/123?pwd=a.b, thanks"])?.absoluteString == "https://us02web.zoom.us/j/123?pwd=a.b")
        #expect(MeetingLink.find(in: ["https://meet.google.com/abc-defg-hij"])?.host() == "meet.google.com")
        #expect(MeetingLink.find(in: ["<https://teams.microsoft.com/l/meetup-join/19%3ameeting>"])?.absoluteString == "https://teams.microsoft.com/l/meetup-join/19%3ameeting")
        #expect(MeetingLink.find(in: ["https://example.com/zoom.us/j/1", "see https://zoom.us/pricing"]) == nil)
        #expect(MeetingLink.find(in: ["https://evil.com/?u=https://notzoom.us/j/1"]) == nil)
    }

    @Test func picksTheNextMeetingInsideTheWindow() {
        let events = [event("late", in: 20), event("soon", in: 4), event("noLink", in: 2, link: false), event("allDay", in: 1, allDay: true)]
        #expect(CalendarMonitor.nextMeeting(in: events, now: noon, lead: 5, videoOnly: false)?.id == "noLink")
        #expect(CalendarMonitor.nextMeeting(in: events, now: noon, lead: 5, videoOnly: true)?.id == "soon")
        #expect(CalendarMonitor.nextMeeting(in: [event("began", in: -2)], now: noon, lead: 5, videoOnly: true)?.id == "began")
        #expect(CalendarMonitor.nextMeeting(in: [event("old", in: -4)], now: noon, lead: 5, videoOnly: true) == nil)
    }

    @Test func gridCoversTheMonthFromTheFirstWeekday() {
        let grid = CalendarMonitor.grid(for: noon, calendar: utc)
        #expect(grid.count == 42)
        #expect(utc.component(.weekday, from: grid[0]) == 1)
        #expect(utc.dateComponents([.month, .day], from: grid[0]) == DateComponents(month: 11, day: 29))
        #expect(grid.contains(utc.startOfDay(for: noon)))
    }

    @Test func longEventsAppearOnEveryDayTheyTouch() {
        let today = utc.startOfDay(for: noon)
        let days = [today, today.addingTimeInterval(86_400), today.addingTimeInterval(172_800)]
        let trip = CalendarEvent(id: "trip", title: "Trip", start: today, end: days[2], isAllDay: true)
        let result = CalendarMonitor.byDay([event("call", in: 0), trip], days: days, calendar: utc)
        #expect(result[days[0]]?.map(\.id) == ["trip", "call"])
        #expect(result[days[1]]?.map(\.id) == ["trip"] && result[days[2]] == [])
    }
}

struct SoundTests {
    @Test func meterStaysInRange() {
        #expect(CameraMonitor.meter(decibels: -160) == 0 && CameraMonitor.meter(decibels: 0) == 1)
        #expect((0.4...0.7).contains(CameraMonitor.meter(decibels: -27)))
    }

    @Test func readsMediaKeys() {
        #expect(LevelMonitor.decode(0x0000_0A00)?.key == .volumeUp && LevelMonitor.decode(0x0000_0A00)?.isDown == true)
        #expect(LevelMonitor.decode(0x0003_0B00)?.key == .brightnessDown && LevelMonitor.decode(0x0003_0B00)?.isDown == false)
        #expect(LevelMonitor.decode(0x0010_0A00) == nil) // Play/pause stays with macOS.
    }

    @Test func tellsBrightnessKeysFromTheLightSensor() {
        func byHand(_ change: Double, key: Double = 60, click: Double = 60, drag: Double = 60) -> Bool {
            LevelMonitor.isByHand(change: change, sinceKey: key, sinceClick: click, sinceDrag: drag)
        }
        #expect(byHand(0.0625) && byHand(-0.0624995)) // One press, even if macOS doesn't say a key was used.
        #expect(byHand(0.0156, key: 0.1) && byHand(-0.03, key: 0.2, click: 5)) // Smaller steps, right after a key.
        #expect(byHand(0.01, key: 0.4, click: 0.4, drag: 0.02)) // Control Center's slider.
        #expect(!byHand(0.01) && !byHand(-0.004) && !byHand(0.2)) // The room got lighter or darker.
        #expect(!byHand(0.01, key: 0.3, click: 0.3)) // The same, just after an ordinary click.
        #expect(!byHand(0, key: 0.1))
    }

    @Test func readsHeadphoneBattery() throws {
        let json = #"{"SPBluetoothDataType":[{"device_connected":[{"Mouse":{}},{"My AirPods":{"device_batteryLevelLeft":"85 %","device_batteryLevelRight":"72%","device_batteryLevelCase":"40%"}}]}]}"#
        let battery = try #require(HeadphoneBattery.parse(Data(json.utf8), name: "My AirPods"))
        #expect(battery.lowest == 72 && battery.case == 40)
        #expect(HeadphoneBattery.parse(Data(json.utf8), name: "Mouse") == nil)
    }
}

struct ShelfTests {
    @Test func remembersFilesEvenAfterTheyMove() throws {
        let folder = URL.temporaryDirectory.appending(path: "islo-shelf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "note.txt"), moved = folder.appending(path: "renamed.txt")
        try Data("hello".utf8).write(to: file)

        let defaults = freshDefaults()
        let shelf = ShelfStore(defaults: defaults, inbox: folder.appending(path: "inbox"))
        shelf.add([file, file])
        shelf.add([file])
        #expect(shelf.items.count == 1)

        try FileManager.default.moveItem(at: file, to: moved)
        let reopened = ShelfStore(defaults: defaults, inbox: folder.appending(path: "inbox"))
        reopened.restore()
        #expect(reopened.items.map(\.name) == ["renamed.txt"])
        reopened.clear()
        #expect(reopened.items.isEmpty && FileManager.default.fileExists(atPath: moved.path))
    }
}

struct MacStyleTests {
    @Test func remembersTheChosenStyle() {
        let defaults = freshDefaults()
        let settings = AppSettings(defaults: defaults)
        #expect(settings.macStyle == .rings)
        for style in MacStyle.allCases {
            settings.macStyle = style
            #expect(AppSettings(defaults: defaults).macStyle == style)
        }
    }

    @Test func splitsAmountsFromUnits() {
        let memory = MacStat.memory(.init(used: 13_447_512_064, total: 17_179_869_184, pressure: .normal))
        #expect(memory.unit == "GB" && !memory.amount.contains(" ") && memory.text == Format.memory(13_447_512_064))
        #expect(MacStat.processor(load: 0.404, heat: .nominal).text == "40%")
        #expect(MacStat.processor(load: nil, heat: .nominal).text == "–")
        #expect(MacStat.memory(nil).text == "–" && MacStat.storage(nil).share == nil)
    }

    @Test func turnsRedOnlyWhenSomethingNeedsAttention() {
        #expect(MacStat.battery(level: 20, isPluggedIn: false, isCharging: false).isUrgent)
        #expect(!MacStat.battery(level: 20, isPluggedIn: true, isCharging: true).isUrgent)
        #expect(!MacStat.battery(level: 21, isPluggedIn: false, isCharging: false).isUrgent)
        #expect(MacStat.processor(load: 0.95, heat: .nominal).isUrgent && MacStat.processor(load: 0.1, heat: .serious).isUrgent)
        #expect(!MacStat.processor(load: 0.9, heat: .fair).isUrgent)
        #expect(!MacStat.memory(.init(used: 99, total: 100, pressure: .high)).isUrgent)
        #expect(MacStat.memory(.init(used: 50, total: 100, pressure: .critical)).isUrgent)
        #expect(MacStat.storage(.init(used: 93, total: 100)).isUrgent && !MacStat.storage(.init(used: 92, total: 100)).isUrgent)
    }
}

struct SystemTests {
    init() { Localizer.shared.show(.english) }

    @Test func processorLoadSurvivesCounterWrap() {
        let old = SystemProbe.Ticks(busy: UInt32.max - 9, idle: 100)
        #expect(SystemProbe.Ticks(busy: 20, idle: 170).load(since: old) == 0.3)
        #expect(old.load(since: old) == nil)
    }

    @Test func helpersCountTowardTheirApp() {
        let helper = SystemProbe.owner(of: "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper")
        #expect(helper.name == "Google Chrome" && helper.path == "/Applications/Google Chrome.app")
        #expect(SystemProbe.owner(of: "/usr/local/bin/node") == SystemProbe.AppUsage(name: "node", path: nil, memory: 0))
        #expect(SystemProbe.owner(of: "/System/Library/Frameworks/WebKit.framework/XPCServices/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent").name == "Safari and web views")
    }

    @Test func readsThisMac() throws {
        let memory = try #require(SystemProbe.memory())
        #expect(memory.used > 1_000_000_000 && memory.used <= memory.total)
        let storage = try #require(SystemProbe.storage())
        #expect(storage.used > 0 && storage.free > 0 && storage.share < 1)
        #expect(SystemProbe.ticks() != nil && SystemProbe.traffic() != nil)
        let apps = SystemProbe.heaviestApps(limit: 3)
        #expect(apps.count == 3 && apps[0].memory >= apps[2].memory)
    }

    @Test func readsBatteryHealth() throws {
        let json = #"{"SPPowerDataType":[{"_name":"x"},{"sppower_battery_health_info":{"sppower_battery_cycle_count":212,"sppower_battery_health":"Good","sppower_battery_health_maximum_capacity":"94%"}}]}"#
        let health = try #require(SystemProbe.parseHealth(Data(json.utf8)))
        #expect(health.capacity == "94%" && health.cycles == 212 && !health.needsService)
        #expect(SystemProbe.parseHealth(Data("{}".utf8)) == nil)
    }

    @Test func sizesReadLikeApples() {
        let us = Locale(identifier: "en_US")
        #expect(Format.memory(17_179_869_184, locale: us) == "16 GB" && Format.memory(13_447_512_064, locale: us) == "12.5 GB")
        #expect(Format.memory(524_288_000, locale: us) == "500 MB")
        #expect(Format.storage(171_407_351_759, locale: us) == "171 GB" && Format.storage(1_500_000_000_000, locale: us) == "1.5 TB")
        #expect(Format.speed(4_210_000, locale: us) == "4.2 MB/s" && Format.speed(820_400, locale: us) == "820 KB/s")
        #expect(Format.uptime(30) == "1m" && Format.uptime(7300) == "2h" && Format.uptime(260_000) == "3 days")
    }
}

struct FormatTests {
    init() { Localizer.shared.show(.english) }

    @Test func clock() {
        #expect(Format.clock(792) == "13:12")
        #expect(Format.clock(0.4) == "0:01")
        #expect(Format.clock(3753) == "1:02:33")
        #expect(Format.clock(-3) == "0:00")
    }

    @Test func durations() {
        #expect(Format.shortDuration(minutes: 15) == "~15m")
        #expect(Format.shortDuration(minutes: 130) == "~2h 10m")
        #expect(Format.shortDuration(minutes: 120) == "~2h")
    }

    @Test func prices() {
        let us = Locale(identifier: "en_US")
        #expect(Format.price(387.54, currency: "USD", locale: us) == "$387.54")
        #expect(Format.price(0.01234, currency: "USD", locale: us) == "$0.01234")
        #expect(Format.percent(-1.239, locale: us) == "1.24%")
    }
}

struct ParsingTests {
    let now = Date(timeIntervalSince1970: 1_000)

    @Test func spotifyNotification() throws {
        let info: [String: Any] = ["Player State": "Playing", "Name": "Blinding Lights", "Artist": "The Weeknd",
                                   "Track ID": "spotify:track:abc", "Duration": 200_000, "Playback Position": 51.5]
        let track = try #require(TrackParser.notification(info, from: .spotify, previous: nil, now: now))
        #expect(track.duration == 200 && track.position == 51.5 && track.id == "spotify:track:abc")
        #expect(track.position(at: now.addingTimeInterval(10)) == 61.5)
        #expect(track.position(at: now.addingTimeInterval(999)) == 200)
    }

    @Test func stoppedMeansNothingPlaying() {
        #expect(TrackParser.notification(["Player State": "Stopped", "Name": "x"], from: .spotify, previous: nil) == nil)
        #expect(TrackParser.notification([:], from: .appleMusic, previous: nil) == nil)
    }

    @Test func scriptOutput() throws {
        let track = try #require(TrackParser.script("paused\nid1\nGlow\nEcho\n215000\n80000", from: .appleMusic, now: now))
        #expect(track.title == "Glow" && track.duration == 215 && track.position == 80 && !track.isPlaying)
        #expect(TrackParser.script("", from: .spotify) == nil)
    }

    @Test func stock() throws {
        let json = #"{"chart":{"result":[{"meta":{"currency":"USD","symbol":"TSLA","longName":"Tesla, Inc.","shortName":"TESLA   INC","regularMarketPrice":390,"previousClose":400},"indicators":{"quote":[{"close":[400,null,390]}]}}]}}"#
        let quote = try MarketAPI.parseStock(Data(json.utf8), now: now)
        #expect(quote.name == "Tesla, Inc.")
        #expect(quote.points == [400, 390] && quote.changePercent == -2.5 && !quote.isUp)
        #expect(throws: MarketAPI.Failure.self) { try MarketAPI.parseStock(Data(#"{"chart":{"result":null}}"#.utf8)) }
    }

    @Test func crypto() throws {
        let quote = try MarketAPI.parseCrypto(Data("[[2,1,1,105,110,9],[1,1,1,100,105,9]]".utf8), name: "Ether", now: now)
        #expect(quote.price == 110 && quote.reference == 100 && quote.points == [105, 110])
    }
}

struct ShapeTests {
    @Test func notchShapeFillsItsFrameAndFlaresOutward() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 160)
        let box = IslandShape(hangs: true, flare: 12, radius: 34).path(in: rect).boundingRect
        #expect(abs(box.minX + 12) < 0.01 && abs(box.maxX - 412) < 0.01 && abs(box.maxY - 160) < 0.01)
    }

    @Test func timerEdgeStaysInsideTheCard() {
        let rect = CGRect(x: 0, y: 0, width: 470, height: 160)
        for hangs in [true, false] {
            #expect(rect.insetBy(dx: 7.9, dy: 7.9).contains(IslandEdge(hangs: hangs, radius: 34, inset: 8).path(in: rect).boundingRect))
        }
    }
}

struct TabTests {
    @Test func savedOrdersGainNewPagesAndLoseUnknownOnes() {
        #expect(TabOrder.complete([]) == ActivityKind.allCases)
        // An order saved before to-dos existed.
        let order = TabOrder.complete(["battery", "timer", "nonsense", "timer", "music", "calendar", "mirror", "shelf", "markets"])
        #expect(order.count == ActivityKind.allCases.count && Set(order) == Set(ActivityKind.allCases))
        #expect(order.prefix(2) == [.battery, .timer] && order.contains(.todo))
    }

    @Test func hiddenIconsKeepTheirPlace() {
        let order: [ActivityKind] = [.music, .timer, .calendar, .mirror]
        #expect(TabOrder.moving(.music, to: 2, in: order, hidden: []) == [.timer, .calendar, .music, .mirror])
        #expect(TabOrder.moving(.music, to: 1, in: order, hidden: [.timer]) == [.calendar, .timer, .music, .mirror])
        #expect(TabOrder.moving(.mirror, to: 99, in: order, hidden: []) == order)
        #expect(TabOrder.moving(.timer, to: 0, in: order, hidden: [.timer]) == order)
    }

    @Test func choicesAreRememberedAndOneIconAlwaysStays() {
        let defaults = freshDefaults()
        let settings = AppSettings(defaults: defaults)
        #expect(settings.hasDefaultTabs)
        settings.moveTab(.battery, to: 0)
        settings.setTab(.shelf, isVisible: false)
        let reopened = AppSettings(defaults: defaults)
        #expect(reopened.visibleTabs.first == .battery && !reopened.visibleTabs.contains(.shelf) && !reopened.hasDefaultTabs)
        for kind in ActivityKind.allCases { reopened.setTab(kind, isVisible: false) }
        #expect(reopened.visibleTabs.count == 1)
        reopened.resetTabs()
        #expect(AppSettings(defaults: defaults).visibleTabs == ActivityKind.allCases)
    }

    @Test func iconsStayClearOfTheCameraAndEachOther() {
        let notch = IslandMetrics(style: .notch, closedSize: CGSize(width: 209, height: 38), topInset: 0)
        for count in 1...ActivityKind.allCases.count {
            let slots = TabSlots(width: notch.openWidth, count: count, splits: true)
            let camera = (notch.openWidth - 209) / 2...(notch.openWidth + 209) / 2
            let centers = (0..<count).map(slots.center) + [slots.gear]
            for x in centers { #expect(x + 13 <= camera.lowerBound || x - 13 >= camera.upperBound) }
            for (a, b) in zip(centers, centers.dropFirst()) { #expect(b - a >= TabSlots.button) }
            for index in 0..<count { #expect(slots.nearest(to: slots.center(index)) == index) }
        }
    }
}

struct TodoTests {
    @Test func addsTicksAndRemembers() {
        let defaults = freshDefaults()
        let todos = TodoStore(defaults: defaults)
        todos.draft = "  Buy   milk \n"
        #expect(todos.addDraft() && todos.draft.isEmpty)
        todos.draft = "   "
        #expect(!todos.addDraft())
        todos.draft = "Pay rent"
        todos.addDraft()
        #expect(todos.items.map(\.title) == ["Pay rent", "Buy milk"] && todos.openCount == 2)
        todos.toggle(todos.items[1])
        #expect(todos.openCount == 1 && TodoStore(defaults: defaults).items == todos.items)
        todos.clearDone()
        #expect(todos.items.map(\.title) == ["Pay rent"])
        todos.remove(todos.items[0])
        #expect(TodoStore(defaults: defaults).items.isEmpty)
    }
}

struct ShortcutTests {
    @Test func needsAModifierAndIsRemembered() throws {
        #expect(HotKey.Combo(keyCode: 0, flags: [], characters: "a") == nil && HotKey.Combo(keyCode: 0, flags: .shift, characters: "a") == nil)
        let combo = try #require(HotKey.Combo(keyCode: 17, flags: [.command, .control, .capsLock], characters: "t"))
        #expect(combo.title == "⌃⌘ T" && combo.carbonModifiers == 0x1100)
        #expect(HotKey.Combo.optionSpace.carbonModifiers == 0x0800)
        let defaults = freshDefaults()
        let settings = AppSettings(defaults: defaults)
        #expect(settings.quickAdd == .optionSpace && settings.quickAddIsOn)
        settings.quickAdd = combo
        #expect(AppSettings(defaults: defaults).quickAdd == combo)
    }
}

struct LanguageTests {
    private func table(_ language: Language, _ name: String = "Localizable") throws -> [String: String] {
        let bundle = Localizer.bundle(for: language)
        #expect(bundle != .main)
        let file = try #require(bundle.url(forResource: name, withExtension: "strings"))
        return try #require(NSDictionary(contentsOf: file) as? [String: String])
    }

    @Test(arguments: Language.allCases) func everyLanguageIsComplete(language: Language) throws {
        let placeholders = /%(?:@|lld|%)/
        let english = try table(.english), translated = try table(language)
        #expect(english.count > 300 && Set(translated.keys) == Set(english.keys))
        for (key, text) in translated {
            #expect(!text.isEmpty && text.matches(of: placeholders).map(\.output) == key.matches(of: placeholders).map(\.output), "\(key)")
        }
        #expect(try table(language, "InfoPlist").count == 4)
    }

    @Test func picksTheClosestLanguage() {
        #expect(Language.best(for: ["en-BR", "pt-BR"]) == .english && Language.best(for: ["pt-PT", "en-US"]) == .portuguese)
        #expect(Language.best(for: ["ja-JP", "fr-CA"]) == .french && Language.best(for: ["ja-JP"]) == .english && Language.best(for: []) == .english)
    }

    @Test func datesFollowTheLanguageButKeepTheRegion() {
        let locale = Language.german.locale(keeping: Locale(identifier: "en_BR"))
        #expect(locale.language.languageCode == .german && locale.region == .brazil)
        let mac = Locale(identifier: "en_US")
        #expect(Language.english.locale(keeping: mac) == mac)
    }

    @Test func theChoiceIsRememberedAndCanFollowTheMacAgain() throws {
        let domain = "app.islo.tests.language"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let localizer = Localizer(defaults: defaults, domain: domain)
        #expect(localizer.choice == nil && localizer.language == localizer.systemLanguage)
        localizer.choose(.german)
        #expect(Localizer(defaults: defaults, domain: domain).choice == .german)
        #expect(String(localized: "Settings", bundle: localizer.bundle) == "Einstellungen")
        #expect(String(localized: "In \(5) min, at \("9:00")", bundle: localizer.bundle) == "In 5 Min., um 9:00")
        localizer.choose(nil)
        #expect(Localizer(defaults: defaults, domain: domain).choice == nil)
    }
}

/// Stands in for the island on a screen.
@Observable
private final class FakeIsland: TourStage {
    var isOpen = false
    var tab = ActivityKind.music
    func open(_ kind: ActivityKind?) { (isOpen, tab) = (true, kind ?? tab) }
    func close() { isOpen = false }
}

/// A file held over the island.
private final class FakeDrag: NSObject, NSDraggingInfo {
    let source: NSDraggingSource
    let draggingPasteboard: NSPasteboard
    init(source: NSDraggingSource, board: NSPasteboard) { (self.source, draggingPasteboard) = (source, board) }

    var draggingSource: Any? { source }
    let draggingDestinationWindow: NSWindow? = nil
    let draggingSourceOperationMask: NSDragOperation = [.copy, .link, .generic]
    let draggingLocation = NSPoint(x: 300, y: 300)
    let draggedImageLocation = NSPoint.zero
    let draggedImage: NSImage? = nil
    let draggingSequenceNumber = 1
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    let springLoadingHighlight = NSSpringLoadingHighlight.none
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}

struct TourTests {
    private let settings = AppSettings(defaults: freshDefaults())
    private let timer = TimerEngine(defaults: freshDefaults())
    private let todos = TodoStore(defaults: freshDefaults())
    private let shelf = ShelfStore(defaults: freshDefaults(), inbox: .temporaryDirectory)
    private let island = FakeIsland()

    private func tour(pace: Double = 0.02) -> Tour { Tour(timer: timer, todos: todos, shelf: shelf, settings: settings, pace: pace) }

    private func reaches(_ step: Tour.Step?, _ tour: Tour) async -> Bool {
        for _ in 0..<100 where tour.step != step { try? await Task.sleep(for: .milliseconds(20)) }
        return tour.step == step
    }

    @Test func movesOnWhenYouHaveDoneEachThing() async throws {
        settings.hasSeenTour = false
        let tour = tour()
        tour.start(on: island)
        #expect(tour.card(on: island) == .welcome && !tour.holdsOpen(island))
        tour.next()
        #expect(tour.hint(on: island) == .open && !island.isOpen)
        island.open(nil)
        #expect(await reaches(.look, tour) && tour.holdsOpen(island))
        island.tab = .markets
        try await Task.sleep(for: .milliseconds(50))
        #expect(tour.visited == .markets && tour.step == .look)
        tour.next()
        #expect(island.tab == .timer)
        timer.start(600)
        #expect(await reaches(.todo, tour) && !island.isOpen && timer.isActive)
        todos.draft = "Call mom"
        todos.addDraft()
        #expect(await reaches(.tick, tour) && island.tab == .todo)
        todos.toggle(todos.items[0])
        #expect(await reaches(.files, tour) && island.tab == .shelf)
        let file = try #require(tour.practiceFile)
        #expect(FileManager.default.fileExists(atPath: file.path))
        shelf.add([file])
        #expect(await reaches(.setup, tour))
        // What was only for practice is gone. The to-do was yours, so it stays.
        #expect(!timer.isActive && shelf.items.isEmpty && !FileManager.default.fileExists(atPath: file.path) && todos.items.count == 1)
        tour.next()
        #expect(tour.step == .farewell && settings.hasSeenTour)
        #expect(await reaches(nil, tour))
    }

    @Test func everyStepCanBeSkippedAndYourOwnThingsAreLeftAlone() {
        let tour = tour()
        timer.start(600)
        tour.start(on: island)
        var seen: [Tour.Step] = []
        while let step = tour.step, seen.count < 20 {
            seen.append(step)
            tour.next()
        }
        // The timer lesson makes no sense while yours is going, and there's no to-do to tick.
        #expect(seen == [.welcome, .open, .look, .todo, .files, .setup, .farewell])
        #expect(timer.isActive && todos.items.isEmpty && shelf.items.isEmpty)
    }

    @Test func leavingEndsItForGoodOnOneIslandOnly() {
        settings.hasSeenTour = false
        let tour = tour(), other = FakeIsland()
        tour.start(on: island)
        #expect(tour.card(on: other) == nil && tour.hint(on: other) == nil)
        tour.next()
        #expect(tour.hint(on: other) == nil && !tour.holdsOpen(other))
        tour.move(to: other)
        #expect(tour.hint(on: other) == .open && tour.hint(on: island) == nil)
        #expect(tour.isHere(other) && !tour.isHere(island))
        tour.stop()
        #expect(tour.step == nil && settings.hasSeenTour && tour.hint(on: other) == nil && !tour.isHere(other))
    }

    @Test func unpluggingAScreenAfterAStepIsDoneMovesOn() async {
        // Slow enough to change islands while the result is still on show.
        let tour = tour(pace: 1), other = FakeIsland()
        tour.start(on: island)
        while tour.step != .timer { tour.next() }
        timer.start(600)
        for _ in 0..<50 where !tour.isDone { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(tour.isDone)
        tour.move(to: other)
        #expect(tour.hint(on: other) == .todo && !tour.isDone)
        tour.stop()
        #expect(!timer.isActive)
    }

    @Test func thePracticeFileIsAcceptedLikeAnyOther() async throws {
        let tour = tour(pace: 1)
        tour.start(on: island)
        while tour.step != .files { tour.next() }
        let file = try #require(tour.practiceFile)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        board.writeObjects([file as NSURL])
        let island = DropView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
        island.shelf = shelf
        island.targetAt = { _ in .shelf }
        let source = PracticeDragView()
        let drag = FakeDrag(source: source, board: board)
        #expect(island.draggingEntered(drag) == .copy && shelf.target == .shelf)
        #expect(island.performDragOperation(drag))
        for _ in 0..<50 where !tour.isDone { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(tour.isDone && shelf.items.count == 1)
        tour.stop()
        #expect(shelf.items.isEmpty && !FileManager.default.fileExists(atPath: file.path))
    }

    @Test func withoutTheShortcutTheListOpensByItself() {
        let tour = tour()
        tour.hasShortcut = { false }
        tour.start(on: island)
        while tour.step != .todo { tour.next() }
        #expect(island.isOpen && island.tab == .todo)
    }
}

struct ShortcutDelivery {
    // macOS keeps pointing at it, so it has to outlive the test.
    static let hotKey = HotKey()

    /// SwiftUI ignores a request for the cursor made while macOS is still handing over the shortcut,
    /// so the to-do field opened without being ready to type in.
    @Test func arrivesAfterMacOSIsDoneWithIt() async throws {
        let hotKey = Self.hotKey
        let everyModifier: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
        #expect(hotKey.register(.init(keyCode: kVK_F19, modifiers: everyModifier.rawValue, key: "F19")))
        defer { hotKey.unregister() }
        var presses = 0
        hotKey.onPress = { presses += 1 }

        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        SendEventToEventTarget(event, GetApplicationEventTarget())
        #expect(presses == 0)
        try await Task.sleep(for: .milliseconds(100))
        #expect(presses == 1)
    }
}
