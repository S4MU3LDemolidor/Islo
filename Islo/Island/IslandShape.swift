import SwiftUI

/// Apple's continuous corner, so the curve eases in and out instead of starting abruptly.
nonisolated enum SmoothCorner {
    /// How far along each edge the curve reaches, as a multiple of the radius.
    static let reach: CGFloat = 1.52866483

    static func fit(_ radius: CGFloat, in size: CGSize) -> CGFloat {
        max(0, min(radius, size.height / reach, size.width / 2 / reach))
    }

    /// Adds a corner to `path`. `incoming` and `outgoing` are the unit directions of travel around it.
    static func add(to path: inout Path, at corner: CGPoint, radius r: CGFloat, incoming: CGVector, outgoing: CGVector) {
        func p(_ back: CGFloat, _ ahead: CGFloat) -> CGPoint {
            CGPoint(x: corner.x - incoming.dx * back * r + outgoing.dx * ahead * r,
                    y: corner.y - incoming.dy * back * r + outgoing.dy * ahead * r)
        }
        path.addLine(to: p(reach, 0))
        path.addCurve(to: p(0.63149399, 0.07491100), control1: p(1.08849323, 0), control2: p(0.86840689, 0))
        path.addCurve(to: p(0.07491100, 0.63149399), control1: p(0.37282392, 0.16905899), control2: p(0.16905899, 0.37282401))
        path.addCurve(to: p(0, reach), control1: p(0, 0.86840689), control2: p(0, 1.08849323))
    }
}

private nonisolated extension CGVector {
    static let up = CGVector(dx: 0, dy: -1)
    static let down = CGVector(dx: 0, dy: 1)
    static let left = CGVector(dx: -1, dy: 0)
    static let right = CGVector(dx: 1, dy: 0)
}

/// The black silhouette. On a notched screen it hangs from the top edge; otherwise it floats.
nonisolated struct IslandShape: Shape {
    var hangs: Bool
    var flare: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(flare, radius) }
        set { (flare, radius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        guard hangs else {
            return Path(roundedRect: rect, cornerRadius: min(radius, rect.height / 2), style: .continuous)
        }
        let r = SmoothCorner.fit(radius, in: rect.size)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        SmoothCorner.add(to: &path, at: CGPoint(x: rect.maxX, y: rect.maxY), radius: r, incoming: .down, outgoing: .left)
        SmoothCorner.add(to: &path, at: CGPoint(x: rect.minX, y: rect.maxY), radius: r, incoming: .left, outgoing: .up)
        path.closeSubpath()

        let f = max(0, flare)
        guard f > 0.1 else { return path }
        // Each flare overlaps the body by a point so no seam shows between them.
        path.move(to: CGPoint(x: rect.minX - f, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + 1, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + 1, y: rect.minY + f))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + f))
        path.addQuadCurve(to: CGPoint(x: rect.minX - f, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()

        path.move(to: CGPoint(x: rect.maxX - 1, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX + f, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + f), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.minY + f))
        path.closeSubpath()
        return path
    }
}

/// The line that runs around the inside of the open card, starting at the top right and going clockwise.
/// Around a notch it is a U, because the top edge belongs to the screen.
nonisolated struct IslandEdge: Shape {
    var hangs: Bool
    var radius: CGFloat
    var inset: CGFloat

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: inset, dy: inset)
        var path = Path()
        if hangs {
            let top = rect.minY + inset + 3
            let r = SmoothCorner.fit(radius - inset, in: CGSize(width: box.width, height: box.maxY - top))
            path.move(to: CGPoint(x: box.maxX, y: top))
            SmoothCorner.add(to: &path, at: CGPoint(x: box.maxX, y: box.maxY), radius: r, incoming: .down, outgoing: .left)
            SmoothCorner.add(to: &path, at: CGPoint(x: box.minX, y: box.maxY), radius: r, incoming: .left, outgoing: .up)
            path.addLine(to: CGPoint(x: box.minX, y: top))
        } else {
            let r = SmoothCorner.fit(radius - inset, in: CGSize(width: box.width, height: box.height / 2))
            path.move(to: CGPoint(x: box.midX, y: box.minY))
            SmoothCorner.add(to: &path, at: CGPoint(x: box.maxX, y: box.minY), radius: r, incoming: .right, outgoing: .down)
            SmoothCorner.add(to: &path, at: CGPoint(x: box.maxX, y: box.maxY), radius: r, incoming: .down, outgoing: .left)
            SmoothCorner.add(to: &path, at: CGPoint(x: box.minX, y: box.maxY), radius: r, incoming: .left, outgoing: .up)
            SmoothCorner.add(to: &path, at: CGPoint(x: box.minX, y: box.minY), radius: r, incoming: .up, outgoing: .right)
            path.addLine(to: CGPoint(x: box.midX, y: box.minY))
        }
        return path
    }
}
