import SwiftUI

extension Quote {
    var tint: Color { isUp ? Palette.green : Palette.red }
}

struct HoldingLogo: View {
    let holding: Holding
    let markets: MarketStore
    let side: CGFloat

    var body: some View {
        Group {
            if let logo = markets.logos[holding.id] {
                Image(nsImage: logo).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Text(holding.ticker.prefix(1))
                    .font(.system(size: side * 0.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: side, height: side)
                    .background(.white.opacity(0.18))
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: side * 0.24, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct ChangeBadge: View {
    let quote: Quote
    var size: CGFloat = 12

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: quote.isUp ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                .font(.system(size: size, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
            Text(Format.percent(quote.changePercent))
                .font(.system(size: size, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: quote.changePercent))
        }
        .foregroundStyle(quote.tint)
        .lineLimit(1)
        .fixedSize()
        .animation(Motion.digits, value: quote.price)
        .accessibilityElement()
        .accessibilityLabel(quote.isUp ? L("Up \(Format.percent(quote.changePercent))") : L("Down \(Format.percent(quote.changePercent))"))
    }
}

// MARK: Closed island

struct PinnedMarketLabel: View {
    let markets: MarketStore

    var body: some View {
        if let holding = markets.pinned {
            HStack(spacing: 5) {
                HoldingLogo(holding: holding, markets: markets, side: 18)
                Text(holding.ticker.replacingOccurrences(of: ".SA", with: ""))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 6)
        }
    }
}

struct PinnedMarketChange: View {
    let markets: MarketStore

    var body: some View {
        if let id = markets.pinnedID, let quote = markets.quotes[id] {
            ChangeBadge(quote: quote, size: 11.5)
        }
    }
}

struct MarketTrendIcon: View {
    let markets: MarketStore
    let size: CGFloat

    var body: some View {
        let quote = markets.pinnedID.flatMap { markets.quotes[$0] }
        Image(systemName: quote?.isUp == false ? "arrow.down.right" : "arrow.up.right")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(quote?.tint ?? Palette.secondary)
    }
}

// MARK: Card

struct MarketCard: View {
    let markets: MarketStore
    /// The price being chosen for a new alert.
    @State private var draft: Double?

    var body: some View {
        VStack(spacing: 0) {
            if let holding = markets.selected {
                detail(holding)
                ZStack {
                    if let draft, let quote = markets.quotes[holding.id] {
                        alertEditor(holding, quote, target: draft).transition(.blurReplace)
                    } else {
                        chips.transition(.blurReplace)
                    }
                }
                .frame(height: 28)
                .padding(.top, 6)
                .animation(Motion.morph, value: draft == nil)
                .onChange(of: holding.id) { draft = nil }
            } else {
                VStack(spacing: 4) {
                    Text(L("No symbols yet")).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    Text(L("Add stocks or crypto in Settings.")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
                .padding(.top, 44)
            }
        }
        .padding(.top, 8)
        .onAppear { markets.cardAppeared() }
        .onDisappear { markets.cardDisappeared() }
    }

    private func alertEditor(_ holding: Holding, _ quote: Quote, target: Double) -> some View {
        let step = PriceAlert.step(for: quote.price)
        let distance = (target - quote.price) / quote.price * 100
        return HStack(spacing: 7) {
            stepButton("minus", L("Lower")) { draft = max(step, target - step) }
            VStack(spacing: -1) {
                Text(Format.price(target, currency: quote.currency))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text("\(distance >= 0 ? "+" : "-")\(Format.percent(distance))")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Palette.yellow)
            }
            .monospacedDigit()
            .frame(minWidth: 84)
            stepButton("plus", L("Higher")) { draft = target + step }
            Spacer(minLength: 6)
            smallButton(markets.alerts[holding.id] == nil ? L("Cancel") : L("Remove"), fill: .white.opacity(0.14), text: .white) {
                markets.removeAlert(holding)
                draft = nil
            }
            smallButton(L("Set alert"), fill: Palette.yellow, text: .black) {
                markets.setAlert(holding, at: target)
                draft = nil
            }
        }
        .padding(.horizontal, 26)
    }

    private func stepButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                .frame(width: 34, height: 26)
                .background(.white.opacity(0.14), in: .capsule)
        }
        .buttonStyle(IslandButtonStyle())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }

    private func smallButton(_ title: String, fill: Color, text: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(text)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(fill, in: .capsule)
        }
        .buttonStyle(IslandButtonStyle())
    }

    private func detail(_ holding: Holding) -> some View {
        let quote = markets.quotes[holding.id]
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                HoldingLogo(holding: holding, markets: markets, side: 32)
                VStack(alignment: .leading, spacing: 0) {
                    Text(holding.ticker).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.secondary)
                    Text(quote?.name ?? " ").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 0) {
                    if let quote {
                        Text(Format.price(quote.price, currency: quote.currency))
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                            .contentTransition(.numericText(value: quote.price))
                            .animation(Motion.digits, value: quote.price)
                        HStack(spacing: 6) {
                            Text((quote.isUp ? "+" : "-") + Format.price(abs(quote.change), currency: quote.currency))
                                .font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(quote.tint)
                            ChangeBadge(quote: quote)
                        }
                    }
                }
                .fixedSize()
            }
            .frame(height: 42, alignment: .top)

            ZStack {
                if let quote {
                    Sparkline(quote: quote, target: draft ?? markets.alerts[holding.id]?.target).id(holding.id).transition(.opacity)
                } else if markets.failed.contains(holding.id) {
                    Text(L("Couldn't load the price. Trying again soon."))
                        .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .padding(.top, 4)
            .animation(Motion.morph, value: holding.id)
        }
        .padding(.horizontal, 26)
    }

    private var chips: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    ForEach(markets.holdings) { holding in
                        let isSelected = markets.selected == holding
                        Button { withAnimation(Motion.morph) { markets.selectedID = holding.id } } label: {
                            Text(holding.ticker)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(isSelected ? 1 : 0.55))
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(.white.opacity(isSelected ? 0.2 : 0.08), in: .capsule)
                        }
                        .buttonStyle(IslandButtonStyle())
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.never)

            if let holding = markets.selected {
                let isPinned = markets.pinnedID == holding.id
                if let quote = markets.quotes[holding.id] {
                    TimelineView(.periodic(from: .now, by: 20)) { context in
                        Text(Format.updated(quote.fetchedAt, now: context.date))
                            .font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.4)).fixedSize()
                    }
                }
                if let quote = markets.quotes[holding.id] {
                    let alert = markets.alerts[holding.id]
                    Button { draft = alert?.target ?? PriceAlert.suggestion(for: quote.price) } label: {
                        Image(systemName: alert == nil ? "bell" : "bell.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(alert == nil ? .white : .black)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 26, height: 24)
                            .background(alert == nil ? .white.opacity(0.12) : Palette.yellow, in: .capsule)
                    }
                    .buttonStyle(IslandButtonStyle())
                    .accessibilityLabel(alert == nil ? L("Add a price alert for \(holding.ticker)") : L("Change the price alert for \(holding.ticker)"))
                    .help(alert.map { L("Alert at \(Format.price($0.target, currency: quote.currency))") } ?? L("Tell me when it reaches a price"))
                }
                Button { markets.togglePin(holding) } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isPinned ? .black : .white)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 26, height: 24)
                        .background(isPinned ? Color.white : .white.opacity(0.12), in: .capsule)
                }
                .buttonStyle(IslandButtonStyle())
                .accessibilityLabel(isPinned ? L("Stop showing \(holding.ticker) in the island") : L("Keep \(holding.ticker) in the island"))
                .help(isPinned ? L("Stop showing in the island") : L("Keep in the island"))
            }
        }
        .padding(.horizontal, 26)
    }
}

