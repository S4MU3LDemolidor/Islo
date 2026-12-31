import SwiftUI

/// Where each icon sits at the top of the open island. On a notched screen they go either side of the camera.
nonisolated struct TabSlots: Equatable, Sendable {
    static let button: CGFloat = 25
    static let margin: CGFloat = 20

    let width: CGFloat
    let count: Int
    let splits: Bool

    var leading: Int { splits ? (count + 1) / 2 : count }
    var gear: CGFloat { width - Self.margin - Self.button / 2 }

    func center(_ index: Int) -> CGFloat {
        if index < leading { return Self.margin + Self.button * (CGFloat(index) + 0.5) }
        return gear - Self.button * CGFloat(count - index)
    }

    func nearest(to x: CGFloat) -> Int {
        (0..<max(count, 1)).min { abs(center($0) - x) < abs(center($1) - x) } ?? 0
    }
}

/// The order of the icons. Hidden ones keep their place, so showing one again puts it back where it was.
nonisolated enum TabOrder {
    /// Fills in pages that are missing from a saved order, such as those added in a newer version.
    static func complete(_ saved: [String]) -> [ActivityKind] {
        var order: [ActivityKind] = []
        for kind in saved.compactMap(ActivityKind.init(rawValue:)) where !order.contains(kind) { order.append(kind) }
        for (index, kind) in ActivityKind.allCases.enumerated() where !order.contains(kind) {
            order.insert(kind, at: min(index, order.count))
        }
        return order
    }

    /// Moves an icon to a position among the visible ones.
    static func moving(_ kind: ActivityKind, to index: Int, in order: [ActivityKind], hidden: Set<ActivityKind>) -> [ActivityKind] {
        var visible = order.filter { !hidden.contains($0) }
        guard let from = visible.firstIndex(of: kind) else { return order }
        visible.remove(at: from)
        visible.insert(kind, at: min(max(index, 0), visible.count))
        var next = visible.makeIterator()
        return order.map { hidden.contains($0) ? $0 : next.next()! }
    }
}

/// The icons at the top of the open island. Click one to turn the page, or drag it to another place.
struct TabStrip: View {
    let model: IslandModel
    @State private var pressed: ActivityKind?
    @State private var dragged: ActivityKind?
    @State private var dragX: CGFloat = 0

    private static let space = "strip"

    var body: some View {
        let tabs = model.tabs
        let metrics = model.metrics
        let slots = TabSlots(width: model.openWidth, count: tabs.count, splits: metrics.style == .notch)
        let y = (metrics.stripHeight + (metrics.style == .notch ? 4 : 8)) / 2
        ZStack(alignment: .topLeading) {
            if let index = tabs.firstIndex(of: model.tab) {
                Capsule().fill(Palette.accent.opacity(ThemeStore.shared.theme == .black ? 0.16 : 0.26))
                    .frame(width: TabSlots.button, height: 22)
                    .position(x: dragged == model.tab ? dragX : slots.center(index), y: y)
            }
            ForEach(Array(tabs.enumerated()), id: \.element) { index, kind in
                TabIcon(kind: kind, isSelected: model.tab == kind, isPressed: pressed == kind, isDragged: dragged == kind)
                    .gesture(drag(kind, slots: slots))
                    .accessibilityAction { model.pressed(kind) }
                    .accessibilityAction(named: L("Move left")) { move(kind, to: index - 1) }
                    .accessibilityAction(named: L("Move right")) { move(kind, to: index + 1) }
                    .position(x: dragged == kind ? dragX : slots.center(index), y: y)
                    .zIndex(dragged == kind ? 1 : 0)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
            Button { model.close(); model.core.showSettings() } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(width: TabSlots.button, height: 22)
                    .overlay(alignment: .topTrailing) {
                        if model.core.updates.newer != nil { Circle().fill(Palette.green).frame(width: 6, height: 6).offset(x: -3, y: 2) }
                    }
            }
            .buttonStyle(IslandButtonStyle())
            .accessibilityLabel(L("Settings"))
            .help(L("Settings"))
            .position(x: slots.gear, y: y)
        }
        .frame(width: model.openWidth, height: metrics.stripHeight)
        .coordinateSpace(.named(Self.space))
    }

    /// One gesture for both, so letting go after a drag never counts as a click. For the camera icon, a click turns the camera on.
    private func drag(_ kind: ActivityKind, slots: TabSlots) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { drag in
                if dragged == nil {
                    pressed = kind
                    guard hypot(drag.translation.width, drag.translation.height) > 5 else { return }
                    pressed = nil
                    dragX = drag.startLocation.x
                    withAnimation(Motion.press) { dragged = kind }
                }
                dragX = min(max(drag.location.x, slots.center(0)), slots.gear - TabSlots.button)
                move(kind, to: slots.nearest(to: dragX))
            }
            .onEnded { _ in
                if dragged == nil { model.pressed(kind) }
                pressed = nil
                withAnimation(Motion.morph) { dragged = nil }
            }
    }

    private func move(_ kind: ActivityKind, to index: Int) {
        let tabs = model.tabs
        guard tabs.indices.contains(index), tabs.firstIndex(of: kind) != index else { return }
        Haptics.play(.dialTick, strength: model.core.settings.haptics)
        withAnimation(Motion.morph) { model.moveTab(kind, to: index) }
    }
}

private struct TabIcon: View {
    let kind: ActivityKind
    let isSelected: Bool
    let isPressed: Bool
    let isDragged: Bool
    @State private var isHovered = false

    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(isSelected || isDragged ? Palette.accent : .white.opacity(isHovered ? 0.7 : 0.45))
            .frame(width: TabSlots.button, height: 22)
            .contentShape(.rect)
            .scaleEffect(isDragged ? 1.3 : isPressed ? 0.86 : isHovered ? 1.05 : 1)
            .shadow(color: .black.opacity(isDragged ? 0.8 : 0), radius: 4)
            .animation(Motion.press, value: isPressed)
            .animation(Motion.press, value: isHovered)
            .onHover { isHovered = $0 }
            .accessibilityElement()
            .accessibilityLabel(kind.title)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .help(kind.title)
    }
}
