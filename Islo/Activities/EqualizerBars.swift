import AppKit
import SwiftUI

/// Dancing bars drawn by Core Animation, so they cost almost no CPU while music plays all day.
struct EqualizerBars: NSViewRepresentable {
    static let size = CGSize(width: 21, height: 16)

    var isPlaying: Bool
    var color: NSColor

    func makeNSView(context: Context) -> BarsView { BarsView(frame: NSRect(origin: .zero, size: Self.size)) }
    func updateNSView(_ view: BarsView, context: Context) { view.update(isPlaying: isPlaying, color: color) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BarsView, context: Context) -> CGSize? { Self.size }

    final class BarsView: NSView {
        private let bars = (0..<5).map { _ in CALayer() }
        private var isPlaying: Bool?
        /// Each bar loops through its own heights at its own pace, so the pattern never visibly repeats.
        private let patterns: [([CGFloat], Double)] = [
            ([0.35, 0.8, 0.45, 0.95, 0.3, 0.6, 0.35], 1.31),
            ([0.7, 0.4, 1.0, 0.5, 0.85, 0.35, 0.7], 1.13),
            ([0.5, 1.0, 0.6, 0.35, 0.9, 0.7, 0.5], 1.47),
            ([0.9, 0.45, 0.75, 1.0, 0.4, 0.8, 0.9], 1.23),
            ([0.4, 0.65, 0.3, 0.75, 0.5, 0.9, 0.4], 1.39),
        ]

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            let width: CGFloat = 2.6
            let step = (frame.width - width) / CGFloat(bars.count - 1)
            for (index, bar) in bars.enumerated() {
                bar.bounds = CGRect(x: 0, y: 0, width: width, height: width)
                bar.position = CGPoint(x: width / 2 + CGFloat(index) * step, y: frame.height / 2)
                bar.cornerRadius = width / 2
                layer?.addSublayer(bar)
            }
        }

        required init?(coder: NSCoder) { fatalError("Not used from Interface Builder") }

        func update(isPlaying: Bool, color: NSColor) {
            for bar in bars { bar.backgroundColor = color.cgColor }
            guard isPlaying != self.isPlaying else { return }
            self.isPlaying = isPlaying
            isPlaying ? dance() : rest()
        }

        // Layers drop their animations when the view leaves a window.
        override func viewDidMoveToWindow() {
            if window != nil, isPlaying == true { dance() }
        }

        private func dance() {
            for (bar, (heights, duration)) in zip(bars, patterns) {
                let move = CAKeyframeAnimation(keyPath: "bounds.size.height")
                move.values = heights.map { $0 * bounds.height }
                move.duration = duration
                move.calculationMode = .cubic
                move.repeatCount = .infinity
                bar.add(move, forKey: "dance")
            }
        }

        private func rest() {
            for bar in bars {
                let settle = CASpringAnimation(keyPath: "bounds.size.height")
                settle.fromValue = bar.presentation()?.bounds.height ?? bar.bounds.height
                settle.toValue = bar.bounds.height
                settle.damping = 16
                settle.duration = settle.settlingDuration
                bar.removeAnimation(forKey: "dance")
                bar.add(settle, forKey: "rest")
            }
        }
    }
}
