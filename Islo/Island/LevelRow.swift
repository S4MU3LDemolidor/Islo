import SwiftUI

/// Volume or brightness on a single line: the icon and number on one side, the bar on the other.
struct LevelRow: View {
    enum Kind: Equatable { case volume(isMuted: Bool), brightness }

    let kind: Kind
    let value: Double
    let label: String
    let metrics: IslandMetrics

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The bar and icon swell while the level moves, and settle once it stops.
    @State private var isMoving = true
    @State private var shakes = 0

    private var isMuted: Bool { kind == .volume(isMuted: true) }
    private var spring: Animation { reduceMotion ? Motion.reduced : Motion.level }

    var body: some View {
        let isNotch = metrics.style == .notch
        let isSwollen = isMoving && !reduceMotion
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                icon
                    .frame(width: 22, height: 22)
                    .scaleEffect(isSwollen ? 1.14 : 1)
                Text("\(Int((value * 100).rounded()))")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .contentTransition(.numericText(value: value))
                    // Keeps the icon still when the number goes from two digits to one or three.
                    .frame(width: 27, alignment: .leading)
            }
            .frame(width: isNotch ? 98 : 78)
            if isNotch { Color.clear.frame(width: metrics.compactGap) }
            LevelBar(value: value, isSwollen: isSwollen)
                .frame(height: 10)
                .padding(.leading, isNotch ? 10 : 0)
                .padding(.trailing, isNotch ? 16 : 20)
                .frame(width: isNotch ? 98 : 182)
        }
        .frame(height: isNotch ? metrics.closedSize.height : 34)
        .animation(spring, value: value)
        .animation(spring, value: isMoving)
        .task(id: value) {
            isMoving = true
            try? await Task.sleep(for: .seconds(0.28))
            if !Task.isCancelled { isMoving = false }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }

    @ViewBuilder
    private var icon: some View {
        switch kind {
        case .brightness:
            SunIcon(level: value)
        case .volume:
            let sway = reduceMotion ? 0.0 : 1.0
            Image(systemName: isMuted || value == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: max(value, 0.01))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(isMuted ? 0.6 : 1))
                .contentTransition(.symbolEffect(.replace))
                .keyframeAnimator(initialValue: 0.0, trigger: shakes) { speaker, angle in
                    speaker.rotationEffect(.degrees(angle * sway))
                } keyframes: { _ in
                    KeyframeTrack {
                        SpringKeyframe(-14, duration: 0.09)
                        SpringKeyframe(12, duration: 0.1)
                        SpringKeyframe(-7, duration: 0.1)
                        SpringKeyframe(0, duration: 0.25)
                    }
                }
                .onAppear { if isMuted { shakes += 1 } }
                .onChange(of: isMuted) { shakes += 1 }
        }
    }
}

private struct LevelBar: View {
    let value: Double
    let isSwollen: Bool

    var body: some View {
        GeometryReader { box in
            let height: CGFloat = isSwollen ? 9 : 6
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                // Cut to the track, so a springy fill never pokes out of either end.
                Capsule().fill(.white)
                    .frame(width: max(box.size.width * value, 0))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipShape(Capsule())
                    .shadow(color: .white.opacity(isSwollen ? 0.55 : 0), radius: 5)
            }
            .frame(height: height)
            .frame(maxHeight: .infinity)
        }
    }
}

/// A sun that shines harder as the screen gets brighter: the rays grow and turn with the level.
private struct SunIcon: View {
    let level: Double

    var body: some View {
        Sun(level: level)
            .fill(.white)
            .shadow(color: .white.opacity(0.5 * level), radius: 4)
            .rotationEffect(.degrees(level * 135))
    }
}

private nonisolated struct Sun: Shape {
    var level: Double
    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY), level = min(max(level, 0), 1.1)
        let core = 3.1 + 0.9 * level, start = core + 1.7, length = 0.9 + 2.1 * level, width = 1.7
        var path = Path(ellipseIn: CGRect(x: center.x - core, y: center.y - core, width: core * 2, height: core * 2))
        for ray in 0..<8 {
            let turn = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: Double(ray) * .pi / 4)
            path.addPath(Path(roundedRect: CGRect(x: -width / 2, y: -start - length, width: width, height: length + 0.4), cornerRadius: width / 2), transform: turn)
        }
        return path
    }
}
