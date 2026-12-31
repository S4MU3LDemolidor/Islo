import SwiftUI

/// The bubble under the island that says what to try.
struct TourHint: View {
    static let size = CGSize(width: 456, height: 66)
    static let gap: CGFloat = 10

    let step: Tour.Step
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tour: Tour { model.core.tour }

    var body: some View {
        let text = text
        HStack(spacing: 13) {
            if step == .files, !tour.isDone, let file = tour.practiceFile {
                PracticeFile(file: file).transition(.scale(scale: 0.5).combined(with: .opacity))
            } else {
                TourBadge(symbol: symbol, isDone: tour.isDone || step == .farewell, progress: tour.progress, moves: step == .open && !tour.isDone)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(text.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(text.detail).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(2)
            }
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(text.title)
            .transition(reduceMotion ? .opacity : .swap)
            if step != .farewell { buttons }
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(.black, in: .rect(cornerRadius: 26, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.09)) }
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .animation(Motion.morph, value: text.title)
        .animation(Motion.morph, value: tour.isDone)
        .accessibilityElement(children: .contain)
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            Button { tour.next() } label: {
                Text(step == .look ? L("Continue") : L("Skip"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(step == .look ? .black : .white.opacity(0.75))
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(step == .look ? .white : .white.opacity(0.12), in: .capsule)
            }
            .opacity(tour.isDone ? 0 : 1)
            .help(step == .look ? L("Continue") : L("Skip this step"))
            Button { tour.stop() } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.45)).frame(width: 26, height: 28)
            }
            .accessibilityLabel(L("End the tour"))
            .help(L("End the tour"))
        }
        .fixedSize()
        .buttonStyle(IslandButtonStyle())
    }

    private var symbol: String {
        switch step {
        case .open: "cursorarrow"
        case .look: tour.visited?.symbol ?? "arrow.left.and.right"
        case .timer: "timer"
        case .todo: "keyboard"
        case .tick: "checklist"
        case .files: "tray.full.fill"
        default: "checkmark"
        }
    }

    private var text: (title: String, detail: String) {
        let settings = model.core.settings
        switch (step, tour.isDone) {
        case (.open, false):
            let isNotch = model.metrics.style == .notch
            return settings.openGesture == .hover
                ? (isNotch ? L("Move the pointer up to the notch") : L("Move the pointer up to the island"), L("That's where Islo lives."))
                : (isNotch ? L("Click the notch") : L("Click the island"), L("That's where Islo lives."))
        case (.open, true): return (L("That's it"), L("It stays open for the tour. Later it closes when you move away."))
        case (.look, _):
            guard let page = tour.visited else { return (L("Look around"), L("Swipe sideways with two fingers, or click the icons.")) }
            return (page.title, page.lesson)
        case (.timer, false):
            return (L("Start a timer"), model.core.timer.prefersPomodoro ? L("Press play to begin a focus session.")
                    : L("Drag the ruler to choose the minutes, then press play."))
        case (.timer, true): return (L("It's counting"), L("The time stays in the island while you work."))
        case (.todo, _) where model.isTyping: return (L("Type something to remember"), L("Then press Return to keep it."))
        case (.todo, _):
            return tour.hasShortcut() ? (L("Press \(settings.quickAdd.title)"), L("It opens your to-dos from any app, ready to type."))
                : (L("Write a to-do"), L("Click the field, type something to remember, then press Return."))
        case (.tick, false): return (L("Now tick it off"), L("Click the to-do when it's done."))
        case (.tick, true): return (L("One less thing"), L("Finished to-dos leave the list by themselves."))
        case (.files, false): return (L("Drag this file into the island"), L("It works with any file on your Mac."))
        case (.files, true): return (L("Kept for later"), L("Drag files out again into any app, or AirDrop them."))
        default: return (L("You're all set"), L("Find this tour again in Islo's menu, at the top of the screen."))
        }
    }
}

private extension ActivityKind {
    var lesson: String {
        switch self {
        case .music: L("What's playing in Spotify or Apple Music, with controls.")
        case .timer: L("A timer, or focus sessions with breaks.")
        case .calendar: L("Your day, and a reminder before each meeting.")
        case .mirror: L("See how you look and sound before a call.")
        case .todo: L("Things to remember, one shortcut away.")
        case .shelf: L("Keep files here while you work, then drag them out.")
        case .clipboard: L("The last things you copied, a color picker, and a switch to keep your Mac awake.")
        case .weather: L("The weather in your city, and a warning before it rains.")
        case .markets: L("Stocks and crypto, with price alerts.")
        case .battery: L("Battery, processor, memory and storage.")
        }
    }
}

/// The step's icon, with the lesson's progress drawn around it.
private struct TourBadge: View {
    let symbol: String
    let isDone: Bool
    let progress: Double
    /// Shows which way to go.
    let moves: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = isDone ? Palette.green : Palette.blue
        ZStack {
            Circle().stroke(.white.opacity(0.14), lineWidth: 2.5)
            Circle().trim(from: 0, to: max(progress, 0.001))
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: isDone ? "checkmark" : symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(isDone ? Palette.green : .white)
                .contentTransition(.symbolEffect(.replace))
                .phaseAnimator(moves && !reduceMotion ? [0.0, 1.0] : [0.0]) { icon, phase in
                    icon.offset(y: moves ? 3 - phase * 7 : 0)
                } animation: { _ in .easeInOut(duration: 0.55) }
        }
        .frame(width: 38, height: 38)
        .animation(Motion.morph, value: progress)
        .animation(Motion.morph, value: isDone)
        .accessibilityHidden(true)
    }
}

// MARK: - Practice file

/// A small sheet of paper you can really drag.
private struct PracticeFile: View {
    let file: URL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        PracticePaper()
            .phaseAnimator(reduceMotion ? [0.0] : [0, 1]) { paper, phase in
                paper.rotationEffect(.degrees(-5 + phase * 5)).offset(y: 2 - phase * 4)
            } animation: { _ in .easeInOut(duration: 0.8) }
            .frame(width: 38, height: 46)
            .overlay { PracticeDrag(file: file) }
            .help(L("Drag this file into the island"))
            .accessibilityHidden(true)
    }
}

struct PracticePaper: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Capsule().fill(Palette.blue).frame(width: 12, height: 3.5)
                    ForEach([20.0, 17, 20, 11], id: \.self) { Capsule().fill(.black.opacity(0.2)).frame(width: $0, height: 2) }
                }
                .padding(6)
            }
            .frame(width: 32, height: 40)
    }
}

private struct PracticeDrag: NSViewRepresentable {
    let file: URL
    func makeNSView(context: Context) -> PracticeDragView { PracticeDragView() }
    func updateNSView(_ view: PracticeDragView, context: Context) { view.file = file }
}

final class PracticeDragView: NSView, NSDraggingSource {
    var file: URL?
    private var press: NSPoint?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { press = event.locationInWindow }
    override func mouseUp(with event: NSEvent) { press = nil }

    override func mouseDragged(with event: NSEvent) {
        guard let press, let file, hypot(event.locationInWindow.x - press.x, event.locationInWindow.y - press.y) > 3 else { return }
        self.press = nil
        let drag = NSDraggingItem(pasteboardWriter: file as NSURL)
        let renderer = ImageRenderer(content: PracticePaper())
        renderer.scale = window?.backingScaleFactor ?? 2
        drag.setDraggingFrame(NSRect(x: bounds.midX - 16, y: bounds.midY - 20, width: 32, height: 40), contents: renderer.nsImage)
        beginDraggingSession(with: [drag], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { [.copy, .link, .generic] }
}
