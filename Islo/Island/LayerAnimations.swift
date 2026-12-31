import AppKit
import SwiftUI

// These run for minutes or hours at a time. Core Animation plays them outside the app,
// so a running timer or a charging battery costs almost no CPU.

/// A line that shrinks in step with the timer.
struct CountdownStroke: NSViewRepresentable {
    let timer: TimerEngine
    let lineWidth: CGFloat
    var color = Palette.orange
    var framesPerSecond: Float = 10
    /// Sweep in from nothing when it first appears.
    var sweepsIn = false
    let path: (CGRect) -> Path

    func makeNSView(context: Context) -> StrokeView { StrokeView(self) }
    func updateNSView(_ view: StrokeView, context: Context) { view.show(timer.state, of: timer, color: NSColor(color)) }

    final class StrokeView: NSView {
        private let stroke = CAShapeLayer()
        private let makePath: (CGRect) -> Path
        private let frameRate: CAFrameRateRange
        private var sweepsIn: Bool
        private var state: TimerEngine.State?
        private weak var timer: TimerEngine?

        init(_ settings: CountdownStroke) {
            makePath = settings.path
            sweepsIn = settings.sweepsIn
            let rate = settings.framesPerSecond
            frameRate = CAFrameRateRange(minimum: rate / 2, maximum: rate * 1.5, preferred: rate)
            super.init(frame: .zero)
            wantsLayer = true
            stroke.fillColor = nil
            stroke.strokeColor = NSColor(settings.color).cgColor
            stroke.lineWidth = settings.lineWidth
            stroke.lineCap = .round
            stroke.lineJoin = .round
            layer?.addSublayer(stroke)
        }

        required init?(coder: NSCoder) { fatalError("Not used from Interface Builder") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            guard stroke.bounds.size != bounds.size else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            stroke.frame = bounds
            // SwiftUI measures down from the top; layers measure up from the bottom.
            stroke.path = makePath(bounds).applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height)).cgPath
            CATransaction.commit()
        }

        // Layers drop their animations when the view leaves a window.
        override func viewDidMoveToWindow() {
            if window != nil { restart() }
        }

        func show(_ new: TimerEngine.State, of timer: TimerEngine, color: NSColor) {
            self.timer = timer
            if new != .idle { stroke.strokeColor = color.cgColor }
            guard new != state else { return }
            // Keep the last picture while the view fades out.
            if new == .idle && state != nil { return }
            state = new
            restart()
        }

        private func restart() {
            guard window != nil, let timer else { return }
            let fraction = timer.fraction()
            stroke.removeAnimation(forKey: "countdown")
            stroke.opacity = timer.isRunning ? 1 : 0.55
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            stroke.strokeEnd = timer.isRunning ? 0 : fraction
            CATransaction.commit()

            if timer.isRunning {
                let countdown = CABasicAnimation(keyPath: "strokeEnd")
                countdown.fromValue = fraction
                countdown.toValue = 0
                countdown.duration = max(0.01, timer.remaining())
                countdown.preferredFrameRateRange = frameRate
                stroke.add(countdown, forKey: "countdown")
            }
            if sweepsIn {
                sweepsIn = false
                let sweep = CABasicAnimation(keyPath: "strokeEnd")
                sweep.isAdditive = true
                sweep.fromValue = -fraction
                sweep.toValue = 0
                sweep.duration = 0.75
                sweep.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.2, 1)
                stroke.add(sweep, forKey: "sweep")
            }
        }
    }
}

/// A bolt that breathes while power flows in.
struct BreathingBolt: NSViewRepresentable {
    let size: CGFloat
    let color: NSColor
    let isBreathing: Bool

    func makeNSView(context: Context) -> BoltView { BoltView() }
    func updateNSView(_ view: BoltView, context: Context) { view.update(size: size, color: color, isBreathing: isBreathing) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BoltView, context: Context) -> CGSize? { nsView.intrinsicContentSize }

    final class BoltView: NSImageView {
        private var isBreathing = false

        func update(size: CGFloat, color: NSColor, isBreathing: Bool) {
            wantsLayer = true
            image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size, weight: .semibold))
            contentTintColor = color
            guard isBreathing != self.isBreathing else { return }
            self.isBreathing = isBreathing
            breathe()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { breathe() }
        }

        private func breathe() {
            layer?.removeAnimation(forKey: "breathe")
            guard isBreathing, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            let breath = CABasicAnimation(keyPath: "opacity")
            breath.fromValue = 1
            breath.toValue = 0.45
            breath.duration = 1.3
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breath.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
            layer?.add(breath, forKey: "breathe")
        }
    }
}

