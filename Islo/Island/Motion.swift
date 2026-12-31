import SwiftUI

/// Every movement in the app comes from here, so it all feels like one object.
enum Motion {
    static let open = Animation.spring(response: 0.44, dampingFraction: 0.76)
    static let close = Animation.spring(response: 0.36, dampingFraction: 0.9)
    static let morph = Animation.spring(response: 0.42, dampingFraction: 0.8)
    /// Volume and brightness: quick enough for a key that's held down, with a little bounce when it stops.
    static let level = Animation.spring(response: 0.3, dampingFraction: 0.66)
    static let press = Animation.spring(response: 0.25, dampingFraction: 0.6)
    /// For readings that change every couple of seconds. Short, so the screen can rest in between.
    static let meter = Animation.easeOut(duration: 0.35)
    static let digits = Animation.snappy(duration: 0.3)
    static let reduced = Animation.easeInOut(duration: 0.2)
}

private struct Haze: ViewModifier {
    var blur: CGFloat
    var scale: CGFloat
    var opacity: Double
    var anchor: UnitPoint

    func body(content: Content) -> some View {
        content.blur(radius: blur).scaleEffect(scale, anchor: anchor).opacity(opacity)
    }
}

private struct Slide: ViewModifier {
    var x: CGFloat
    var blur: CGFloat
    var opacity: Double

    func body(content: Content) -> some View {
        content.offset(x: x).blur(radius: blur).opacity(opacity)
    }
}

private struct Split: ViewModifier {
    var x: CGFloat
    var scale: CGFloat
    var opacity: Double

    func body(content: Content) -> some View {
        content.scaleEffect(scale).offset(x: x).opacity(opacity)
    }
}

extension AnyTransition {
    /// Content sharpens into place just after the shape starts to open, and gets out of the way fast.
    static func island(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity.animation(Motion.reduced) }
        let hidden = Haze(blur: 14, scale: 0.86, opacity: 0, anchor: .top)
        let shown = Haze(blur: 0, scale: 1, opacity: 1, anchor: .top)
        return .asymmetric(
            insertion: .modifier(active: hidden, identity: shown)
                .animation(.spring(response: 0.42, dampingFraction: 0.86).delay(0.07)),
            removal: .modifier(active: Haze(blur: 10, scale: 0.94, opacity: 0, anchor: .top), identity: shown)
                .animation(.easeOut(duration: 0.16)))
    }

    static func page(forward: Bool, reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity.animation(Motion.reduced) }
        let distance: CGFloat = forward ? 46 : -46
        let shown = Slide(x: 0, blur: 0, opacity: 1)
        return .asymmetric(
            insertion: .modifier(active: Slide(x: distance, blur: 10, opacity: 0), identity: shown)
                .animation(.spring(response: 0.4, dampingFraction: 0.86).delay(0.04)),
            removal: .modifier(active: Slide(x: -distance, blur: 10, opacity: 0), identity: shown)
                .animation(.easeOut(duration: 0.16)))
    }

    /// One layout makes way for another in the same place. The old one leaves first, so their words never overlap.
    static var swap: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.24).delay(0.09)),
                    removal: .opacity.animation(.easeOut(duration: 0.1)))
    }

    /// The tour's bubble comes out from underneath the island, like a drop.
    static var drop: AnyTransition {
        .modifier(active: Haze(blur: 6, scale: 0.4, opacity: 0, anchor: .top), identity: Haze(blur: 0, scale: 1, opacity: 1, anchor: .top))
            .combined(with: .offset(y: -34))
    }

    /// The second activity slides out from underneath the island.
    static var split: AnyTransition {
        .modifier(active: Split(x: -44, scale: 0.5, opacity: 0), identity: Split(x: 0, scale: 1, opacity: 1))
    }
}

struct IslandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration)
    }

    private struct Label: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .contentShape(Rectangle())
                .brightness(isHovered ? 0.08 : 0)
                .scaleEffect(configuration.isPressed ? 0.86 : isHovered ? 1.05 : 1)
                .animation(Motion.press, value: configuration.isPressed)
                .animation(Motion.press, value: isHovered)
                .onHover { isHovered = $0 }
        }
    }
}

/// The round buttons used on the timer and alert cards.
struct RoundButton: View {
    let symbol: String
    let label: String
    var tint: Color = .white
    var fill: Color = .white.opacity(0.16)
    var diameter: CGFloat = 56
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: diameter * 0.4, weight: .bold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace.downUp))
                .frame(width: diameter, height: diameter)
                .background(fill, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(IslandButtonStyle())
        .accessibilityLabel(label)
        .help(label)
    }
}
