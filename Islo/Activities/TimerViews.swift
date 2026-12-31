import SwiftUI

/// Digits that roll once a second, exactly when the second changes.
struct CountdownText: View {
    let timer: TimerEngine
    let size: CGFloat
    let color: Color

    var body: some View {
        if case .running(let end, let total) = timer.state {
            TimelineView(.periodic(from: end.addingTimeInterval(-total.rounded(.up)), by: 1)) { context in
                digits(at: context.date)
            }
        } else {
            digits(at: .now)
        }
    }

    private func digits(at date: Date) -> some View {
        let text = Format.clock(timer.remaining(at: date))
        return RollingDigits(text: text, size: size, color: color)
            .fixedSize()
            .accessibilityElement()
            .accessibilityLabel(L("\(text) left"))
    }
}

extension TimerEngine {
    var tint: Color { pomodoro?.isBreak == true ? Palette.green : Palette.orange }
}

struct TimerRing: View {
    let timer: TimerEngine
    let diameter: CGFloat

    var body: some View {
        let width = max(2.2, diameter * 0.14)
        ZStack {
            Circle().inset(by: width / 2).stroke(timer.tint.opacity(0.28), lineWidth: width)
            CountdownStroke(timer: timer, lineWidth: width, color: timer.tint) { box in
                Path { path in
                    path.addArc(center: CGPoint(x: box.midX, y: box.midY), radius: (box.width - width) / 2,
                                startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false)
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}

/// Time left, drawn around the inside of the card. It sweeps in when the card opens.
struct TimerEdge: View {
    let timer: TimerEngine
    let hangs: Bool
    let radius: CGFloat

    var body: some View {
        let edge = IslandEdge(hangs: hangs, radius: radius, inset: 8)
        ZStack {
            edge.stroke(.white.opacity(0.14), style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
            CountdownStroke(timer: timer, lineWidth: 5.5, color: timer.tint, framesPerSecond: 20, sweepsIn: true) { edge.path(in: $0) }
        }
        .accessibilityHidden(true)
    }
}

struct TimerCard: View {
    let timer: TimerEngine
    let settings: AppSettings

    var body: some View {
        ZStack {
            if timer.isActive {
                running.transition(.blurReplace)
            } else {
                setup.transition(.blurReplace)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 12)
        .animation(Motion.morph, value: timer.isActive)
    }

    private var running: some View {
        HStack {
            RoundButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", label: timer.isRunning ? L("Pause") : L("Resume"),
                        diameter: 62) {
                withAnimation(Motion.press) { timer.toggle() }
            }
            Spacer()
            VStack(spacing: -1) {
                Group {
                    if case .running(let end, _) = timer.state {
                        Label(Format.time(end), systemImage: "bell.fill")
                            .labelStyle(.tight)
                    } else {
                        Text(L("Paused"))
                    }
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Palette.secondary)
                CountdownText(timer: timer, size: 46, color: .white)
                Text(timer.pomodoro?.title ?? L("Timer"))
                    .contentTransition(.interpolate)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.secondary)
            }
            Spacer()
            if let part = timer.pomodoro {
                RoundButton(symbol: "forward.end.fill", label: part.isBreak ? L("Skip the break") : L("Skip to the break"), diameter: 44) {
                    timer.advance()
                }
                .padding(.trailing, 4)
            }
            RoundButton(symbol: "xmark", label: timer.pomodoro == nil ? L("Cancel timer") : L("End session"), tint: Palette.red, fill: Palette.red.opacity(0.28),
                        diameter: 62) { timer.cancel() }
        }
        .padding(.horizontal, 36)
    }

    private var setup: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                modeButton(L("Timer"), isPomodoro: false)
                modeButton(L("Focus"), isPomodoro: true)
            }
            .padding(3)
            .background(.white.opacity(0.08), in: .capsule)
            ZStack {
                if timer.prefersPomodoro {
                    focusSetup.transition(.blurReplace)
                } else {
                    timerSetup.transition(.blurReplace)
                }
            }
        }
        .animation(Motion.morph, value: timer.prefersPomodoro)
    }

    private func modeButton(_ title: String, isPomodoro: Bool) -> some View {
        let isSelected = timer.prefersPomodoro == isPomodoro
        return Button { timer.prefersPomodoro = isPomodoro } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.white.opacity(isSelected ? 1 : 0.5))
                .padding(.horizontal, 12)
                .frame(minWidth: 66)
                .frame(height: 22)
                .background(.white.opacity(isSelected ? 0.2 : 0), in: .capsule)
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var focusSetup: some View {
        let plan = settings.pomodoro
        return HStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(plan.focus)").font(.system(size: 40, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                    Text(L("min focus")).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.secondary)
                }
                HStack(spacing: 5) {
                    ForEach(0..<plan.rounds, id: \.self) { round in
                        Capsule().fill(Palette.orange).frame(width: 24, height: 6)
                        Capsule().fill(Palette.green).frame(width: round == plan.rounds - 1 ? 16 : 7, height: 6)
                    }
                }
                Text(plan.rounds == 1 ? L("1 round, then a \(plan.longBreak) min break")
                     : L("\(plan.rounds) rounds, \(plan.shortBreak) min breaks, then \(plan.longBreak) min"))
                    .font(.system(size: 11.5)).foregroundStyle(Palette.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            RoundButton(symbol: "play.fill", label: L("Start focus session"), tint: .black, fill: Palette.orange, diameter: 62) {
                timer.startPomodoro(plan)
            }
        }
        .padding(.leading, 38)
        .padding(.trailing, 34)
    }

