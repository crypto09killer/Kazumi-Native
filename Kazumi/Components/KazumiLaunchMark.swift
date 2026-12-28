import SwiftUI
import UIKit

/// The spine and both creases meet behind the paper at the same angles
/// as the original icon. A broad penumbra surrounds a narrower core.
private struct FoldLight: View {
    let icon: HomeIcon
    let dark: Bool
    static let paddingFactor = 1.4
    static let anchor = UnitPoint(x: 0.5 + (282.0 / 1024 - 0.5) / paddingFactor, y: 0.5)

    private var tint: Color {
        switch (icon, dark) {
        case (.amber, true): Color(red: 1, green: 0.66, blue: 0.29)
        case (.ocean, true): Color(red: 0.26, green: 0.67, blue: 1)
        case (.teal, true): Color(red: 0.28, green: 0.94, blue: 0.9)
        case (.indigo, true): Color(red: 0.52, green: 0.55, blue: 1)
        case (.amber, false): Color(red: 0.45, green: 0.30, blue: 0.19)
        case (.ocean, false): Color(red: 0.12, green: 0.28, blue: 0.50)
        case (.teal, false): Color(red: 0.04, green: 0.31, blue: 0.35)
        case (.indigo, false): Color(red: 0.17, green: 0.20, blue: 0.46)
        }
    }

    var body: some View {
        let ink = tint
        Canvas { context, size in
            let unit = size.width / Self.paddingFactor
            let root = CGPoint(x: size.width * Self.anchor.x, y: size.height * Self.anchor.y)
            let length = unit
            func strokes(color: Color, width: CGFloat, blur: CGFloat) {
                var layer = context
                layer.addFilter(.blur(radius: blur * unit))
                layer.drawLayer { rays in
                    for direction: CGFloat in [-1, 1] {
                        for spine in [true, false] {
                            let tip = CGPoint(
                                x: root.x + (spine ? 0 : 0.69) * length,
                                y: root.y + direction * (spine ? 0.435 : 0.398) * length)
                            var line = Path()
                            line.move(to: root)
                            line.addLine(to: tip)
                            let gradient = Gradient(stops: [
                                // Keep the junction quiet. The diagonals start under
                                // the fold and never pile up four bright caps there.
                                .init(color: color.opacity(spine ? 0.46 : 0), location: 0),
                                .init(color: color.opacity(spine ? 0.72 : 0), location: 0.17),
                                .init(color: color, location: 0.40),
                                .init(color: color, location: 0.64),
                                .init(color: color.opacity(0.76), location: 0.80),
                                .init(color: color.opacity(0), location: 1),
                            ])
                            rays.stroke(
                                line, with: .linearGradient(gradient, startPoint: root, endPoint: tip),
                                style: .init(lineWidth: width * unit, lineCap: .butt))
                        }
                    }
                }
            }
            if dark {
                strokes(color: ink.opacity(0.67), width: 0.104, blur: 0.055)
                strokes(color: ink.opacity(0.94), width: 0.062, blur: 0.021)
                strokes(color: .white.opacity(0.68), width: 0.021, blur: 0.012)
            } else {
                // Diffuse reflected colour only, like the icon's paper shadow.
                strokes(color: ink.opacity(0.32), width: 0.113, blur: 0.054)
                strokes(color: ink.opacity(0.58), width: 0.069, blur: 0.026)
            }
        }
        .allowsHitTesting(false)
    }
}

struct KazumiLaunchMark: UIViewRepresentable {
    static let duration = 1.45
    let icon: HomeIcon
    let active: Bool
    @Binding var finished: Bool

    struct Frame {
        let scale: Double
        let iconOpacity: Double
        let selection: Double
        let backgroundOpacity: Double
        let reach: Double
        let lightOpacity: Double

