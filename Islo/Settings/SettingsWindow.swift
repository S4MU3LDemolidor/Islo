import SwiftUI

final class SettingsWindowController: NSObject, NSWindowDelegate {
    private unowned let core: AppCore
    private var window: NSWindow?
    private var lastFrame: NSRect?

    init(core: AppCore) { self.core = core }

    func show() {
        if window == nil {
            let new = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(core: core)))
            new.title = L("Islo Settings")
            new.styleMask = [.titled, .closable, .resizable, .fullSizeContentView]
            new.setContentSize(NSSize(width: 720, height: 520))
            new.contentMinSize = NSSize(width: 680, height: 420)
            new.isReleasedWhenClosed = false
            new.delegate = self
            if let lastFrame { new.setFrame(lastFrame, display: false) } else { new.center() }
            window = new
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    /// A closed window would keep its page alive, and with it the price checks and Mac readings that page asked for.
    func windowWillClose(_ notification: Notification) {
        lastFrame = window?.frame
        window?.contentViewController = nil
        window = nil
    }
}

/// The pages in Settings, in order.
enum SettingsPane: String, CaseIterable {
    case island, themes, notices, todo, calls, timer, music, files, clipboard, weather, markets, mac, levels

    static let key = "settings.pane"

    var title: String {
        switch self {
        case .island: L("Island")
        case .themes: L("Themes")
        case .notices: L("Notifications")
        case .todo: L("To-do")
        case .calls: L("Calendar and calls")
        case .timer: L("Timer")
        case .music: L("Music")
        case .files: L("Files")
        case .clipboard: L("Clipboard and colors")
        case .weather: L("Weather")
        case .markets: L("Stocks and crypto")
        case .mac: L("Your Mac")
        case .levels: L("Battery and sound")
        }
    }

    var symbol: String {
        switch self {
        case .island: "capsule.fill"
        case .themes: "paintpalette.fill"
        case .notices: "bell.badge.fill"
        case .todo: "checklist"
        case .calls: "video.fill"
        case .timer: "timer"
        case .music: "music.note"
        case .files: "tray.full.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .weather: "cloud.sun.fill"
        case .markets: "chart.line.uptrend.xyaxis"
        case .mac: "gauge.with.dots.needle.67percent"
        case .levels: "speaker.wave.2.fill"
        }
    }

    var color: Color {
        switch self {
        case .island: .black
        case .themes: .indigo
        case .notices: .red
        case .todo: .teal
        case .calls: .green
        case .timer: .orange
        case .music: .pink
        case .files: .blue
        case .clipboard: .brown
        case .weather: .cyan
        case .markets: .mint
        case .mac: .purple
        case .levels: .gray
        }
    }
}

struct SettingsView: View {
    let core: AppCore
    @AppStorage(SettingsPane.key) private var pane = SettingsPane.island

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(SettingsPane.allCases, id: \.self, selection: Binding { pane } set: { if let new = $0 { pane = new } }) { item in
                Label {
                    Text(item.title)
                } icon: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(item.color.gradient, in: .rect(cornerRadius: 6, style: .continuous))
                }
            }
            .frame(minWidth: 205)
            .navigationSplitViewColumnWidth(min: 205, ideal: 205, max: 240)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Form {
                switch pane {
                case .island: IslandSettings(settings: core.settings, updates: core.updates) { core.startTour() }
                case .themes: ThemeSettings(settings: core.settings)
                case .notices: NoticeSettings(settings: core.settings, reader: core.notices)
                case .files: FileSettings(settings: core.settings, files: core.files)
                case .clipboard: ClipboardSettings(settings: core.settings, clipboard: core.clipboard)
                case .weather: WeatherSettings(settings: core.settings, weather: core.weather)
                case .todo: TodoSettings(settings: core.settings, shortcut: core.shortcut)
                case .calls: CallSettings(settings: core.settings, calendar: core.calendar)
                case .timer: TimerSettings(settings: core.settings)
                case .music: MusicSettings(settings: core.settings, music: core.music)
                case .markets: MarketSettings(markets: core.markets)
                case .mac: MacSettings(settings: core.settings, battery: core.battery, system: core.system)
                case .levels: LevelSettings(settings: core.settings, levels: core.levels)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(pane.title)
        }
    }
}

/// A row that says whether macOS lets Islo use something, with the button to fix it.
private struct AccessRow: View {
    let title: String
    let isGranted: Bool
    var button = L("Allow in System Settings")
    let action: () -> Void