    private var timerSetup: some View {
        HStack(spacing: 22) {
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(timer.draftMinutes)")
                        .font(.system(size: 40, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(timer.draftMinutes)))
                        .animation(Motion.digits, value: timer.draftMinutes)
                    Text(L("min"))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Palette.secondary)
                }
                TimerDial(timer: timer)
            }
            RoundButton(symbol: "play.fill", label: L("Start timer"), tint: .black, fill: Palette.orange, diameter: 62) {
                timer.start(TimeInterval(timer.draftMinutes * 60))
            }
        }
        .padding(.leading, 26)
        .padding(.trailing, 34)
    }
}

/// A ruler you drag to choose minutes.
struct TimerDial: View {
    static let spacing: CGFloat = 9

    let timer: TimerEngine
    @State private var dragStart: Int?
    @State private var shown = 5.0

    var body: some View {
        DialTicks(value: shown)
            .frame(height: 38)
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25),
                                       .init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .overlay(alignment: .top) {
                Capsule().fill(Palette.orange).frame(width: 3, height: 24)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { drag in
                        let start = dragStart ?? timer.draftMinutes
                        dragStart = start
                        timer.setDraft(start - Int((drag.translation.width / Self.spacing).rounded()))
                    }
                    .onEnded { _ in dragStart = nil })
            .onAppear { shown = Double(timer.draftMinutes) }
            .onChange(of: timer.draftMinutes) { _, new in
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) { shown = Double(new) }
            }
            .accessibilityElement()
            .accessibilityLabel(L("Timer length"))
            .accessibilityValue(L("\(timer.draftMinutes) minutes"))
            .accessibilityAdjustableAction { timer.nudgeDraft(by: $0 == .increment ? 1 : -1) }
    }
}

private struct DialTicks: View, Animatable {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let reach = Int(size.width / 2 / TimerDial.spacing) + 2
            let center = Int(value.rounded())
            for minute in max(TimerEngine.minuteRange.lowerBound, center - reach)...min(TimerEngine.minuteRange.upperBound, center + reach) {
                let x = size.width / 2 + (Double(minute) - value) * TimerDial.spacing
                let isMajor = minute % 5 == 0
                let tick = CGRect(x: x - 0.75, y: isMajor ? 4 : 8, width: 1.5, height: isMajor ? 16 : 8)
                context.fill(Path(roundedRect: tick, cornerRadius: 0.75), with: .color(.white.opacity(isMajor ? 0.7 : 0.28)))
                if isMajor {
                    context.draw(Text("\(minute)").font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.5)),
                                 at: CGPoint(x: x, y: 32))
                }
            }
        }
    }
}

struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

extension LabelStyle where Self == TightLabelStyle {
    static var tight: TightLabelStyle { TightLabelStyle() }
}
