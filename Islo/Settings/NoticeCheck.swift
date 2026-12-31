import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Everything someone should know before Islo may look at their notifications.
/// Changing what these say, or what the feature does, means raising `NoticeConsent.currentVersion`.
enum NoticePoint: CaseIterable {
    case reading, visible, private_, permission

    var symbol: String {
        switch self {
        case .reading: "text.bubble.fill"
        case .visible: "eye.fill"
        case .private_: "lock.fill"
        case .permission: "accessibility"
        }
    }

    var title: String {
        switch self {
        case .reading: L("Islo reads your messages as they arrive")
        case .visible: L("People near your screen can read them too")
        case .private_: L("Nothing is saved or sent")
        case .permission: L("It needs a strong permission from macOS")
        }
    }

    var text: String {
        switch self {
        case .reading: L("It sees the app, who wrote and what they wrote, private messages included. It looks at every notification to find the ones from the apps you choose, and ignores the rest.")
        case .visible: L("They show up big, at the top of your screen. When a Focus is on, or macOS hides a notification, Islo doesn't show it either.")
        case .private_: L("Each one is shown for a few seconds and then forgotten. It never leaves your Mac.")
        case .permission: L("It's called Accessibility. An app that has it can read what's on your screen and press keys for you. Islo uses it only for notifications and, if you turned that on, the volume and brightness keys. The code is public, so anyone can check.")
        }
    }
}

/// The check before notifications can be turned on: read and tick each point, choose the apps, then agree.
struct NoticeCheck: View {
    enum Step { case points, apps, access, done }

    let settings: AppSettings
    let reader: NotificationReader
    let close: () -> Void

    @State private var step = Step.points
    @State private var ticked: Set<NoticePoint> = []
    @State private var apps: [NoticeApp] = []
    @State private var showsText = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            NoticeDemo(app: apps.first ?? NoticeApp.suggestions.first, showsText: showsText).frame(height: 132)
            ZStack(alignment: .top) {
                switch step {
                case .points: points.transition(page)
                case .apps: choices.transition(page)
                case .access: access.transition(page)
                case .done: done.transition(page)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 22)
        }
        .frame(width: 540)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(white: 0.07))
        .environment(\.colorScheme, .dark)
        .animation(Motion.morph, value: step)
        .onChange(of: reader.isAllowed) { _, isAllowed in if isAllowed && step == .access { step = .done } }
        .interactiveDismissDisabled()
        .onExitCommand(perform: close)
    }

    private var page: AnyTransition { reduceMotion ? .opacity : AnyTransition(.blurReplace) }

    // MARK: Pages

    private var points: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(L("Before you turn this on"), L("Tick each point once you've read it."))
            VStack(spacing: 6) {
                ForEach(NoticePoint.allCases, id: \.self) { point in
                    PointRow(point: point, isTicked: ticked.contains(point)) {
                        if ticked.contains(point) { ticked.remove(point) } else { ticked.insert(point) }
                        Haptics.play(.dialTick, strength: settings.haptics)
                    }
                }
            }
            buttons {
                CheckButton(L("Not now"), isMain: false, action: close)
                Spacer()
                Text(L("\(ticked.count) of \(NoticePoint.allCases.count)")).font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(Palette.secondary).contentTransition(.numericText(value: Double(ticked.count)))
                CheckButton(L("Continue"), isMain: true) { step = .apps }.disabled(ticked.count < NoticePoint.allCases.count)
            }
            .animation(Motion.digits, value: ticked)
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(L("Which apps?"), L("Only these will show up. You can change them later."))
            NoticeAppGrid(chosen: $apps)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Show what the message says")).font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                    Text(showsText ? L("Who wrote and what they wrote") : L("Only who wrote")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
                .accessibilityHidden(true)
                Spacer()
                Toggle(L("Show what the message says"), isOn: $showsText).toggleStyle(.switch).labelsHidden().tint(Palette.green)
            }
            .padding(12)
            .background(.white.opacity(0.055), in: .rect(cornerRadius: 14, style: .continuous))
            buttons {
                CheckButton(L("Back"), isMain: false) { step = .points }
                Spacer()
                CheckButton(L("I agree, turn it on"), isMain: true, action: agree).disabled(apps.isEmpty)
            }
        }
    }

    private var access: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(L("One last step, in System Settings"), L("Switch Islo on in the Accessibility list. macOS asks for this, not Islo, so you decide there too."))
            HStack(spacing: 9) {
                ProgressView().controlSize(.small)
                Text(L("Waiting for you to allow it…")).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.secondary)
            }
            buttons {
                // The agreement stays: Islo starts by itself once macOS allows it.
                CheckButton(L("Later"), isMain: false, action: close)
                Spacer()
                CheckButton(L("Open System Settings"), isMain: true) { SystemSettings.open(.accessibility) }
            }
        }
    }

    private var done: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading(L("It's on"), L("The next message from \(apps.map(\.name).formatted(.list(type: .or).locale(Localizer.shared.locale))) shows up in the island. Changed your mind? Turn it off here any time."))
            buttons {
                Spacer()
                CheckButton(L("Done"), isMain: true, action: close)
            }
        }
    }

    private func agree() {
        let consent = NoticeConsent(date: .now, apps: apps, showsText: showsText)
        settings.noticeConsent = consent
        reader.turnOn(with: consent, asking: true)
        step = reader.isAllowed ? .done : .access
    }

    // MARK: Parts

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
            Text(text).font(.system(size: 13)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 12, content: content).padding(.top, 6)
    }
}

