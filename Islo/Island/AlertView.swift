import SwiftUI

struct AlertView: View {
    let alert: IslandAlert
    let model: IslandModel

    private var topRow: CGFloat { model.metrics.style == .notch ? model.metrics.closedSize.height : 0 }

    var body: some View {
        switch alert {
        case .charging, .lowBattery:
            BatteryBar(battery: model.core.battery)
                .padding(.horizontal, 34)
                .frame(width: 400, height: 58)
                .padding(.top, topRow)
        case .timerFinished(let total):
            finished(total).frame(width: 400, height: 76).padding(.top, topRow)
        case .nowPlaying(let title, let artist):
            nowPlaying(title, artist)
        case .meeting(let event):
            meeting(event).frame(width: 430, height: topRow > 0 ? 70 : 78).padding(.top, topRow)
        case .price(let hit):
            price(hit).frame(width: 380, height: topRow > 0 ? 58 : 66).padding(.top, topRow)
        case .focus(let part):
            focus(part).frame(width: 380, height: topRow > 0 ? 58 : 66).padding(.top, topRow)
        case .headphones(let name):
            headphones(name).frame(width: 380, height: topRow > 0 ? 58 : 66).padding(.top, topRow)
        case .volume:
            let audio = model.core.audio
            LevelRow(symbol: audio.isOutputMuted || audio.volume == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                     value: audio.isOutputMuted ? 0 : audio.volume, label: L("Volume"), metrics: model.metrics)
        case .brightness:
            LevelRow(symbol: "sun.max.fill", value: model.core.levels.brightness, label: L("Brightness"), metrics: model.metrics)
        }
    }