    var body: some View {
        LabeledContent(title) {
            if isGranted { Text(L("Connected")).foregroundStyle(.secondary) } else { Button(button, action: action) }
        }
    }
}

struct Footer: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).foregroundStyle(.secondary) }
}

private struct IslandSettings: View {
    @Bindable var settings: AppSettings
    let updates: UpdateChecker
    let startTour: () -> Void
    @State private var opensAtLogin = LoginItem.isOn
    @State private var loginProblem: String?

    var body: some View {
        Section {
            Toggle(L("Open Islo when you log in"), isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { _, on in setLogin(on) }
            if let loginProblem { Text(loginProblem).font(.callout).foregroundStyle(.red) }
            LanguagePicker()
            Picker(L("Show on"), selection: $settings.displays) {
                Text(L("All displays")).tag(AppSettings.Displays.all)
                Text(L("Display with a notch")).tag(AppSettings.Displays.notchOnly)
            }
        }
        Section {
            Picker(L("Open the island when you"), selection: $settings.openGesture) {
                Text(L("Hover")).tag(AppSettings.OpenGesture.hover)
                Text(L("Click")).tag(AppSettings.OpenGesture.click)
            }
            .pickerStyle(.segmented)
            Picker(L("Trackpad haptics"), selection: $settings.haptics) {
                Text(L("Off")).tag(Haptics.Strength.off)
                Text(L("Light")).tag(Haptics.Strength.light)
                Text(L("Strong")).tag(Haptics.Strength.strong)
            }
            .pickerStyle(.segmented)
            // Lets you feel each choice while your finger is still on the trackpad.
            .onChange(of: settings.haptics) { _, new in Haptics.play(.open, strength: new) }
        } header: {
            Text(L("Opening"))
        } footer: {
            Footer(L("You feel haptics on a built-in trackpad or Magic Trackpad, while your finger is touching it."))
        }
        IconSettings(settings: settings)
        Section {
            LabeledContent(L("Learn how Islo works")) { Button(L("Take the Tour"), action: startTour) }
            LabeledContent(L("Islo \(UpdateChecker.version) is free and open source")) {
                Button(L("See the Code")) { NSWorkspace.shared.open(Self.code) }
            }
        }
        Section {
            Toggle(L("Tell me when there's a new version"), isOn: $settings.checksForUpdates)
            if let newer = updates.newer {
                LabeledContent(L("Islo \(newer.version) is here")) {
                    Button(L("See what's new")) { NSWorkspace.shared.open(newer.page) }
                    Button(L("Get it")) { NSWorkspace.shared.open(newer.download) }
                }
            } else {
                LabeledContent(updates.lastCheck.map { $0 ? L("You have the newest version") : L("Couldn't check. Try again later.") } ?? L("New versions")) {
                    Button(L("Check Now")) { Task { await updates.check() } }.disabled(updates.isChecking)
                }
            }
        } footer: {
            Footer(L("Islo asks GitHub once a day. It never installs anything by itself."))
        }
    }

    private static let code = URL(string: "https://github.com/S4MU3LDemolidor/Islo")!

    private func setLogin(_ on: Bool) {
        do {
            try LoginItem.set(on)
            loginProblem = nil
        } catch {
            loginProblem = L("macOS didn't accept the change: \(error.localizedDescription)")
            opensAtLogin = LoginItem.isOn
        }
    }
}

private struct CallSettings: View {
    @Bindable var settings: AppSettings
    let calendar: CalendarMonitor

