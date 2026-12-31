import AppKit
import SwiftUI

/// The last things copied, a color picker, and a switch that keeps the Mac awake.
struct ClipboardCard: View {
    let model: IslandModel
    @State private var choosesLength = false

    static let height: CGFloat = 154

    private var store: ClipboardStore { model.core.clipboard }
    private var settings: AppSettings { model.core.settings }

    var body: some View {
        VStack(spacing: 8) {
            Group {
                if store.isBlocked && settings.keepsClipboard {
                    message(L("macOS isn't letting Islo see what you copy."), button: L("Allow in System Settings")) { SystemSettings.open(.pasteboard) }
                } else if !store.clips.isEmpty {
                    clips
                } else if settings.keepsClipboard {
                    message(L("Copy something and it appears here"))
                } else {
                    message(L("Keep the last things you copy? Passwords are skipped, nothing leaves your Mac, and it's all forgotten when you quit Islo."),
                            button: L("Turn On")) { settings.keepsClipboard = true }
                }
            }
            .frame(height: 92)
            tools.padding(.horizontal, 20)
        }
        .padding(.top, 6)
        .animation(Motion.morph, value: store.clips)
        .animation(Motion.morph, value: settings.keepsClipboard)
        .animation(Motion.morph, value: choosesLength)
    }

    private var clips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 7) {
                ForEach(store.clips) { clip in
                    ClipTile(clip: clip, store: store)
                        .transition(.asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity), removal: .opacity))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.never)
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18)
            }
        }
        .transition(.opacity)
    }

    private func message(_ text: String, button: String? = nil, action: @escaping () -> Void = {}) -> some View {
        VStack(spacing: 9) {
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let button { PillButton(button, tint: Palette.accent, action: action) }
        }
        .padding(.horizontal, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.blurReplace)
    }

    // MARK: Tools

    private var tools: some View {
        let awake = model.core.awake
        return HStack(spacing: 7) {
            if choosesLength {
                ForEach(KeepAwake.Length.allCases, id: \.self) { length in
                    ToolButton(title: length.title) {
                        awake.turnOn(for: length.minutes)
                        choosesLength = false
                    }
                }
                ToolButton(symbol: "xmark", label: L("Cancel")) { choosesLength = false }
            } else {
                ToolButton(symbol: "eyedropper.halffull", title: L("Pick a color")) { model.pickColor() }
                ToolButton(symbol: awake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer", title: awake.isOn ? L("Awake") : L("Keep awake"), isOn: awake.isOn,
                           label: awake.isOn ? L("Let this Mac sleep again") : L("Keep this Mac awake")) {
                    if awake.isOn { awake.turnOff() } else { choosesLength = true }
                } detail: {
                    if awake.isOn { AwakeCountdown(awake: awake, size: 12) }
                }
                if !store.clips.isEmpty { ToolButton(symbol: "trash", label: L("Forget everything you copied")) { store.clear() } }
            }
        }
        .frame(height: 32)
    }
}

extension KeepAwake.Length {
    var title: String {
        switch self {
        case .halfHour: L("30 min")
        case .hour: L("1 hour")
        case .twoHours: L("2 hours")
        case .always: L("Until I stop")
        }
    }
}

/// How long the Mac stays awake, or an endless sign.
struct AwakeCountdown: View {
    let awake: KeepAwake
    let size: CGFloat

    var body: some View {
        Group {
            if let end = awake.end {
                // Changes exactly when a minute is over.
                TimelineView(.periodic(from: end.addingTimeInterval(-86_400), by: 60)) { context in
                    let minutes = max(1, (end.timeIntervalSince(context.date) / 60).rounded())
                    Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow).locale(Localizer.shared.locale))).monospacedDigit()
                }
            } else {
                Image(systemName: "infinity")
            }
        }
        .font(.system(size: size, weight: .semibold))
        .lineLimit(1)
        .fixedSize()
    }
}

private struct ToolButton<Detail: View>: View {
    var symbol: String?
    var title: String?
    var isOn = false
    var label: String?
    let action: () -> Void
    @ViewBuilder let detail: Detail

