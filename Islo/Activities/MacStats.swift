import SwiftUI

/// How the Your Mac page looks. The first three stay simple and open into the last one.
enum MacStyle: String, CaseIterable {
    case rings, numbers, lines, detailed

    var title: String {
        switch self {
        case .rings: L("Rings")
        case .numbers: L("Numbers")
        case .lines: L("Lines")
        case .detailed: L("Detailed")
        }
    }

    func height(hasBattery: Bool) -> CGFloat {
        switch self {
        case .rings: 130
        case .numbers: 92
        case .lines: hasBattery ? 140 : 113
        case .detailed: hasBattery ? 236 : 170
        }
    }
}

/// One thing worth knowing about the Mac, ready to be drawn in any style.
struct MacStat: Identifiable, Equatable {
    enum ID: String { case battery, processor, memory, storage }

    let id: ID
    let title: String
    let symbol: String
    /// From 0 to 1, in steps of 0.01 so a change too small to see isn't animated. Nil while it's still being measured.
    let share: Double?
    let amount: String
    let unit: String
    let color: Color
    /// Something to act on. It turns red, whatever its own colour is.
    var isUrgent = false

    var tint: Color { isUrgent ? Palette.red : color }
    var text: String { unit == "%" || unit.isEmpty ? amount + unit : "\(amount) \(unit)" }

    static func battery(level: Int, isPluggedIn: Bool, isCharging: Bool) -> MacStat {
        MacStat(id: .battery, title: isCharging ? L("Charging") : L("Battery"), symbol: "bolt.fill", share: Double(level) / 100,
                amount: "\(level)", unit: "%", color: Palette.green, isUrgent: level <= 20 && !isPluggedIn)
    }

    static func processor(load: Double?, heat: ProcessInfo.ThermalState) -> MacStat {
        MacStat(id: .processor, title: L("Processor"), symbol: "cpu", share: step(load),
                amount: load.map { "\(Int(($0 * 100).rounded()))" } ?? "–", unit: load == nil ? "" : "%", color: Palette.blue,
                isUrgent: (load ?? 0) > 0.9 || heat == .serious || heat == .critical)
    }

    /// Goes by memory pressure rather than the amount, because macOS likes to keep memory full.
    static func memory(_ memory: SystemProbe.Memory?) -> MacStat {
        let (amount, unit) = split(memory.map { Format.memory($0.used) })
        return MacStat(id: .memory, title: L("Memory"), symbol: "memorychip", share: step(memory?.share), amount: amount, unit: unit,
                       color: Palette.orange, isUrgent: memory?.pressure == .critical)
    }

    static func storage(_ storage: SystemProbe.Storage?) -> MacStat {
        let (amount, unit) = split(storage.map { Format.storage($0.used) })
        return MacStat(id: .storage, title: L("Storage"), symbol: "internaldrive", share: step(storage?.share), amount: amount, unit: unit,
                       color: Palette.purple, isUrgent: (storage?.share ?? 0) > 0.92)
    }

    private static func step(_ share: Double?) -> Double? { share.map { ($0 * 100).rounded() / 100 } }

    private static func split(_ text: String?) -> (String, String) {
        guard let text, let space = text.lastIndex(of: " ") else { return (text ?? "–", "") }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }
}

/// Four thin circles with a number under each.
struct MacRings: View {
    let stats: [MacStat]
    let isCharging: Bool
    let isFilled: Bool
    let hero: Namespace.ID

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(stats.enumerated()), id: \.element.id) { index, stat in
                VStack(spacing: 0) {
                    StatRing(share: isFilled ? stat.share : 0, tint: stat.tint, lineWidth: 3.5)
                        .animation(.spring(response: 0.8, dampingFraction: 0.86).delay(0.08 + Double(index) * 0.05), value: isFilled)
                        .overlay { icon(stat) }
                        .matchedGeometryEffect(id: stat.id, in: hero)
                        .frame(width: 50, height: 50)
                        .padding(.bottom, 9)
                    StatNumber(stat: stat, size: 15)
                    Text(stat.title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Palette.secondary)
                }
                .frame(maxWidth: .infinity)
                .statAccessibility(stat)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 13)
    }

    @ViewBuilder
    private func icon(_ stat: MacStat) -> some View {
        if stat.id == .battery {
            BreathingBolt(size: 17, color: NSColor(stat.tint), isBreathing: isCharging).fixedSize()
        } else {
            Image(systemName: stat.symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(stat.tint)
        }
    }
}

/// Nothing but big, light numbers.
struct MacNumbers: View {
    let stats: [MacStat]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(stats) { stat in
                if stat.id != stats.first?.id { Spacer(minLength: 8) }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(stat.amount)
                            .font(.system(size: 30, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(stat.isUrgent ? stat.tint : .white)
                            .contentTransition(.numericText())
                            .animation(Motion.digits, value: stat.amount)
                        Text(stat.unit).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    Text(stat.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(stat.tint)
                }
                .statAccessibility(stat)
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 9)
    }
}

/// Four thin bars, one under the other.
struct MacLines: View {
    let stats: [MacStat]
    let isFilled: Bool

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(stats.enumerated()), id: \.element.id) { index, stat in
                HStack(spacing: 14) {
                    // Every row is as wide as the longest name, so the lines start together in any language.
                    ZStack(alignment: .leading) {
                        ForEach(stats) { Text($0.title).hidden() }
                        Text(stat.title)
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.secondary)
                    .fixedSize()
                    .frame(minWidth: 68, alignment: .leading)
                    StatLine(share: isFilled ? stat.share : 0, tint: stat.tint)
                        .animation(.spring(response: 0.8, dampingFraction: 0.86).delay(0.08 + Double(index) * 0.05), value: isFilled)
                    StatNumber(stat: stat, size: 13).frame(width: 60, alignment: .trailing)
                }
                .frame(height: 27)
                .statAccessibility(stat)
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 8)
    }
}

/// A circle that fills up.
struct StatRing: View {
    let share: Double?
    let tint: Color
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.22), lineWidth: lineWidth)
            Circle().trim(from: 0, to: share ?? 0)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(share ?? 0 > 0 ? 1 : 0)
        }
        .animation(Motion.meter, value: share)
    }
}

/// A bar that fills up. Drawn as a stroke, so filling it doesn't lay out the whole page again.
private struct StatLine: View {
    let share: Double?
    let tint: Color

    private nonisolated struct Track: Shape {
        func path(in box: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: box.minX + 2, y: box.midY))
                path.addLine(to: CGPoint(x: box.maxX - 2, y: box.midY))
            }
        }
    }

    var body: some View {
        let style = StrokeStyle(lineWidth: 4, lineCap: .round)
        ZStack {
            Track().stroke(tint.opacity(0.22), style: style)
            Track().trim(from: 0, to: share ?? 0).stroke(tint, style: style).opacity(share ?? 0 > 0 ? 1 : 0)
        }
        .frame(height: 4)
        .animation(Motion.meter, value: share)
    }
}

private struct StatNumber: View {
    let stat: MacStat
    let size: CGFloat

    var body: some View {
        Text(stat.text)
            .font(.system(size: size, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(stat.isUrgent ? stat.tint : .white)
            .contentTransition(.numericText())
            .animation(Motion.digits, value: stat.text)
            .lineLimit(1)
            .fixedSize()
    }
}

private extension View {
    func statAccessibility(_ stat: MacStat) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(stat.title).accessibilityValue(stat.text)
    }
}