        init(_ progress: Double) {
            func ease(_ start: Double, _ end: Double) -> Double {
                let x = min(max(0, (progress - start) / (end - start)), 1)
                return x * x * x * (x * (x * 6 - 15) + 10)
            }
            // Each phase meets the next at zero velocity and acceleration.
            scale = 1 + 0.14 * ease(0, 0.49) + 0.08 * ease(0.49, 1)
            // The system already displayed the primary mark. Continue from
            // that exact size and cross-fade to any alternate in place.
            selection = ease(0, 0.19)
            iconOpacity = 1 - ease(0.53, 0.95)
            // One 170 ms burst at the folded edge's midpoint. The four tips
            // travel together, then the halo lingers while the library fades in.
            reach = 0.08 + 0.91 * ease(0.22, 0.338) + 0.05 * ease(0.338, 0.80)
            lightOpacity = ease(0.232, 0.32) * (1 - 0.18 * ease(0.36, 0.53)) * (1 - ease(0.53, 0.88))
            backgroundOpacity = 1 - ease(0.43, 1)
        }
    }

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ view: Surface, context: Context) {
        view.configure(icon: icon, active: active) { finished = true }
    }

    // Draw the paper and the two shadows (or the glow) just once. The
    // render server can then move them while SwiftUI lays out the first
    // shelves. Starting at commit keeps the 170 ms sweep on screen even
    // when the very first layout took more than a display interval.
    final class Surface: UIView {
        private let backdrop = CALayer()
        private let fold = CALayer()
        private let light = CALayer()
        private let paper = CALayer()
        private let selection = CALayer()
        private let side: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 116 : 92
        private var active = false
        private var started = false
        private var completion: (() -> Void)?
        private var icon = HomeIcon.amber

        func configure(icon: HomeIcon, active: Bool, completion: @escaping () -> Void) {
            guard !started else { return }
            self.icon = icon
            self.active = active
            self.completion = completion
            if backdrop.superlayer == nil {
                isUserInteractionEnabled = false
                accessibilityElementsHidden = true
                layer.addSublayer(backdrop)
                layer.addSublayer(fold)
                fold.addSublayer(light)
                fold.addSublayer(paper)
                paper.addSublayer(selection)
            }
            setNeedsLayout()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil && !started { setNeedsLayout() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard !bounds.isEmpty, window != nil else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            backdrop.frame = bounds
            backdrop.backgroundColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
            let extent = side * FoldLight.paddingFactor
            let origin = CGPoint(x: FoldLight.anchor.x, y: FoldLight.anchor.y)
            fold.anchorPoint = origin
            fold.bounds = CGRect(x: 0, y: 0, width: extent, height: extent)
            fold.position = CGPoint(x: bounds.midX + extent * (origin.x - 0.5), y: bounds.midY)
            guard !started else { return }
            paper.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            paper.position = CGPoint(x: extent / 2, y: extent / 2)
            paper.contents =
                UIImage(named: HomeIcon.amber.launch, in: .main, compatibleWith: traitCollection)?.cgImage
            guard active else { return }
            started = true
            let renderer = ImageRenderer(
                content: FoldLight(icon: icon, dark: traitCollection.userInterfaceStyle == .dark)
                    .frame(width: extent, height: extent))
            renderer.scale = traitCollection.displayScale
            light.anchorPoint = origin
            light.frame = fold.bounds
            light.contents = renderer.cgImage
            paper.shadowColor = UIColor.black.cgColor
            paper.shadowOffset = CGSize(width: 0, height: 2)
            paper.shadowRadius = 4
            if icon != .amber {
                selection.frame = paper.bounds
                selection.contents =
                    UIImage(named: icon.launch, in: .main, compatibleWith: traitCollection)?.cgImage
            }
            animate()
        }

        private func animate() {
            let frames = (0...90).map { Frame(Double($0) / 90) }
            func run(_ layer: CALayer, _ key: String, _ sample: (Frame) -> Double) {
                let animation = CAKeyframeAnimation(keyPath: key)
                animation.duration = KazumiLaunchMark.duration
                animation.values = frames.map(sample)
                layer.add(animation, forKey: key)
            }
            CATransaction.setCompletionBlock { [weak self] in
                Task { @MainActor in self?.completion?() }
            }
            backdrop.opacity = 0
            light.opacity = 0
            paper.opacity = 0
            run(backdrop, "opacity", \.backgroundOpacity)
            run(fold, "transform.scale", \.scale)
            run(light, "transform.scale", \.reach)
            run(light, "opacity", \.lightOpacity)
            run(paper, "opacity", \.iconOpacity)
            run(paper, "shadowOpacity") { 0.12 * $0.selection }
            if icon != .amber { run(selection, "opacity", \.selection) }
        }
    }
}