    private func lines(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            Text(detail).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Palette.secondary).contentTransition(.interpolate)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    private func meeting(_ event: CalendarEvent) -> some View {
        let minutes = model.core.calendar.minutesUntilSoon
        let isNow = event.start <= .now || minutes == 0
        return HStack(spacing: 12) {
            Capsule().fill(event.tint).frame(width: 4, height: 38)
            lines(event.title, isNow ? L("Starting now") : L("In \(minutes) min, at \(Format.time(event.start))"))
            Spacer(minLength: 8)
            RoundButton(symbol: "xmark", label: L("Dismiss"), diameter: 36) { model.core.hub.dismissAlert() }
            if event.link != nil {
                RoundButton(symbol: "person.crop.square", label: L("Check your camera"), diameter: 36) { model.openMirror() }
                Button { model.join(event) } label: {
                    Label(L("Join"), systemImage: "video.fill")
                        .labelStyle(.tight)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 15)
                        .frame(height: 36)
                        .background(Palette.green, in: .capsule)
                }
                .buttonStyle(IslandButtonStyle())
            }
        }
        .padding(.leading, 26)
        .padding(.trailing, 20)
    }

    private func price(_ hit: PriceHit) -> some View {
        let target = Format.price(hit.alert.target, currency: hit.currency)
        return HStack(spacing: 12) {
            HoldingLogo(holding: hit.holding, markets: model.core.markets, side: 34)
            lines(hit.alert.isAbove ? L("\(hit.holding.ticker) rose to \(target)") : L("\(hit.holding.ticker) fell to \(target)"),
                  model.core.markets.quotes[hit.holding.id].map { L("Now \(Format.price($0.price, currency: $0.currency))") } ?? L("Price alert"))
            Spacer(minLength: 8)
            if let quote = model.core.markets.quotes[hit.holding.id] { ChangeBadge(quote: quote, size: 13) }
        }
        .padding(.leading, 24)
        .padding(.trailing, 26)
    }

    private func focus(_ part: Pomodoro?) -> some View {
        HStack(spacing: 14) {
            Image(systemName: part == nil ? "checkmark.seal.fill" : part?.isBreak == true ? "cup.and.saucer.fill" : "target")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(part?.isBreak == false ? Palette.orange : Palette.green)
                .frame(width: 34)
            if let part {
                lines(part.isBreak ? L("Time for a break") : L("Back to focus"),
                      part.isBreak ? L("\(part.minutes) minutes to rest") : L("\(part.title), \(part.minutes) minutes"))
            } else {
                lines(L("Session complete"), L("Nice work. That was the last round."))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 26)
    }

    private func headphones(_ name: String) -> some View {
        let current = model.core.audio.headphones
        let battery = current?.name == name ? current?.battery : nil
        return HStack(spacing: 14) {
            Image(systemName: Self.symbol(for: name))
                .font(.system(size: 25, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 34)
            lines(name, battery?.case.map { L("Connected, case at \($0)%") } ?? L("Connected"))
            Spacer(minLength: 8)
            if let level = battery?.lowest {
                HStack(spacing: 7) {
                    Text("\(level)%").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                    ZStack {
                        Circle().stroke(.white.opacity(0.18), lineWidth: 3)
                        Circle().trim(from: 0, to: Double(level) / 100)
                            .stroke(style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: 22, height: 22)
                }
                .foregroundStyle(level <= 20 ? Palette.red : Palette.green)
                .transition(.blurReplace)
            }
        }
        .padding(.leading, 24)
        .padding(.trailing, 26)
        .animation(Motion.morph, value: battery)
    }

    private static func symbol(for name: String) -> String {
        let name = name.lowercased()
        if name.contains("airpods max") { return "airpodsmax" }
        if name.contains("airpods pro") { return "airpodspro" }
        if name.contains("airpods") { return "airpods" }
        return "headphones"
    }

    private func finished(_ total: TimeInterval) -> some View {
        HStack(spacing: 14) {
            RingingBell()
            VStack(alignment: .leading, spacing: 1) {
                Text(L("Time's up")).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                Text(L("\(Format.clock(total)) timer")).font(.system(size: 13)).monospacedDigit().foregroundStyle(Palette.secondary)
            }
            Spacer()
            RoundButton(symbol: "arrow.clockwise", label: L("Start again"), diameter: 44) {
                model.core.hub.dismissAlert()
                model.core.timer.start(total)
            }
            RoundButton(symbol: "checkmark", label: L("Done"), tint: .black, fill: Palette.orange, diameter: 44) {
                model.core.hub.dismissAlert()
            }
        }
        .padding(.leading, 26)
        .padding(.trailing, 22)
    }

    private func nowPlaying(_ title: String, _ artist: String) -> some View {
        // MusicHero draws the album art and bars: above the title around a notch, either side of it in a pill.
        let isNotch = model.metrics.style == .notch
        return HStack(spacing: 5) {
            Text(title).foregroundStyle(.white).layoutPriority(1)
            Text(artist).foregroundStyle(Palette.secondary)
        }
        .font(.system(size: 12.5, weight: .medium))
        .lineLimit(1)
        .padding(.horizontal, isNotch ? 26 : 48)
        .frame(width: 330, height: isNotch ? 24 : 38)
        .padding(.top, isNotch ? model.metrics.closedSize.height - 1 : 0)
    }
}

/// Volume or brightness on a single line: the icon and number on one side, the bar on the other.
private struct LevelRow: View {
    let symbol: String
    let value: Double
    let label: String
    let metrics: IslandMetrics

    var body: some View {
        let isNotch = metrics.style == .notch
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: symbol, variableValue: max(value, 0.01))
                    .font(.system(size: 13, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 22)
                Text("\(Int((value * 100).rounded()))")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: value))
            }
            .foregroundStyle(.white)
            .frame(width: isNotch ? 98 : 78)
            if isNotch { Color.clear.frame(width: metrics.compactGap) }
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(.white).frame(width: box.size.width * value)
                }
            }
            .frame(height: 6)
            .padding(.leading, isNotch ? 10 : 0)
            .padding(.trailing, isNotch ? 16 : 20)
            .frame(width: isNotch ? 98 : 182)
        }
        .frame(height: isNotch ? metrics.closedSize.height : 34)
        .animation(.snappy(duration: 0.18), value: value)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }
}

private struct RingingBell: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "bell.fill")
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(Palette.orange)
            .keyframeAnimator(initialValue: 0.0, repeating: !reduceMotion) { bell, angle in
                bell.rotationEffect(.degrees(angle), anchor: .top)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(18, duration: 0.12)
                    SpringKeyframe(-16, duration: 0.14)
                    SpringKeyframe(12, duration: 0.14)
                    SpringKeyframe(-8, duration: 0.14)
                    SpringKeyframe(0, duration: 0.4)
                    LinearKeyframe(0, duration: 0.7)
                }
            }
            .accessibilityHidden(true)
    }
}
