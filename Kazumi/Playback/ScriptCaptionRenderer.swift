import CoreGraphics
import CoreText
import Foundation
import KazumiCore

/// UI preferences are independent of fonts or color directives distributed with a script.
struct ScriptCaptionRenderer: Equatable, Sendable {
    enum Ink: String, CaseIterable, Sendable {
        case white = "白色"
        case gold = "浅金"
        case mint = "薄荷绿"
        case blue = "天蓝"

        var color: CGColor {
            switch self {
            case .white: CGColor(gray: 1, alpha: 1)
            case .gold: CGColor(red: 1, green: 0.87, blue: 0.51, alpha: 1)
            case .mint: CGColor(red: 0.59, green: 1, blue: 0.83, alpha: 1)
            case .blue: CGColor(red: 0.62, green: 0.87, blue: 1, alpha: 1)
            }
        }
    }

    var size: CGFloat = 19
    var secondSize: CGFloat = 16
    var primary: Ink = .white
    var secondary: Ink = .gold
    var stroke = true
    var shadow = true
    var background = true

    private struct Row {
        let line: CTLine
        let width: CGFloat
        let baseline: CGFloat
        let ink: Ink
        let points: CGFloat
    }

    private struct Block {
        var rows: [Row] = []
        var size = CGSize(width: 0, height: 6)
    }

    // A draw owns this small map. Neither the attributed text nor the
    // Core Text lines are shared between asynchronous Canvas callbacks.
    private struct Fonts {
        var cached: [CGFloat: [NSAttributedString.Key: Any]] = [:]

        mutating func attributed(_ text: String, points: CGFloat) -> NSAttributedString? {
            if cached[points] == nil {
                guard let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, points, nil) else { return nil }
                cached[points] = [
                    .init(kCTFontAttributeName as String): font,
                    .init(kCTForegroundColorFromContextAttributeName as String): true,
                ]
            }
            return NSAttributedString(string: text, attributes: cached[points])
        }
    }

    /// Resolve the initial font fallback off the UI thread, before a delayed
    /// first cue. Leave glyph and font retention to Core Text.
    @concurrent static func prepare(_ first: String, size: CGFloat) async {
        var fonts = Fonts()
        guard !Task.isCancelled,
            let text = fonts.attributed(String(first.prefix(64)), points: min(36, max(12, size)))
        else { return }
        _ = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text), nil, nil, nil)
    }

    private func measure(
        _ text: String, width: CGFloat, secondaryEvent: Bool, scale: CGFloat = 1, fonts: inout Fonts
    ) -> Block {
        var block = Block()
        for (index, part) in text.split(separator: "\n", maxSplits: 5).prefix(5).enumerated() {
            // A soft wrap never changes the font or color.
            let second = secondaryEvent || index > 0
            let points = min(36, max(12, (second ? secondSize : size) * scale))
            guard let string = fonts.attributed(String(part), points: points) else { break }
            let typesetter = CTTypesetterCreateWithAttributedString(string)
            var start = 0
            while start < string.length && block.rows.count < 5 {
                let length = CTTypesetterSuggestLineBreak(typesetter, start, Double(width))
                guard length > 0 else { break }
                let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: length))
                var ascent: CGFloat = 0
                var descent: CGFloat = 0
                var leading: CGFloat = 0
                let advance = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
                let used = CGFloat(max(0, advance - CTLineGetTrailingWhitespaceWidth(line)))
                let row = Row(
                    line: line, width: used, baseline: block.size.height - 3 + ceil(ascent),
                    ink: second ? secondary : primary, points: points)
                block.rows.append(row)
                block.size.width = max(block.size.width, ceil(used) + 16)
                block.size.height += ceil(ascent) + ceil(descent) + max(1, ceil(leading))
                start += length
            }
            if block.rows.count == 5 { break }
        }
        return block
    }

    /// Draw in top-left SwiftUI coordinates. Keep Core Text lines local to this context.
    func draw(_ captions: ScriptCaptions, video: CGRect, visible: CGRect, safe: CGRect, in cg: CGContext) {
        let width = min(visible.width, safe.width) - 16
        guard width > 0, width.isFinite, !visible.isEmpty else { return }
        var fonts = Fonts()
        var blocks = captions.cues.map { cue in
            measure(cue.text, width: width, secondaryEvent: captions.usesSecondaryStyle(cue), fonts: &fonts)
        }
        var frames = captions.layout(video: video, safe: safe, sizes: blocks.map(\.size))
        // First try the chosen sizes. Only compact automatic dialogue when
        // moving it proved insufficient. A positioned sign keeps its metrics.
        for scale: CGFloat in [0.85, 0.70, 0.55] {
            guard frames.contains(where: { $0?.fit == .crowded }) else { break }
            for i in frames.indices where frames[i]?.fit != .fixed {
                let cue = captions.cues[i]
                blocks[i] = measure(
                    cue.text, width: width, secondaryEvent: captions.usesSecondaryStyle(cue),
                    scale: scale, fonts: &fonts)
            }
            frames = captions.layout(video: video, safe: safe, sizes: blocks.map(\.size))
        }
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.clip(to: visible)
        cg.setLineJoin(.round)
        for (block, position) in zip(blocks, frames) {
            guard let position, visible.intersects(position.frame) else { continue }
            let rect = position.frame
            if background {
                cg.setFillColor(gray: 0, alpha: 0.6)
                cg.addPath(CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil))
                cg.fillPath()
            }
            cg.saveGState()
            cg.translateBy(x: rect.minX + 8, y: rect.minY)
            cg.scaleBy(x: 1, y: -1)
            cg.textMatrix = .identity
            for row in block.rows {
                let indent = (rect.width - 16 - row.width) * position.horizontalAnchor
                let origin = CGPoint(x: indent, y: -row.baseline)
                // Paint the full face last. A single fill-and-stroke pass eats into thin CJK glyphs.
                if stroke || shadow {
                    cg.saveGState()
                    if shadow {
                        cg.setShadow(
                            offset: CGSize(width: 0, height: 1), blur: 2, color: CGColor(gray: 0, alpha: 0.9))
                    }
                    cg.setTextDrawingMode(stroke ? .fillStroke : .fill)
                    cg.setLineWidth(row.points * 0.095)
                    cg.setStrokeColor(gray: 0, alpha: 1)
                    cg.setFillColor(gray: 0, alpha: 1)
                    cg.textPosition = origin
                    CTLineDraw(row.line, cg)
                    cg.restoreGState()
                }
                cg.setTextDrawingMode(.fill)
                cg.setFillColor(row.ink.color)
                cg.textPosition = origin
                CTLineDraw(row.line, cg)
            }
            cg.restoreGState()
        }
    }
}