/// The day's prices, with a dashed line where the day started. It draws itself in from the left.
private struct Sparkline: View {
    let quote: Quote
    /// Where the price alert is set, if there is one.
    var target: Double?
    @State private var progress = 0.0

    var body: some View {
        GeometryReader { box in
            let points = positions(in: box.size)
            let baseline = y(quote.reference, height: box.size.height)
            let line = Path { path in path.addLines(points) }
            let area = Path { path in
                guard let first = points.first, let last = points.last else { return }
                path.addLines(points)
                path.addLine(to: CGPoint(x: last.x, y: box.size.height))
                path.addLine(to: CGPoint(x: first.x, y: box.size.height))
                path.closeSubpath()
            }
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: baseline))
                    path.addLine(to: CGPoint(x: box.size.width, y: baseline))
                }
                .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                if let target {
                    let height = y(min(max(target, range.lowerBound), range.upperBound), height: box.size.height)
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: height))
                        path.addLine(to: CGPoint(x: box.size.width, y: height))
                    }
                    .stroke(Palette.yellow, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [2, 4]))
                }
                area.fill(LinearGradient(colors: [quote.tint.opacity(0.32), quote.tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .opacity(progress)
                line.trim(from: 0, to: progress)
                    .stroke(quote.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if let last = points.last {
                    Circle().fill(quote.tint).frame(width: 6, height: 6)
                        .shadow(color: quote.tint, radius: 5)
                        .position(last)
                        .opacity(progress > 0.95 ? 1 : 0)
                }
            }
        }
        .padding(.trailing, 4)
        .onAppear { withAnimation(.easeOut(duration: 0.7).delay(0.1)) { progress = 1 } }
        .accessibilityHidden(true)
    }

    private var range: ClosedRange<Double> {
        let all = quote.points + [quote.reference]
        var low = all.min() ?? 0, high = all.max() ?? 1
        // Makes room for a nearby alert. A distant one waits at the edge, so the day's line keeps its shape.
        if let target {
            let room = (high - low) * 0.8
            (low, high) = (min(low, max(target, low - room)), max(high, min(target, high + room)))
        }
        return high > low ? low...high : (low - 1)...(high + 1)
    }

    private func y(_ value: Double, height: CGFloat) -> CGFloat {
        let inset: CGFloat = 4
        let share = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return inset + (height - inset * 2) * (1 - share)
    }

    private func positions(in size: CGSize) -> [CGPoint] {
        guard quote.points.count > 1 else { return [] }
        let step = size.width / CGFloat(quote.points.count - 1)
        return quote.points.enumerated().map { CGPoint(x: CGFloat($0) * step, y: y($1, height: size.height)) }
    }
}