/// Clock digits that roll when they change. Only the digits that differ move.
struct RollingDigits: NSViewRepresentable {
    let text: String
    let size: CGFloat
    let color: Color

    func makeNSView(context: Context) -> DigitsView { DigitsView(size: size, color: NSColor(color)) }
    func updateNSView(_ view: DigitsView, context: Context) { view.show(text) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: DigitsView, context: Context) -> CGSize? { nsView.size(of: text) }

    final class DigitsView: NSView {
        private struct Slot {
            var character: Character
            var layer: CATextLayer
        }

        private let font: NSFont
        private let color: NSColor
        /// Counted from the right, so seconds stay seconds when 10:00 becomes 9:59.
        private var slots: [Slot] = []
        private var widths: [Character: CGFloat] = [:]
        private lazy var lineHeight = ceil(font.ascender - font.descender)

        init(size: CGFloat, color: NSColor) {
            font = .monospacedDigitSystemFont(ofSize: size, weight: .semibold)
            self.color = color
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = false
        }

        required init?(coder: NSCoder) { fatalError("Not used from Interface Builder") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func size(of text: String) -> CGSize {
            CGSize(width: ceil(text.reduce(0) { $0 + width(of: $1) }), height: lineHeight)
        }

        private func width(of character: Character) -> CGFloat {
            if let known = widths[character] { return known }
            let measured = NSAttributedString(string: String(character), attributes: [.font: font]).size().width
            widths[character] = measured
            return measured
        }

        func show(_ text: String) {
            let characters = Array(text.reversed())
            guard characters != slots.map(\.character) else { return }
            let rolls = characters.count == slots.count && window != nil
                && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

            while slots.count > characters.count { slots.removeLast().layer.removeFromSuperlayer() }
            for (index, character) in characters.enumerated() {
                if index < slots.count, slots[index].character == character { continue }
                let new = makeLayer(character)
                layer?.addSublayer(new)
                if index < slots.count {
                    let old = slots[index].layer
                    rolls ? roll(from: old, to: new) : old.removeFromSuperlayer()
                    slots[index] = Slot(character: character, layer: new)
                } else {
                    slots.append(Slot(character: character, layer: new))
                }
            }
            placeSlots()
        }

        private func makeLayer(_ character: Character) -> CATextLayer {
            let layer = CATextLayer()
            layer.string = NSAttributedString(string: String(character), attributes: [.font: font, .foregroundColor: color])
            layer.contentsScale = window?.backingScaleFactor ?? 2
            layer.bounds = CGRect(x: 0, y: 0, width: ceil(width(of: character)) + 1, height: lineHeight)
            layer.anchorPoint = CGPoint(x: 0, y: 0.5)
            return layer
        }

        private func placeSlots() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let total = slots.reduce(0) { $0 + width(of: $1.character) }
            var x = (bounds.width + total) / 2
            for slot in slots {
                x -= width(of: slot.character)
                slot.layer.position = CGPoint(x: x, y: bounds.midY)
            }
            CATransaction.commit()
        }

        private func roll(from old: CATextLayer, to new: CATextLayer) {
            let travel = lineHeight * 0.42

            let arrive = CASpringAnimation(perceptualDuration: 0.34, bounce: 0.18)
            arrive.keyPath = "transform.translation.y"
            arrive.fromValue = travel
            arrive.toValue = 0
            arrive.duration = arrive.settlingDuration
            new.add(arrive, forKey: "arrive")
            new.add(fade(from: 0, to: 1, duration: 0.18), forKey: "fade")

            let leave = CABasicAnimation(keyPath: "transform.translation.y")
            leave.fromValue = 0
            leave.toValue = -travel
            leave.duration = 0.2
            leave.timingFunction = CAMediaTimingFunction(name: .easeIn)
            CATransaction.begin()
            CATransaction.setCompletionBlock { MainActor.assumeIsolated { old.removeFromSuperlayer() } }
            old.opacity = 0
            old.add(leave, forKey: "leave")
            old.add(fade(from: 1, to: 0, duration: 0.17), forKey: "opacity")
            CATransaction.commit()
        }

        private func fade(from: Float, to: Float, duration: Double) -> CABasicAnimation {
            let fade = CABasicAnimation(keyPath: "opacity")
            (fade.fromValue, fade.toValue, fade.duration) = (from, to, duration)
            return fade
        }

        override func layout() {
            super.layout()
            placeSlots()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            for slot in slots { slot.layer.contentsScale = window?.backingScaleFactor ?? 2 }
        }
    }
}
