import AppKit
import SwiftUI

struct ThemeSettings: View {
    let settings: AppSettings

    var body: some View {
        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                ForEach(Theme.allCases, id: \.self) { choice($0) }
            }
            .padding(.vertical, 6)
        } footer: {
            Footer(L("The closed island stays black, so it blends in with the notch. Ink is drawn by hand."))
        }
    }

    private func choice(_ theme: Theme) -> some View {
        let isSelected = settings.theme == theme
        return Button { settings.theme = theme } label: {
            VStack(spacing: 7) {
                ThemeSample(theme: theme)
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 2.5)
                    }
                Text(theme.title).fontWeight(isSelected ? .semibold : .regular)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(Motion.press, value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(theme.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A small open island in a theme's colors.
private struct ThemeSample: View {
    let theme: Theme

    var body: some View {
        ZStack {
            Color.black
            ThemeBackdrop(theme: theme)
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(theme.accent).frame(width: 26, height: 26)
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill(.white.opacity(0.9)).frame(width: 46, height: 5)
                        Capsule().fill(.white.opacity(0.4)).frame(width: 30, height: 4)
                    }
                }
                Capsule().fill(.white.opacity(0.2)).frame(height: 5)
                    .overlay(alignment: .leading) { Capsule().fill(theme.accent).frame(width: 42) }
            }
            .padding(.horizontal, 17)
            .drawnByHand(theme.isDrawn)
            if theme.isDrawn { WobblyEdge(edge: IslandEdge(hangs: false, radius: 14, inset: 6), take: 1).fill(Theme.paper.opacity(0.92)) }
        }
        .frame(height: 78)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
    }
}

struct ClipboardSettings: View {
    @Bindable var settings: AppSettings
    let clipboard: ClipboardStore

