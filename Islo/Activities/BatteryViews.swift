import SwiftUI

extension BatteryMonitor {
    var tint: Color {
        if isPluggedIn { return Palette.green }
        if level <= 20 { return Palette.red }
        return .white
    }

    var isFull: Bool { isPluggedIn && level >= 100 }

    var statusText: String {
        if isFull { return L("Fully charged") }
        if isCharging { return minutesLeft == nil ? L("Charging") : L("Charging, full in \(timeText)") }
        if isPluggedIn { return L("Plugged in, not charging") }
        return minutesLeft == nil ? L("On battery") : L("On battery, \(timeText) left")
    }

    var timeText: String { Format.shortDuration(minutes: minutesLeft ?? 0) }
}

struct ChargingBolt: View {
    let battery: BatteryMonitor
    let size: CGFloat

    var body: some View {
        BreathingBolt(size: size, color: NSColor(battery.tint), isBreathing: battery.isCharging)
            .fixedSize()
            .accessibilityHidden(true)
    }
}

struct BatteryNumber: View {
    let battery: BatteryMonitor

    var body: some View {
        Text("\(battery.level)")
            .monospacedDigit()
            .foregroundStyle(battery.tint)
            .contentTransition(.numericText(value: Double(battery.level)))
            .animation(Motion.digits, value: battery.level)
            .accessibilityLabel(L("Battery \(battery.level) percent"))
    }
}

struct BatteryRing: View {
    let battery: BatteryMonitor
    let diameter: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(battery.tint.opacity(0.25), lineWidth: 2.2)
            Circle().trim(from: 0, to: Double(battery.level) / 100)
                .stroke(battery.tint, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            ChargingBolt(battery: battery, size: diameter * 0.42)
        }
        .frame(width: diameter, height: diameter)
    }
}

/// The glowing level bar: it fills from empty each time it appears.
struct BatteryBar: View {
    let battery: BatteryMonitor
    @State private var shown = 0.0

    private static let knob = CGSize(width: 62, height: 30)

    var body: some View {
        HStack(spacing: 14) {
            GeometryReader { box in
                let travel = box.size.width - Self.knob.width
                let x = travel * shown
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2)).frame(height: 10)
                    Capsule().fill(battery.tint).frame(width: x + Self.knob.width / 2, height: 10)
                    Ellipse()
                        .fill(RadialGradient(colors: [battery.tint.opacity(0.75), battery.tint.opacity(0)],
                                             center: .center, startRadius: 0, endRadius: 56))
                        .frame(width: 124, height: 84)
                        .blur(radius: 6)
                        .offset(x: x + Self.knob.width / 2 - 62 + 14)
                        .opacity(shown > 0 ? 1 : 0)
                    HStack(spacing: 2) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 13, weight: .bold))
                            .opacity(battery.isPluggedIn || battery.level <= 20 ? 0.7 : 0.35)
                        Text("\(battery.level)")
                            .font(.system(size: 17, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(battery.level)))
                    }
                    .foregroundStyle(battery.tint == .white ? .black : .white)
                    .frame(width: Self.knob.width, height: Self.knob.height)
                    .background(battery.tint, in: .capsule)
                    .offset(x: x)
                }
                // Fixed, so the oversized glow can't push the bar down.
                .frame(width: box.size.width, height: box.size.height, alignment: .leading)
            }
            if battery.minutesLeft != nil {
                Text(battery.timeText)
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(battery.tint)
                    .fixedSize()
            }
        }
        .frame(height: 34)
        .onAppear {
            withAnimation(.spring(response: 0.9, dampingFraction: 0.82).delay(0.12)) { shown = Double(battery.level) / 100 }
        }
        .onChange(of: battery.level) { _, new in
            withAnimation(Motion.morph) { shown = Double(new) / 100 }
        }
        .accessibilityElement()
        .accessibilityLabel(L("Battery \(battery.level) percent") + ". " + battery.statusText)
    }
}
