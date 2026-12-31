import SwiftUI

struct IslandView: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hangs: Bool { model.metrics.style == .notch }

    private var movement: Animation {
        if reduceMotion { return Motion.reduced }
        switch model.face {
        case .open, .tour: return Motion.open
        case .alert: return Motion.morph
        case .idle, .compact: return Motion.close
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            if let bubble = model.bubble {
                BubbleView(kind: bubble, diameter: model.bubbleDiameter, core: model.core)
                    .onTapGesture { model.open(bubble) }
                    .offset(x: model.layout.size.width / 2 + IslandModel.bubbleGap + model.bubbleDiameter / 2,
                            y: (model.metrics.closedSize.height - model.bubbleDiameter) / 2)
                    .transition(reduceMotion ? .opacity : .split)
                    .id(bubble)
            }
            island
            if let step = model.tourHint {
                TourHint(step: step, model: model)
                    .offset(y: model.layout.size.height + TourHint.gap)
                    .transition(reduceMotion ? .opacity : .drop)
            }
        }
        .padding(.top, model.metrics.topInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(movement, value: model.layoutKey)
        .environment(\.colorScheme, .dark)
    }

    private var island: some View {
        let layout = model.layout
        let shape = IslandShape(hangs: hangs, flare: layout.flare, radius: layout.radius)

        return ZStack(alignment: .top) {
            shape.fill(.black)
                .shadow(color: .black.opacity(model.face.isLarge ? 0.45 : 0), radius: 18, y: 8)

            if isTall {
                ThemeBackdrop(theme: theme).clipShape(shape).transition(.opacity.animation(.easeOut(duration: 0.25)))
            }

            content
                .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
                .drawnByHand(theme.isDrawn)
                .overlay { MusicHero(model: model) }
                .clipShape(shape)

            // The timer already draws a line there.
            if theme.isDrawn, model.isOpen, !(model.tab == .timer && model.core.timer.isActive) {
                InkOutline(hangs: hangs, radius: layout.radius).transition(.opacity.animation(.easeOut(duration: 0.3).delay(0.1)))
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        .contentShape(shape)
        .onTapGesture {
            if !model.isOpen, model.core.tour.card(on: model) == nil, model.core.hub.alert?.waitsForAnswer != true { model.open() }
        }
    }

    private var theme: Theme { ThemeStore.shared.theme }

    /// Tall enough to show more than the strip beside the camera, which stays black.
    private var isTall: Bool {
        switch model.face {
        case .open, .tour: true
        case .alert: model.layout.size.height > model.metrics.closedSize.height + 40
        case .idle, .compact: false
        }
    }

    @ViewBuilder
    private var content: some View {
        let transition = AnyTransition.island(reduceMotion: reduceMotion)
        switch model.face {
        case .idle:
            Color.clear.accessibilityLabel("Islo")
        case .compact(let kind):
            CompactView(kind: kind, model: model)
                .id(kind)
                .transition(transition)
        case .alert(let alert):
            AlertView(alert: alert, model: model)
                .id(alert)
                .transition(transition)
        case .open:
            OpenView(model: model)
                .transition(transition)
        case .tour(let step):
            TourCard(step: step, model: model)
                .id(step)
                .transition(transition)
        }
    }
}

private extension IslandModel.Face {
    var isLarge: Bool {
        switch self {
        case .open, .tour: true
        default: false
        }
    }
}

// MARK: - Compact

struct CompactView: View {
    let kind: ActivityKind
    let model: IslandModel

    var body: some View {
        let ear = model.earWidth(kind)
        HStack(spacing: 0) {
            leading.frame(width: ear)
            Color.clear.frame(width: model.metrics.compactGap)
            trailing.frame(width: ear)
        }
        .frame(height: model.metrics.closedSize.height)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var leading: some View {
        switch kind {
        case .timer: TimerRing(timer: model.core.timer, diameter: 18)
        case .battery: ChargingBolt(battery: model.core.battery, size: 15)
        case .calendar: MeetingIcon(calendar: model.core.calendar, size: 13)
        case .mirror: CallMicrophone(audio: model.core.audio, size: 14)
        case .todo, .shelf, .weather: Image(systemName: kind.symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.accent)
        case .clipboard: Image(systemName: "cup.and.saucer.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.accent)
        case .music: Color.clear // Drawn by MusicHero, which carries it into the open card.
        case .markets: PinnedMarketLabel(markets: model.core.markets)
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch kind {
        case .timer:
            CountdownText(timer: model.core.timer, size: 13, color: model.core.timer.tint)
        case .battery:
            BatteryNumber(battery: model.core.battery)
                .font(.system(size: 13, weight: .semibold))
        case .calendar: MeetingCountdown(calendar: model.core.calendar)
        case .mirror: CallLength(audio: model.core.audio)
        case .todo: count(model.core.todos.openCount)
        case .shelf: count(model.core.shelf.items.count)
        case .clipboard: AwakeCountdown(awake: model.core.awake, size: 13).foregroundStyle(.white)
        case .weather: Color.clear // Never runs by itself.
        case .music: Color.clear
        case .markets: PinnedMarketChange(markets: model.core.markets)
        }
    }

    private func count(_ number: Int) -> some View {
        Text("\(number)").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
            .contentTransition(.numericText(value: Double(number)))
            .animation(Motion.digits, value: number)
    }
}

/// The small circle beside the island when a second activity is running.
struct BubbleView: View {
    let kind: ActivityKind
    let diameter: CGFloat
    let core: AppCore

    var body: some View {
        Circle().fill(.black)
            .overlay {
                switch kind {
                case .timer: TimerRing(timer: core.timer, diameter: diameter * 0.56)
                case .battery: BatteryRing(battery: core.battery, diameter: diameter * 0.66)
                case .calendar: MeetingIcon(calendar: core.calendar, size: diameter * 0.4)
                case .mirror: CallMicrophone(audio: core.audio, size: diameter * 0.44)
                case .todo, .shelf, .weather: Image(systemName: kind.symbol).font(.system(size: diameter * 0.4, weight: .semibold)).foregroundStyle(Palette.accent)
                case .clipboard: Image(systemName: "cup.and.saucer.fill").font(.system(size: diameter * 0.4, weight: .semibold)).foregroundStyle(Palette.accent)
                case .music: ArtworkView(music: core.music, side: diameter * 0.64, isRound: true)
                case .markets: MarketTrendIcon(markets: core.markets, size: diameter * 0.44)
                }
            }
            .frame(width: diameter, height: diameter)
            .contentShape(.circle)
            .accessibilityLabel(kind.title)
    }
}

// MARK: - Open

struct OpenView: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            TabStrip(model: model)
            ZStack(alignment: .top) {
                card
                    .id(model.tab)
                    .transition(.page(forward: model.movesForward, reduceMotion: reduceMotion))
            }
            .frame(height: model.bodyHeight(model.tab), alignment: .top)
        }
        .frame(width: model.openWidth)
        .background(alignment: .top) {
            if model.tab == .timer && model.core.timer.isActive {
                TimerEdge(timer: model.core.timer, hangs: model.metrics.style == .notch, radius: model.layout.radius)
                    .frame(width: model.openWidth, height: model.metrics.stripHeight + model.bodyHeight(.timer))
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var card: some View {
        switch model.tab {
        case .music: MusicCard(model: model)
        case .timer: TimerCard(timer: model.core.timer, settings: model.core.settings)
        case .calendar: CalendarCard(calendar: model.core.calendar) { model.join($0) }
        case .mirror: MirrorCard(camera: model.core.camera, audio: model.core.audio, calendar: model.core.calendar) { model.join($0) }
        case .todo: TodoCard(model: model)
        case .shelf: ShelfCard(shelf: model.core.shelf)
        case .clipboard: ClipboardCard(model: model)
        case .weather: WeatherCard(model: model)
        case .markets: MarketCard(markets: model.core.markets)
        case .battery:
            MacCard(style: model.macStyle, battery: model.core.battery, system: model.core.system) { model.toggleMacDetails() }
        }
    }
}