    var body: some View {
        Section {
            Toggle(L("Keep the last things I copy"), isOn: $settings.keepsClipboard)
            if clipboard.isBlocked && settings.keepsClipboard {
                LabeledContent(L("macOS isn't letting Islo see what you copy.")) {
                    Button(L("Allow in System Settings")) { SystemSettings.open(.pasteboard) }
                }
            }
            if !clipboard.clips.isEmpty { Button(L("Forget everything you copied")) { clipboard.clear() } }
        } header: {
            Text(L("Clipboard"))
        } footer: {
            Footer(L("Up to \(ClipboardStore.limit) things, kept only in Islo's memory: nothing is saved or sent, and quitting Islo forgets them. What password managers copy is skipped."))
        }
        Section {
            Picker(L("Copy colors as"), selection: $settings.colorStyle) {
                ForEach(ColorStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text(L("Color picker"))
        } footer: {
            Footer(L("Pick a color from the clipboard page or from Islo's menu, then paste it anywhere."))
        }
    }
}

struct FileSettings: View {
    @Bindable var settings: AppSettings
    let files: FileNews

    var body: some View {
        Section {
            Toggle(L("Put new screenshots on the shelf"), isOn: $settings.shelvesScreenshots)
            if files.isScreenshotFolderClosed {
                LabeledContent(L("Islo can't open \(FileNews.screenshotFolder.lastPathComponent)")) { fix }
            }
            Toggle(L("Show the number of files in the island"), isOn: $settings.keepsShelfVisible)
        } header: {
            Text(L("File shelf"))
        } footer: {
            Footer(L("A screenshot arrives when its small preview in the corner goes away. Files on the shelf stay in their own folders."))
        }
        Section {
            ForEach(files.folders, id: \.self) { folder in
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path)).resizable().frame(width: 20, height: 20)
                    Text(FileManager.default.displayName(atPath: folder.path)).help(folder.path)
                    Spacer()
                    if files.closed.contains(folder) {
                        Text(L("Islo can't open it")).foregroundStyle(.secondary)
                        fix
                    }
                    Button(L("Stop watching \(folder.lastPathComponent)"), systemImage: "minus.circle") { files.remove(folder) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            Button(L("Choose a Folder…"), action: choose)
        } header: {
            Text(L("Tell me when a file is ready"))
        } footer: {
            Footer(L("Choose where your downloads or renders go. Islo tells you once a file is complete and no app is writing to it."))
        }
    }

    private var fix: some View {
        HStack {
            Button(L("Allow in System Settings")) { SystemSettings.open(.files) }
            Button(L("Try Again")) { files.retry() }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.allowsMultipleSelection) = (false, true, true)
        panel.directoryURL = .downloadsDirectory
        panel.prompt = L("Watch")
        if panel.runModal() == .OK { panel.urls.forEach(files.add) }
    }
}

struct WeatherSettings: View {
    @Bindable var settings: AppSettings
    let weather: WeatherStore
    @State private var search = ""
    @State private var results: [Place] = []
    @State private var note: String?

    var body: some View {
        Section {
            if let place = weather.place {
                LabeledContent {
                    Button(L("Remove")) { weather.choose(nil) }
                } label: {
                    Text(place.name)
                    Text(place.detail)
                }
            }
            TextField(L("City"), text: $search, prompt: Text(L("Search for a city")))
            ForEach(results) { place in
                Button {
                    weather.choose(place)
                    (search, results, note) = ("", [], nil)
                } label: {
                    HStack(spacing: 6) {
                        Text(place.name)
                        Text(place.detail).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "plus.circle").foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
        } footer: {
            // Open-Meteo asks for its name to be shown.
            Text(.init(L("Weather by [Open-Meteo](https://open-meteo.com), updated every 15 minutes. It only gets the city you choose, so Islo never asks where you are."))).foregroundStyle(.secondary)
        }
        .task(id: search) { await find() }
        Section {
            Toggle(L("Warn me before it rains"), isOn: $settings.warnsOfRain).disabled(weather.place == nil)
            Picker(L("Temperature"), selection: $settings.degrees) {
                Text("°C").tag(Degrees.celsius)
                Text("°F").tag(Degrees.fahrenheit)
            }
            .pickerStyle(.segmented)
        }
    }

    private func find() async {
        let name = search.trimmingCharacters(in: .whitespaces)
        guard name.count > 1 else { return (results, note) = ([], nil) }
        // Waits for a pause in the typing.
        try? await Task.sleep(for: .seconds(0.35))
        guard !Task.isCancelled else { return }
        let language = String(Localizer.shared.language.rawValue.prefix(2))
        do {
            let found = try await WeatherAPI.places(named: name, language: language)
            guard !Task.isCancelled else { return }
            (results, note) = (found, found.isEmpty ? L("No city with that name") : nil)
        } catch {
            if !Task.isCancelled { (results, note) = ([], L("Couldn't search. Check your connection.")) }
        }
    }
}

struct NoticeSettings: View {
    @Bindable var settings: AppSettings
    let reader: NotificationReader
    @State private var isChecking = false

    var body: some View {
        Section {
            Toggle(L("Show notifications from other apps"), isOn: Binding { settings.noticeConsent != nil } set: { on in
                if on { isChecking = true } else { settings.noticeConsent = nil }
            })
            if settings.noticeConsent != nil {
                if reader.isAllowed {
                    LabeledContent(L("Last one shown")) {
                        Text(reader.lastSeen.map { Format.updated($0) } ?? L("None yet")).foregroundStyle(.secondary)
                    }
                } else {
                    LabeledContent(L("Accessibility")) {
                        Button(L("Allow in System Settings")) {
                            reader.turnOn(with: settings.noticeConsent, asking: true)
                            SystemSettings.open(.accessibility)
                        }
                    }
                }
            }
        } footer: {
            Footer(settings.noticeConsent == nil
                ? L("WhatsApp, Messages, Slack and others, in the island. Off until you've read what it does and agreed to each point.")
                : L("macOS keeps showing its own banners too. Islo reads them from there, so leave them on for these apps."))
        }
        .sheet(isPresented: $isChecking) { NoticeCheck(settings: settings, reader: reader) { isChecking = false } }

        if let consent = settings.noticeConsent {
            Section(L("Apps")) {
                NoticeAppGrid(chosen: Binding { consent.apps } set: { apps in
                    // One app always stays. To have none, turn it off.
                    if !apps.isEmpty { settings.noticeConsent?.apps = apps }
                })
                Toggle(L("Show what the message says"), isOn: Binding { consent.showsText } set: { settings.noticeConsent?.showsText = $0 })
            }
            Section {
                DisclosureGroup(L("What you agreed to on \(consent.date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: Localizer.shared.locale)))")) {
                    ForEach(NoticePoint.allCases, id: \.self) { point in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(point.title).fontWeight(.medium)
                            Text(point.text).font(.callout).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            } footer: {
                Footer(L("Turning this off takes your agreement back at once. To remove the permission too, open Accessibility in System Settings."))
            }
        }
    }
}
