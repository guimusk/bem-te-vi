import AppKit
import SwiftUI

/// The stretch of the ring for the step that is running. macOS moves it by itself, outside the app: the same
/// movement in SwiftUI would lay out the whole window again at every frame, for as long as a run lasts.
struct BreathingArc: NSViewRepresentable {
    let from: Double, to: Double, line: Double, breathes: Bool

    func makeNSView(context: Context) -> ArcView { ArcView() }

    func updateNSView(_ view: ArcView, context: Context) {
        view.show(from: from, to: to, line: line, breathes: breathes)
    }

    final class ArcView: NSView {
        private let arc = CAShapeLayer()
        private var breathes = false

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            arc.fillColor = nil
            arc.lineCap = .round
            // How it looks when it stands still.
            arc.opacity = 0.5
            layer?.addSublayer(arc)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        func show(from: Double, to: Double, line: Double, breathes: Bool) {
            self.breathes = breathes
            CATransaction.begin()
            CATransaction.setAnimationDuration(breathes ? 0.4 : 0)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            arc.lineWidth = line
            arc.strokeStart = from
            arc.strokeEnd = to
            CATransaction.commit()
            breathe()
        }

        override func layout() {
            super.layout()
            // From the top, clockwise.
            let path = CGMutablePath()
            path.addArc(
                center: CGPoint(x: bounds.midX, y: bounds.midY), radius: min(bounds.width, bounds.height) / 2,
                startAngle: .pi / 2, endAngle: -1.5 * .pi, clockwise: true)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            arc.frame = bounds
            arc.path = path
            CATransaction.commit()
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            paint()
        }

        /// macOS drops the movement of what leaves the screen, so it starts again every time the ring comes back.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            paint()
            breathe()
        }

        private func paint() {
            effectiveAppearance.performAsCurrentDrawingAppearance { arc.strokeColor = NSColor.systemBlue.cgColor }
        }

        private func breathe() {
            guard breathes, window != nil else {
                return arc.removeAnimation(forKey: "breathe")
            }
            guard arc.animation(forKey: "breathe") == nil else { return }
            let breath = CABasicAnimation(keyPath: "opacity")
            breath.fromValue = 0.2
            breath.toValue = 0.7
            breath.duration = 0.9
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.isRemovedOnCompletion = false
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Slow enough that nobody can tell it from 60 frames, and lighter on the screen.
            breath.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 24)
            arc.add(breath, forKey: "breathe")
        }
    }
}