/// One thing to know. Clicking anywhere on it ticks it.
private struct PointRow: View {
    let point: NoticePoint
    let isTicked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: point.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(isTicked ? Palette.green : .white.opacity(0.85))
                    .frame(width: 24, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(point.title).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white)
                    Text(point.text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.62)).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                ZStack {
                    Circle().strokeBorder(.white.opacity(isTicked ? 0 : 0.35), lineWidth: 1.5)
                    Circle().fill(Palette.green).scaleEffect(isTicked ? 1 : 0.2).opacity(isTicked ? 1 : 0)
                    Tick().trim(from: 0, to: isTicked ? 1 : 0)
                        .stroke(.black, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                        .frame(width: 10, height: 8)
                }
                .frame(width: 22, height: 22)
            }
            .padding(12)
            .background(.white.opacity(isTicked ? 0.1 : 0.055), in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(Motion.morph, value: isTicked)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isTicked ? .isSelected : [])
    }
}

private nonisolated struct Tick: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.08))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }
    }
}

private struct CheckButton: View {
    let title: String
    let isMain: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, isMain: Bool, action: @escaping () -> Void) { (self.title, self.isMain, self.action) = (title, isMain, action) }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isMain ? .black : .white.opacity(0.8))
                .padding(.horizontal, 18)
                .frame(height: 34)
                .background(isMain ? .white : .white.opacity(0.12), in: .capsule)
                .opacity(isEnabled ? 1 : 0.3)
        }
        .buttonStyle(IslandButtonStyle())
        .animation(Motion.press, value: isEnabled)
    }
}

/// Shows what will happen with a made-up message: the notification arrives, and the island opens with the same words.
private struct NoticeDemo: View {
    let app: NoticeApp?
    let showsText: Bool
    @State private var isOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var notice: AppNotice {
        AppNotice(id: "demo", app: app?.name ?? L("Message"), bundleID: app?.bundleID, title: "Ana", text: showsText ? L("Lunch at one?") : "")
    }

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.98, green: 0.55, blue: 0.3), Color(red: 0.55, green: 0.24, blue: 0.5), Color(red: 0.14, green: 0.16, blue: 0.4)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            island
        }
        .task {
            guard !reduceMotion else { return isOpen = true }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(isOpen ? 3.6 : 1.2))
                guard !Task.isCancelled else { return }
                isOpen.toggle()
            }
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Example of a message in the island"))
    }

    private var island: some View {
        let shape = IslandShape(hangs: true, flare: isOpen ? 10 : 6, radius: isOpen ? 24 : 9)
        return shape.fill(.black)
            .frame(width: isOpen ? 330 : 112, height: isOpen ? 88 : 20)
            .overlay(alignment: .bottom) {
                NoticeRow(notice: notice).frame(width: 330, height: 66)
                    .opacity(isOpen ? 1 : 0)
                    .blur(radius: isOpen ? 0 : 8)
                    // The words leave before the island gets small.
                    .animation(isOpen ? Motion.open.delay(0.08) : .easeOut(duration: 0.12), value: isOpen)
            }
            .clipShape(shape)
            .animation(isOpen ? Motion.open : Motion.close, value: isOpen)
    }
}

// MARK: - Apps

extension NoticeApp {
    private static let known = ["net.whatsapp.WhatsApp", "com.apple.MobileSMS", "ru.keepcoder.Telegram", "org.telegram.desktop", "com.tinyspeck.slackmacgap",
                                "com.hnc.Discord", "com.microsoft.teams2", "com.facebook.archon", "org.whispersystems.signal-desktop", "com.apple.mail",
                                "com.microsoft.Outlook", "com.readdle.SparkDesktop", "notion.id", "com.apple.reminders"]

    /// Apps people get messages in, out of the ones on this Mac.
    static let suggestions: [NoticeApp] = known.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0).flatMap { NoticeApp(app: $0) } }
}

/// App icons to switch on and off, with a button for any other app.
struct NoticeAppGrid: View {
    @Binding var chosen: [NoticeApp]
    @State private var added: [NoticeApp] = []

    var body: some View {
        let apps = (NoticeApp.suggestions + chosen + added).reduce(into: [NoticeApp]()) { if !$0.contains($1) { $0.append($1) } }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 6)], spacing: 8) {
            ForEach(apps) { app in
                let isOn = chosen.contains(app)
                tile(app.name, isOn: isOn) {
                    Image(nsImage: app.url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage()).resizable()
                        .opacity(isOn ? 1 : 0.55).saturation(isOn ? 1 : 0.4)
                } action: {
                    if isOn { chosen.removeAll { $0 == app } } else { chosen.append(app) }
                }
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            tile(L("Other…"), isOn: false) {
                Image(systemName: "plus").font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary)
                    .frame(width: 38, height: 38).background(.primary.opacity(0.08), in: .rect(cornerRadius: 10, style: .continuous))
            } action: { choose() }
        }
        .animation(Motion.press, value: chosen)
    }

    private func tile(_ name: String, isOn: Bool, @ViewBuilder icon: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                icon().frame(width: 44, height: 44)
                    .overlay(alignment: .bottomTrailing) {
                        if isOn {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 16, weight: .bold)).symbolRenderingMode(.palette)
                                .foregroundStyle(.black, Palette.green).offset(x: 3, y: 3).transition(.scale.combined(with: .opacity))
                        }
                    }
                Text(name).font(.system(size: 11, weight: .medium)).lineLimit(1).foregroundStyle(isOn ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(.primary.opacity(isOn ? 0.09 : 0), in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = .applicationDirectory
        panel.prompt = L("Choose")
        guard panel.runModal() == .OK, let app = panel.url.flatMap({ NoticeApp(app: $0) }) else { return }
        added.append(app)
        if !chosen.contains(app) { chosen.append(app) }
    }
}