    var body: some View {
        Section {
            AccessRow(title: L("Calendar"), isGranted: calendar.access == .granted,
                      button: calendar.access == .undecided ? L("Connect") : L("Allow in System Settings")) {
                if calendar.access == .undecided { calendar.connect() } else { SystemSettings.open(.calendars) }
            }
            Picker(L("Remind me before a meeting"), selection: $settings.meetingLead) {
                Text(L("Never")).tag(0)
                Text(L("1 minute")).tag(1)
                Text(L("5 minutes")).tag(5)
                Text(L("10 minutes")).tag(10)
                Text(L("15 minutes")).tag(15)
            }
            Toggle(L("Only for events with a video call"), isOn: $settings.remindsVideoCallsOnly)
                .disabled(settings.meetingLead == 0)
        } header: {
            Text(L("Calendar"))
        } footer: {
            Footer(L("Islo reads the Mac's Calendar app. To see Google or Outlook events, add that account in System Settings, under Internet Accounts."))
        }
        Section {
            Toggle(L("Keep the microphone in the island during calls"), isOn: $settings.showsCalls)
        } header: {
            Text(L("Calls"))
        } footer: {
            Footer(L("Click the microphone to mute it in every app. The camera only turns on when you ask for it, and nothing is recorded."))
        }
    }
}

private struct TimerSettings: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section {
            stepper(L("Focus"), value: $settings.pomodoro.focus, in: 5...90, by: 5)
            stepper(L("Short break"), value: $settings.pomodoro.shortBreak, in: 1...30, by: 1)
            stepper(L("Long break"), value: $settings.pomodoro.longBreak, in: 5...60, by: 5)
            Stepper(value: $settings.pomodoro.rounds, in: 1...8) {
                LabeledContent(L("Rounds before the long break"), value: "\(settings.pomodoro.rounds)")
            }
        } header: {
            Text(L("Focus sessions"))
        } footer: {
            Footer(L("Each part starts by itself. Changes apply to the next session."))
        }
    }

    private func stepper(_ title: String, value: Binding<Int>, in range: ClosedRange<Int>, by step: Int) -> some View {
        Stepper(value: value, in: range, step: step) { LabeledContent(title, value: L("\(value.wrappedValue) min")) }
    }
}

private struct MusicSettings: View {
    @Bindable var settings: AppSettings
    let music: MusicMonitor

    var body: some View {
        Section {
            Toggle(L("Show the title when the song changes"), isOn: $settings.showsSongChanges)
            ForEach(PlayerApp.allCases.filter { $0.url != nil }, id: \.self) { player in
                LabeledContent(player.displayName) { status(player) }
            }
        }
        .task { await music.refresh() }
        Section {
            Toggle(L("Show the lyrics on the music page"), isOn: $settings.showsLyrics)
        } header: {
            Text(L("Lyrics"))
        } footer: {
            Footer(L("Lyrics come from LRCLIB, a free collection made by its users. It gets the song's title, artist and length, and only while this is on."))
        }
    }

    @ViewBuilder
    private func status(_ player: PlayerApp) -> some View {
        switch music.permissions[player] {
        case _ where music.busy.contains(player): ProgressView().controlSize(.small)
        case .granted: Text(L("Connected")).foregroundStyle(.secondary)
        case .silent: Button(L("Restart \(player.displayName)")) { music.restart(player) }
        case .denied: Button(L("Allow in System Settings")) { SystemSettings.open(.automation) }
        case .undecided: Button(L("Connect")) { music.connect(player) }
        case .notRunning, nil: Text(L("Open it to connect")).foregroundStyle(.secondary)
        }
    }
}

private struct MacSettings: View {
    let settings: AppSettings
    let battery: BatteryMonitor
    let system: SystemMonitor

