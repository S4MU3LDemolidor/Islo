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
        case .rain(let minutes):
            rain(minutes).frame(width: 380, height: topRow > 0 ? 58 : 66).padding(.top, topRow)
        case .screenshot(let url):
            screenshot(url).frame(width: 380, height: topRow > 0 ? 58 : 66).padding(.top, topRow)
        case .color(let color):
            picked(color).frame(width: 380, height: topRow > 0 ? 58 : 66).padding(.top, topRow)
        case .fileReady(let file):
            ready(file).frame(width: 430, height: topRow > 0 ? 62 : 70).padding(.top, topRow)
        case .update(let release):
            update(release).frame(width: 430, height: topRow > 0 ? 62 : 70).padding(.top, topRow)
        case .notice(let notice):
            NoticeRow(notice: notice).frame(width: 430, height: (notice.text.isEmpty ? 66 : 76) - (topRow > 0 ? 8 : 0)).padding(.top, topRow)
                .contentShape(.rect)
                .onTapGesture { model.openNotice(notice) }
                .accessibilityAddTraits(.isButton)
        case .volume:
            let audio = model.core.audio
            LevelRow(kind: .volume(isMuted: audio.isOutputMuted), value: audio.isOutputMuted ? 0 : audio.volume, label: L("Volume"), metrics: model.metrics)
        case .brightness:
            LevelRow(kind: .brightness, value: model.core.levels.brightness, label: L("Brightness"), metrics: model.metrics)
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

    private func rain(_ minutes: Int) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "cloud.rain.fill").symbolRenderingMode(.multicolor).font(.system(size: 25, weight: .semibold)).frame(width: 36)
                .symbolEffect(.variableColor.iterative, options: .repeat(3))
            lines(L("Rain in about \(minutes) min"), model.core.weather.place?.name ?? L("Weather"))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 26)
    }

    private func screenshot(_ url: URL) -> some View {
        let shelf = model.core.shelf
        let picture = shelf.items.last { $0.url == url.standardizedFileURL }.flatMap { shelf.thumbnails[$0.id] }
        return HStack(spacing: 14) {
            Group {
                if let picture { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit) } else { Color.white.opacity(0.1) }
            }
            .frame(width: 52, height: 38)
            .clipShape(.rect(cornerRadius: 6, style: .continuous))
            lines(L("Screenshot on the shelf"), L("Open the island to drag it anywhere"))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
    }

    private func picked(_ color: HexColor) -> some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color(color)).frame(width: 38, height: 38)
                .overlay { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.white.opacity(0.25)) }
            lines(model.core.settings.colorStyle.text(for: color), L("Copied, ready to paste"))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 26)
    }

    private func ready(_ file: ReadyFile) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path)).resizable().frame(width: 40, height: 40).accessibilityHidden(true)
            lines(file.count > 1 ? L("\(file.count) files are ready") : file.url.lastPathComponent,
                  file.count > 1 ? file.url.deletingLastPathComponent().lastPathComponent : L("Ready in \(file.url.deletingLastPathComponent().lastPathComponent)"))
            Spacer(minLength: 8)
            RoundButton(symbol: "xmark", label: L("Dismiss"), diameter: 36) { model.core.hub.dismissAlert() }
            if file.count == 1 {
                RoundButton(symbol: "tray.and.arrow.down.fill", label: L("Put it on the shelf"), diameter: 36) {
                    model.core.shelf.add([file.url])
                    model.open(.shelf)
                }
            }
            RoundButton(symbol: "folder.fill", label: L("Show in Finder"), tint: .black, fill: Palette.accent, diameter: 36) {
                model.core.hub.dismissAlert()
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            }
        }
        .padding(.leading, 24)
        .padding(.trailing, 20)
    }

    private func update(_ release: Release) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 42, height: 42).accessibilityHidden(true)
            lines(L("Islo \(release.version) is here"), L("You have \(UpdateChecker.version)"))
            Spacer(minLength: 8)
            RoundButton(symbol: "xmark", label: L("Dismiss"), diameter: 36) { model.core.hub.dismissAlert() }
            RoundButton(symbol: "list.bullet", label: L("See what's new"), diameter: 36) {
                model.core.hub.dismissAlert()
                NSWorkspace.shared.open(release.page)
            }
            Button {
                model.core.hub.dismissAlert()
                NSWorkspace.shared.open(release.download)
            } label: {
                Text(L("Get it"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.black)
                    .padding(.horizontal, 15)
                    .frame(height: 36)
                    .background(Palette.accent, in: .capsule)
            }
            .buttonStyle(IslandButtonStyle())
        }
        .padding(.leading, 22)
        .padding(.trailing, 20)
    }

    private func focus(_ part: Pomodoro?) -> some View {
        HStack(spacing: 14) {
            Image(systemName: part == nil ? "checkmark.seal.fill" : part?.isBreak == true ? "cup.and.saucer.fill" : "target")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(part?.isBreak == false ? Palette.timer : Palette.green)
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
            RoundButton(symbol: "checkmark", label: L("Done"), tint: .black, fill: Palette.timer, diameter: 44) {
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

/// A message from another app: its icon, who it's from and what it says.
struct NoticeRow: View {
    let notice: AppNotice

    var body: some View {
        HStack(spacing: 13) {
            Group {
                if let url = notice.bundleID.flatMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
                } else {
                    Image(systemName: "bubble.left.fill").resizable().aspectRatio(contentMode: .fit).padding(7).foregroundStyle(Palette.accent)
                }
            }
            .frame(width: 42, height: 42)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(notice.title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.white)
                    if notice.app != notice.title { Text(notice.app).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.4)).layoutPriority(-1) }
                }
                .lineLimit(1)
                if !notice.text.isEmpty {
                    Text(notice.text).font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.75)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 22)
        .padding(.trailing, 26)
        .accessibilityElement(children: .combine)
    }
}

private struct RingingBell: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "bell.fill")
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(Palette.timer)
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
