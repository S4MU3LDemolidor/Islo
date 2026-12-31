import AppKit
import SwiftUI

/// Every page in order. Drag a row to move its icon, or switch it off to hide it.
struct IconSettings: View {
    let settings: AppSettings
    @State private var dragged: ActivityKind?
    @State private var offset: CGFloat = 0

    private static let row: CGFloat = 34

    var body: some View {
        Section {
            VStack(spacing: 0) {
                ForEach(Array(settings.tabOrder.enumerated()), id: \.element) { index, kind in
                    row(kind, at: index)
                }
            }
            .coordinateSpace(.named("rows"))
        } header: {
            HStack {
                Text(L("Icons"))
                Spacer()
                Button(L("Reset")) { withAnimation(Motion.morph) { settings.resetTabs() } }
                    .controlSize(.small)
                    .disabled(settings.hasDefaultTabs)
            }
        } footer: {
            Footer(L("Drag to change the order. You can also drag the icons in the island itself."))
        }
    }

    private func row(_ kind: ActivityKind, at index: Int) -> some View {
        let isShown = !settings.hiddenTabs.contains(kind)
        let isDragged = dragged == kind
        return HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                Image(systemName: kind.symbol).frame(width: 22).foregroundStyle(isShown ? .primary : .tertiary)
                Text(kind.title).foregroundStyle(isShown ? .primary : .secondary)
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(drag(kind, from: index))
            Toggle(kind.title, isOn: Binding { isShown } set: { settings.setTab(kind, isVisible: $0) })
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                // One icon always stays, so there's something to open.
                .disabled(settings.visibleTabs == [kind])
        }
        .padding(.horizontal, 6)
        .frame(height: Self.row)
        .background(.primary.opacity(isDragged ? 0.08 : 0), in: .rect(cornerRadius: 8, style: .continuous))
        .scaleEffect(isDragged ? 1.015 : 1)
        .offset(y: isDragged ? offset : 0)
        .zIndex(isDragged ? 1 : 0)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: L("Move up")) { settings.moveRow(kind, to: index - 1) }
        .accessibilityAction(named: L("Move down")) { settings.moveRow(kind, to: index + 1) }
    }

    private func drag(_ kind: ActivityKind, from index: Int) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .named("rows"))
            .onChanged { drag in
                if dragged == nil { withAnimation(Motion.press) { dragged = kind } }
                let last = CGFloat(settings.tabOrder.count - 1) * Self.row
                // Measured from where the row was picked up, whatever slot it's in by now.
                let grip = drag.startLocation.y.truncatingRemainder(dividingBy: Self.row)
                let top = min(max(drag.location.y - grip, 0), last)
                let target = Int((top / Self.row).rounded())
                if settings.tabOrder.firstIndex(of: kind) != target {
                    Haptics.play(.dialTick, strength: settings.haptics)
                    withAnimation(Motion.morph) { settings.moveRow(kind, to: target) }
                }
                var direct = Transaction()
                direct.disablesAnimations = true
                withTransaction(direct) { offset = top - CGFloat(target) * Self.row }
            }
            .onEnded { _ in withAnimation(Motion.morph) { (dragged, offset) = (nil, 0) } }
    }
}

struct LanguagePicker: View {
    var body: some View {
        let localizer = Localizer.shared
        Picker(L("Language"), selection: Binding { localizer.choice } set: { localizer.choose($0) }) {
            Text(L("Same as this Mac (\(localizer.systemLanguage.name))")).tag(Language?.none)
            Divider()
            ForEach(Language.allCases, id: \.self) { Text($0.name).tag(Language?.some($0)) }
        }
    }
}

struct TodoSettings: View {
    @Bindable var settings: AppSettings
    let shortcut: ShortcutStatus

    var body: some View {
        Section {
            Toggle(L("Add a to-do from any app"), isOn: $settings.quickAddIsOn)
            LabeledContent(L("Shortcut")) { ShortcutRecorder(settings: settings, status: shortcut) }
                .disabled(!settings.quickAddIsOn)
            if shortcut.isRefused && settings.quickAddIsOn {
                Text(L("macOS didn't accept this shortcut. Try another one.")).font(.callout).foregroundStyle(.red)
            }
        } header: {
            Text(L("Quick add"))
        } footer: {
            Footer(L("Press the shortcut, type what you want to remember, then press Return. Press Esc to close."))
        }
        Section {
            Toggle(L("Show the number of to-dos in the island"), isOn: $settings.keepsTodosVisible)
        }
    }
}

/// Click it, then press the keys you want.
private struct ShortcutRecorder: View {
    let settings: AppSettings
    let status: ShortcutStatus
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            if settings.quickAdd != .optionSpace && !status.isRecording {
                Button(L("Reset")) { settings.quickAdd = .optionSpace }.buttonStyle(.link)
            }
            Button { status.isRecording ? stop() : record() } label: {
                Text(status.isRecording ? L("Press the keys…") : settings.quickAdd.title)
                    .monospacedDigit()
                    .frame(minWidth: 96)
            }
            .help(L("Click, then press the keys you want. Include ⌘, ⌥ or ⌃."))
        }
        .onDisappear(perform: stop)
    }

    private func record() {
        status.isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let isEscape = event.keyCode == 53 && event.modifierFlags.isDisjoint(with: [.command, .option, .control])
            if isEscape {
                stop()
            } else if let combo = HotKey.Combo(keyCode: Int(event.keyCode), flags: event.modifierFlags, characters: event.charactersIgnoringModifiers) {
                settings.quickAdd = combo
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        if status.isRecording { status.isRecording = false }
    }
}