    var body: some View {
        Section {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 14) {
                ForEach(MacStyle.allCases, id: \.self) { choice($0) }
            }
            .padding(.vertical, 6)
        } header: {
            Text(L("Style"))
        } footer: {
            Footer(L("Rings, Numbers and Lines keep it simple. Click the page in the island to see the details, and click again to go back."))
        }
    }

    /// A small copy of the real page, with this Mac's own numbers.
    private func choice(_ style: MacStyle) -> some View {
        let isSelected = settings.macStyle == style
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let scale = 0.42, width = 470.0
        return Button { settings.macStyle = style } label: {
            VStack(spacing: 7) {
                MacCard(style: style, battery: battery, system: system)
                    .frame(width: width, height: style.height(hasBattery: battery.hasBattery))
                    .scaleEffect(scale)
                    .frame(width: width * scale, height: 112)
                    .background(.black)
                    .clipShape(shape)
                    .environment(\.colorScheme, .dark)
                    .allowsHitTesting(false)
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
                    }
                Text(style.title).fontWeight(isSelected ? .semibold : .regular)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(Motion.press, value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct LevelSettings: View {
    @Bindable var settings: AppSettings
    let levels: LevelMonitor

    var body: some View {
        Section(L("Battery")) {
            Toggle(L("Keep the battery level in the island while charging"), isOn: $settings.keepsChargingVisible)
            Toggle(L("Show the full bar when you plug in"), isOn: $settings.showsChargingAlert)
            Toggle(L("Warn at 20%, 10% and 5%"), isOn: $settings.showsLowBatteryAlert)
        }
        Section {
            Toggle(L("Show volume and brightness in the island"), isOn: $settings.showsLevels)
            Toggle(L("Hide Apple's pop-up"), isOn: $settings.replacesSystemLevels)
                .disabled(!settings.showsLevels)
                .onChange(of: settings.showsLevels && settings.replacesSystemLevels) { _, on in
                    if on { levels.turnOn(asking: true) } else { levels.turnOff() }
                }
            if settings.showsLevels && settings.replacesSystemLevels {
                AccessRow(title: L("Accessibility"), isGranted: levels.isAllowed) {
                    // Asking is what puts Islo on the list in System Settings.
                    levels.turnOn(asking: true)
                    SystemSettings.open(.accessibility)
                }
            }
        } header: {
            Text(L("Volume and brightness"))
        } footer: {
            Footer(L("To hide Apple's pop-up, Islo has to catch the volume and brightness keys, so macOS asks for Accessibility. It ignores every other key."))
        }
        Section(L("Headphones")) {
            Toggle(L("Show when wireless headphones connect"), isOn: $settings.showsHeadphones)
        }
    }
}

private struct MarketSettings: View {
    let markets: MarketStore
    @State private var newTicker = ""
    @State private var newKind = Holding.Kind.stock
    @State private var isAdding = false
    @State private var problem: String?

    var body: some View {
        Section {
            ForEach(markets.holdings) { HoldingRow(holding: $0, markets: markets) }
                .onMove { markets.move(from: $0, to: $1) }
            HStack {
                TextField(L("Symbol"), text: $newTicker, prompt: Text(newKind == .stock ? L("NVDA or PETR4.SA") : "SOL"))
                    .labelsHidden().onSubmit(add)
                Picker(L("Type"), selection: $newKind) {
                    Text(L("Stock")).tag(Holding.Kind.stock)
                    Text(L("Crypto")).tag(Holding.Kind.crypto)
                }
                .labelsHidden().fixedSize()
                Button(L("Add"), action: add).disabled(newTicker.isEmpty || isAdding)
            }
            if let problem { Text(problem).font(.callout).foregroundStyle(.red) }
        } footer: {
            Footer(L("Click a bell to be told when a price is reached. Prices come from Yahoo Finance and Coinbase, are checked about once a minute, and may be delayed."))
        }
        .onAppear { markets.cardAppeared() }
        .onDisappear { markets.cardDisappeared() }
    }

    private func add() {
        isAdding = true
        Task {
            problem = await markets.add(newTicker, kind: newKind)
            if problem == nil { newTicker = "" }
            isAdding = false
        }
    }
}

private struct HoldingRow: View {
    let holding: Holding
    let markets: MarketStore
    @State private var isEditing = false
    @State private var target = 0.0

    var body: some View {
        let quote = markets.quotes[holding.id]
        let alert = markets.alerts[holding.id]
        HStack {
            HoldingLogo(holding: holding, markets: markets, side: 20)
            Text(holding.ticker)
            if let quote { Text(quote.name).foregroundStyle(.secondary).lineLimit(1) }
            Spacer()
            if let alert, let quote {
                Text(Format.price(alert.target, currency: quote.currency)).foregroundStyle(.secondary).monospacedDigit()
            }
            Button(L("Price alert for \(holding.ticker)"), systemImage: alert == nil ? "bell" : "bell.fill") {
                target = alert?.target ?? PriceAlert.suggestion(for: quote?.price ?? 0)
                isEditing = true
            }
            .disabled(quote == nil)
            .popover(isPresented: $isEditing) { editor }
            Button(L("Remove \(holding.ticker)"), systemImage: "minus.circle") { markets.remove(holding) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let quote = markets.quotes[holding.id] {
                Text(L("Tell me when \(holding.ticker) reaches")).font(.headline)
                TextField(L("Price"), value: $target, format: .number.precision(.fractionLength(0...6)))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                Text(L("Now \(Format.price(quote.price, currency: quote.currency))")).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                if markets.alerts[holding.id] != nil {
                    Button(L("Remove")) {
                        markets.removeAlert(holding)
                        isEditing = false
                    }
                }
                Spacer()
                Button(L("Set alert"), action: save).keyboardShortcut(.defaultAction).disabled(target <= 0)
            }
            .buttonStyle(.bordered)
        }
        .padding(16)
        .frame(width: 250)
    }

    private func save() {
        markets.setAlert(holding, at: target)
        isEditing = false
    }
}