    init(symbol: String? = nil, title: String? = nil, isOn: Bool = false, label: String? = nil, action: @escaping () -> Void, @ViewBuilder detail: () -> Detail) {
        (self.symbol, self.title, self.isOn, self.label, self.action, self.detail) = (symbol, title, isOn, label, action, detail())
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).contentTransition(.symbolEffect(.replace)) }
                if let title { Text(title).lineLimit(1).minimumScaleFactor(0.75) }
                detail
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isOn ? .black : .white.opacity(0.92))
            .padding(.horizontal, 10)
            .frame(maxWidth: title == nil ? 38 : .infinity, maxHeight: .infinity)
            .background(isOn ? Palette.accent : .white.opacity(0.11), in: .capsule)
        }
        .buttonStyle(ToolButtonStyle())
        .help(label ?? title ?? "")
        .accessibilityLabel(label ?? title ?? "")
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }
}

private extension ToolButton where Detail == EmptyView {
    init(symbol: String? = nil, title: String? = nil, isOn: Bool = false, label: String? = nil, action: @escaping () -> Void) {
        self.init(symbol: symbol, title: title, isOn: isOn, label: label, action: action) { EmptyView() }
    }
}

/// Wide buttons only shrink a little.
private struct ToolButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

// MARK: - Clips

private struct ClipTile: View {
    let clip: Clip
    let store: ClipboardStore
    @State private var isHovered = false

    var body: some View {
        let isReused = store.reused == clip.id
        content
            .frame(width: 104, height: 80)
            .background(.white.opacity(isHovered ? 0.14 : 0.09))
            .overlay {
                if isReused {
                    VStack(spacing: 3) {
                        Image(systemName: "checkmark").font(.system(size: 17, weight: .bold))
                        Text(L("Copied")).font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.74))
                    .transition(.opacity)
                }
            }
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if isHovered && !isReused {
                    Button { store.remove(clip) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.black, .white)
                    }
                    .buttonStyle(IslandButtonStyle())
                    .padding(4)
                    .accessibilityLabel(L("Forget this"))
                    .help(L("Forget this"))
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .scaleEffect(isHovered ? 1.03 : 1)
            .contentShape(.rect)
            .onTapGesture { store.use(clip) }
            .onHover { isHovered = $0 }
            .animation(Motion.press, value: isHovered)
            .animation(Motion.morph, value: isReused)
            .help(L("Click to copy it again"))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { store.use(clip) }
            .accessibilityAction(named: L("Forget this")) { store.remove(clip) }
    }

    @ViewBuilder
    private var content: some View {
        switch clip.preview {
        case .text(let text):
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(5)
                .multilineTextAlignment(.leading)
                .padding(9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .link(let url):
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: "link").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.action)
                Spacer(minLength: 0)
                Text(url.host()?.replacing(/^www\./, with: "") ?? "").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                Text(url.path().count > 1 ? url.path() : url.absoluteString).font(.system(size: 9.5, weight: .medium)).foregroundStyle(Palette.secondary)
            }
            .lineLimit(1)
            .padding(9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .color(let color):
            Color(color).overlay(alignment: .bottomLeading) {
                Text(color.hex)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(color.isLight ? .black.opacity(0.75) : .white)
                    .padding(9)
            }
        case .image(let image):
            Color.clear.overlay { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
                .accessibilityLabel(L("Picture"))
        case .files(let files):
            VStack(spacing: 4) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: files[0].path)).resizable().frame(width: 34, height: 34)
                Text(files.count > 1 ? L("\(files.count) files") : files[0].lastPathComponent)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 8)
        }
    }
}

extension Color {
    init(_ color: HexColor) { self.init(.sRGB, red: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255) }
}

nonisolated extension HexColor {
    /// Dark words are easier to read on it than light ones.
    var isLight: Bool { 0.299 * Double(red) + 0.587 * Double(green) + 0.114 * Double(blue) > 150 }
}
