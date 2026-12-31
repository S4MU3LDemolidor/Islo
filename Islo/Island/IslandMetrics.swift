import AppKit

/// Where the island sits on a screen, and how big it is at rest.
struct IslandMetrics: Equatable {
    enum Style { case notch, pill }

    let style: Style
    let closedSize: CGSize
    /// Gap between the top of the screen and the island. Zero when it grows out of a notch.
    let topInset: CGFloat

    init(style: Style, closedSize: CGSize, topInset: CGFloat) {
        self.style = style
        self.closedSize = closedSize
        self.topInset = topInset
    }

    init(screen: NSScreen) {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            self.init(
                style: .notch,
                closedSize: CGSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top),
                topInset: 0)
        } else {
            self.init(style: .pill, closedSize: CGSize(width: 116, height: 24), topInset: 3)
        }
    }

    /// Wide enough for half the icons on one side of the camera, and the rest plus Settings on the other.
    func openWidth(icons: Int) -> CGFloat {
        guard style == .notch else { return 470 }
        let side = max((icons + 1) / 2, icons / 2 + 1)
        return max(470, closedSize.width + (TabSlots.margin + TabSlots.button * CGFloat(side) + 2) * 2)
    }

    /// The row at the top of the open card. On a notched screen it runs either side of the camera.
    var stripHeight: CGFloat { style == .notch ? closedSize.height : 42 }

    /// Space in the middle of the compact island that content must leave free.
    var compactGap: CGFloat { style == .notch ? closedSize.width : 56 }
}

struct IslandLayout: Equatable {
    var size: CGSize
    /// Radius of the small outward curves that join the island to the top of the screen.
    var flare: CGFloat
    var radius: CGFloat
}
