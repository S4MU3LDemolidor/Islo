import Foundation
import Observation

@Observable
final class AppSettings {
    enum OpenGesture: String, CaseIterable { case hover, click }
    enum Displays: String, CaseIterable { case all, notchOnly }

    @ObservationIgnored private let defaults: UserDefaults

    var openGesture: OpenGesture { didSet { defaults.set(openGesture.rawValue, forKey: "openGesture") } }
    var haptics: Haptics.Strength { didSet { defaults.set(haptics.rawValue, forKey: "haptics") } }
    var displays: Displays { didSet { defaults.set(displays.rawValue, forKey: "displays") } }
    /// Every page's icon in order, hidden ones included.
    private(set) var tabOrder: [ActivityKind] { didSet { defaults.set(tabOrder.map(\.rawValue), forKey: "tabOrder") } }
    private(set) var hiddenTabs: Set<ActivityKind> { didSet { defaults.set(hiddenTabs.map(\.rawValue).sorted(), forKey: "hiddenTabs") } }
    /// The shortcut that adds a to-do from any app.
    var quickAdd: HotKey.Combo { didSet { defaults.set(try? JSONEncoder().encode(quickAdd), forKey: "quickAdd") } }
    var quickAddIsOn: Bool { didSet { defaults.set(quickAddIsOn, forKey: "quickAddIsOn") } }
    var keepsTodosVisible: Bool { didSet { defaults.set(keepsTodosVisible, forKey: "keepsTodosVisible") } }
    var macStyle: MacStyle { didSet { defaults.set(macStyle.rawValue, forKey: "macStyle") } }
    var showsSongChanges: Bool { didSet { defaults.set(showsSongChanges, forKey: "showsSongChanges") } }
    var showsChargingAlert: Bool { didSet { defaults.set(showsChargingAlert, forKey: "showsChargingAlert") } }
    var keepsChargingVisible: Bool { didSet { defaults.set(keepsChargingVisible, forKey: "keepsChargingVisible") } }
    var showsLowBatteryAlert: Bool { didSet { defaults.set(showsLowBatteryAlert, forKey: "showsLowBatteryAlert") } }
    var showsHeadphones: Bool { didSet { defaults.set(showsHeadphones, forKey: "showsHeadphones") } }
    /// Keeps the microphone in the island while an app is listening, or while it's muted.
    var showsCalls: Bool { didSet { defaults.set(showsCalls, forKey: "showsCalls") } }
    var keepsShelfVisible: Bool { didSet { defaults.set(keepsShelfVisible, forKey: "keepsShelfVisible") } }
    /// Minutes of warning before a meeting. Zero turns reminders off.
    var meetingLead: Int { didSet { defaults.set(meetingLead, forKey: "meetingLead") } }
    var remindsVideoCallsOnly: Bool { didSet { defaults.set(remindsVideoCallsOnly, forKey: "remindsVideoCallsOnly") } }
    var showsLevels: Bool { didSet { defaults.set(showsLevels, forKey: "showsLevels") } }
    /// Also hides Apple's own volume and brightness pop-up. Off until asked for, because it needs a permission.
    var replacesSystemLevels: Bool { didSet { defaults.set(replacesSystemLevels, forKey: "replacesSystemLevels") } }
    var hasSeenTour: Bool { didSet { defaults.set(hasSeenTour, forKey: "hasSeenTour") } }
    var theme: Theme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    /// Off until asked for, because it watches everything that's copied.
    var keepsClipboard: Bool { didSet { defaults.set(keepsClipboard, forKey: "keepsClipboard") } }
    var colorStyle: ColorStyle { didSet { defaults.set(colorStyle.rawValue, forKey: "colorStyle") } }
    var shelvesScreenshots: Bool { didSet { defaults.set(shelvesScreenshots, forKey: "shelvesScreenshots") } }
    var degrees: Degrees { didSet { defaults.set(degrees.rawValue, forKey: "degrees") } }
    var warnsOfRain: Bool { didSet { defaults.set(warnsOfRain, forKey: "warnsOfRain") } }
    var showsLyrics: Bool { didSet { defaults.set(showsLyrics, forKey: "showsLyrics") } }
    var checksForUpdates: Bool { didSet { defaults.set(checksForUpdates, forKey: "checksForUpdates") } }
    /// Notifications stay off until every point of the check has been agreed to. Turning them off forgets this.
    var noticeConsent: NoticeConsent? { didSet { defaults.set(noticeConsent.flatMap { try? JSONEncoder().encode($0) }, forKey: "noticeConsent") } }
    var pomodoro: PomodoroPlan { didSet { defaults.set(try? JSONEncoder().encode(pomodoro), forKey: "pomodoro") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            "showsSongChanges": true, "showsChargingAlert": true, "keepsChargingVisible": true,
            "showsLowBatteryAlert": true, "showsHeadphones": true, "showsCalls": true, "keepsShelfVisible": true,
            "quickAddIsOn": true, "keepsTodosVisible": true, "showsLevels": true, "warnsOfRain": true, "checksForUpdates": true,
        ])
        openGesture = OpenGesture(rawValue: defaults.string(forKey: "openGesture") ?? "") ?? .hover
        haptics = Haptics.Strength(rawValue: defaults.string(forKey: "haptics") ?? "") ?? .light
        displays = Displays(rawValue: defaults.string(forKey: "displays") ?? "") ?? .all
        tabOrder = TabOrder.complete(defaults.object(forKey: "tabOrder") as? [String] ?? [])
        hiddenTabs = Set((defaults.object(forKey: "hiddenTabs") as? [String] ?? []).compactMap(ActivityKind.init(rawValue:)))
        quickAdd = defaults.data(forKey: "quickAdd").flatMap { try? JSONDecoder().decode(HotKey.Combo.self, from: $0) } ?? .optionSpace
        quickAddIsOn = defaults.bool(forKey: "quickAddIsOn")
        keepsTodosVisible = defaults.bool(forKey: "keepsTodosVisible")
        macStyle = MacStyle(rawValue: defaults.string(forKey: "macStyle") ?? "") ?? .rings
        showsSongChanges = defaults.bool(forKey: "showsSongChanges")
        showsChargingAlert = defaults.bool(forKey: "showsChargingAlert")
        keepsChargingVisible = defaults.bool(forKey: "keepsChargingVisible")
        showsLowBatteryAlert = defaults.bool(forKey: "showsLowBatteryAlert")
        showsHeadphones = defaults.bool(forKey: "showsHeadphones")
        showsCalls = defaults.bool(forKey: "showsCalls")
        keepsShelfVisible = defaults.bool(forKey: "keepsShelfVisible")
        meetingLead = defaults.object(forKey: "meetingLead") as? Int ?? 5
        remindsVideoCallsOnly = defaults.object(forKey: "remindsVideoCallsOnly") as? Bool ?? false
        showsLevels = defaults.bool(forKey: "showsLevels")
        replacesSystemLevels = defaults.object(forKey: "replacesSystemLevels") as? Bool ?? false
        hasSeenTour = defaults.bool(forKey: "hasSeenTour")
        theme = Theme(rawValue: defaults.string(forKey: "theme") ?? "") ?? .black
        keepsClipboard = defaults.object(forKey: "keepsClipboard") as? Bool ?? false
        colorStyle = ColorStyle(rawValue: defaults.string(forKey: "colorStyle") ?? "") ?? .hex
        shelvesScreenshots = defaults.object(forKey: "shelvesScreenshots") as? Bool ?? false
        degrees = Degrees(rawValue: defaults.string(forKey: "degrees") ?? "") ?? .local
        warnsOfRain = defaults.bool(forKey: "warnsOfRain")
        showsLyrics = defaults.object(forKey: "showsLyrics") as? Bool ?? false
        checksForUpdates = defaults.bool(forKey: "checksForUpdates")
        noticeConsent = defaults.data(forKey: "noticeConsent").flatMap { try? JSONDecoder().decode(NoticeConsent.self, from: $0) }.flatMap { $0.isValid ? $0 : nil }
        pomodoro = defaults.data(forKey: "pomodoro").flatMap { try? JSONDecoder().decode(PomodoroPlan.self, from: $0) } ?? PomodoroPlan()
    }

    // MARK: Icons

    var visibleTabs: [ActivityKind] { tabOrder.filter { !hiddenTabs.contains($0) } }

    func moveTab(_ kind: ActivityKind, to index: Int) {
        tabOrder = TabOrder.moving(kind, to: index, in: tabOrder, hidden: hiddenTabs.subtracting([kind]))
    }

    /// One icon always stays, so there's something to open.
    func setTab(_ kind: ActivityKind, isVisible: Bool) {
        if isVisible { hiddenTabs.remove(kind) } else if visibleTabs != [kind] { hiddenTabs.insert(kind) }
    }

    /// Moves a row in Settings, where hidden pages are listed too.
    func moveRow(_ kind: ActivityKind, to index: Int) {
        tabOrder = TabOrder.moving(kind, to: index, in: tabOrder, hidden: [])
    }

    var hasDefaultTabs: Bool { tabOrder == ActivityKind.allCases && hiddenTabs.isEmpty }

    func resetTabs() { (tabOrder, hiddenTabs) = (ActivityKind.allCases, []) }
}
