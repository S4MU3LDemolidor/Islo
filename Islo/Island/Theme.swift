import Observation
import SwiftUI

/// The colors of the open island. Closed, it's always black, so it disappears into the notch.
enum Theme: String, CaseIterable {
    case black, sunset, ocean, forest, berry, violet, ink

    var title: String {
        switch self {
        case .black: L("Black")
        case .sunset: L("Sunset")
        case .ocean: L("Ocean")
        case .forest: L("Forest")
        case .berry: L("Berry")
        case .violet: L("Violet")
        case .ink: L("Ink")
        }
    }

    /// Buttons, the icon of the page you're on, and small icons in the closed island.
    var accent: Color {
        switch self {
        case .black: .white
        case .sunset: Color(red: 1, green: 0.52, blue: 0.24)
        case .ocean: Color(red: 0.36, green: 0.74, blue: 1)
        case .forest: Color(red: 0.36, green: 0.86, blue: 0.56)
        case .berry: Color(red: 1, green: 0.47, blue: 0.7)
        case .violet: Color(red: 0.7, green: 0.6, blue: 1)
        case .ink: Color(red: 1, green: 0.44, blue: 0.2)
        }
    }

    /// Rises from the bottom of the card. The top stays black, like the notch it hangs from.
    var glow: Color? {
        switch self {
        case .black: nil
        case .sunset: Color(red: 0.38, green: 0.13, blue: 0.02)
        case .ocean: Color(red: 0.02, green: 0.18, blue: 0.36)
        case .forest: Color(red: 0.02, green: 0.23, blue: 0.14)
        case .berry: Color(red: 0.34, green: 0.05, blue: 0.2)
        case .violet: Color(red: 0.17, green: 0.1, blue: 0.4)
        case .ink: nil
        }
    }

    /// Ink is drawn by hand: a wobbly outline, rounder letters and warm paper instead of white.
    var isDrawn: Bool { self == .ink }
    static let paper = Color(red: 1, green: 0.96, blue: 0.88)
}

/// The theme on screen. Views that use a color from `Palette` redraw by themselves when it changes.
@Observable
final class ThemeStore {
    static let shared = ThemeStore()
    var theme = Theme.black
}

enum Palette {
    static let purple = Color(red: 0.72, green: 0.5, blue: 1)
    static let blue = Color(red: 0.2, green: 0.56, blue: 1)
    static let orange = Color(red: 1, green: 0.62, blue: 0.1)
    static let green = Color(red: 0.2, green: 0.85, blue: 0.42)
    static let red = Color(red: 1, green: 0.27, blue: 0.23)
    static let yellow = Color(red: 1, green: 0.82, blue: 0.2)
    static let secondary = Color.white.opacity(0.55)

    static var accent: Color { ThemeStore.shared.theme.accent }
    /// Timers are orange and actions are blue, unless a theme has its own color.
    static var timer: Color { ThemeStore.shared.theme == .black ? orange : accent }
    static var action: Color { ThemeStore.shared.theme == .black ? blue : accent }
}

/// What a theme paints behind the content of an open card or a tall message.
struct ThemeBackdrop: View {
    let theme: Theme

    var body: some View {
        if let glow = theme.glow {
            LinearGradient(stops: [.init(color: .clear, location: 0.12), .init(color: glow.opacity(0.55), location: 0.6), .init(color: glow, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .bottom) {
                    Ellipse().fill(theme.accent.opacity(0.22)).frame(height: 90).blur(radius: 40).offset(y: 58)
                }
        }
    }
}

/// The hand-drawn line around the inside of the card. It's redrawn a few times a second, like ink animation on paper.
struct InkOutline: View {
    let hangs: Bool
    let radius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: reduceMotion ? 3600 : 0.22)) { context in
            let take = reduceMotion ? 0 : Int(context.date.timeIntervalSinceReferenceDate / 0.22) % 3
            WobblyEdge(edge: IslandEdge(hangs: hangs, radius: radius, inset: 7), take: take)
                .fill(Theme.paper.opacity(0.92))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Follows an edge with a pen that shakes a little and presses harder in some places.
nonisolated struct WobblyEdge: Shape {
    var edge: IslandEdge
    var take: Int

    func path(in rect: CGRect) -> Path {
        let line = edge.path(in: rect)
        // Points along the line, close enough together to look smooth.
        var points: [CGPoint] = []
        line.trimmedPath(from: 0, to: 1).cgPath.copy(dashingWithPhase: 0, lengths: [6, 0.01]).applyWithBlock { element in
            if element.pointee.type == .moveToPoint || element.pointee.type == .addLineToPoint { points.append(element.pointee.points[0]) }
        }
        // Moves also start each dash, so leave out points that are on top of each other.
        points = points.reduce(into: []) { kept, point in
            if let last = kept.last, hypot(last.x - point.x, last.y - point.y) < 3 { return }
            kept.append(point)
        }
        guard points.count > 8 else { return Path() }

        let seed = Double(take) * 7.3
        func noise(_ i: Int, _ speed: Double, _ shift: Double) -> Double {
            let t = Double(i) * speed + seed + shift
            return sin(t) * 0.6 + sin(t * 2.17 + 1.3) * 0.4
        }
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in points.indices {
            let a = points[max(i - 1, 0)], b = points[min(i + 1, points.count - 1)]
            let length = max(hypot(b.x - a.x, b.y - a.y), 0.001)
            let normal = CGPoint(x: -(b.y - a.y) / length, y: (b.x - a.x) / length)
            let shake = noise(i, 0.21, 0) * 0.9
            // The pen lands and lifts softly at both ends.
            let end = min(1, Double(min(i, points.count - 1 - i)) / 7)
            let half = (0.95 + noise(i, 0.13, 40) * 0.45) * (0.25 + 0.75 * end)
            left.append(CGPoint(x: points[i].x + normal.x * (shake + half), y: points[i].y + normal.y * (shake + half)))
            right.append(CGPoint(x: points[i].x + normal.x * (shake - half), y: points[i].y + normal.y * (shake - half)))
        }
        var path = Path()
        path.addLines(left + right.reversed())
        path.closeSubpath()
        return path
    }
}

extension View {
    /// Rounder letters on warm paper for the ink theme. Every other theme leaves things as they are.
    @ViewBuilder
    func drawnByHand(_ isDrawn: Bool) -> some View {
        if isDrawn { fontDesign(.rounded).colorMultiply(Theme.paper) } else { self }
    }
}
