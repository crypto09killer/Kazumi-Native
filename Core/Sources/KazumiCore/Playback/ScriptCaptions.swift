import CoreGraphics
import Foundation

/// Only the layout fields needed for native rendering. Font files, images,
/// paths, event code and file references in a subtitle script are never loaded.
struct ASSStyle: Hashable, Sendable {
    var dialogueName: String?
    var anchor: ASSPlacement.Anchor = .bottom
    var x: Int?
    var y: Int?
    var left = 0
    var right = 0
    var vertical = 0

    mutating func apply(_ placement: ASSPlacement?, fields: [Substring], columns: [String]) {
        func margin(_ name: String, _ fallback: Int) -> Int {
            guard let index = columns.firstIndex(of: name),
                let n = Int(fields[index].trimmingCharacters(in: .whitespaces)),
                (1...65_535).contains(n)
            else { return fallback }
            return n
        }
        if let alignment = placement?.anchor { anchor = alignment }
        if let point = placement?.point {
            x = Int(point.x)
            y = Int(point.y)
        }
        left = margin("marginl", left)
        right = margin("marginr", right)
        vertical = margin("marginv", vertical)
    }

    static func read(_ lines: [String]) -> [String: Self] {
        var styles: [String: Self] = [:]
        var columns: [String] = []
        var inStyles = false
        var legacy = false
        for raw in lines {
            let line = raw.trimmed
            if line.hasPrefix("[") {
                let section = line.lowercased()
                legacy = section == "[v4 styles]"
                inStyles = legacy || section == "[v4+ styles]"
                columns = []
                continue
            }
            guard inStyles, line.utf8.count < 8192, let colon = line.firstIndex(of: ":") else { continue }
            let kind = line[..<colon].lowercased()
            let parts = line[line.index(after: colon)...].split(
                separator: ",", maxSplits: 39, omittingEmptySubsequences: false)
            if kind == "format" {
                columns = parts.map { String($0).trimmed.lowercased() }
            } else if kind == "style", parts.count == columns.count, let name = columns.firstIndex(of: "name"),
                let alignment = columns.firstIndex(of: "alignment"),
                let number = Int(String(parts[alignment]).trimmed),
                let anchor = legacy ? ASSPlacement.Anchor(legacy: number) : ASSPlacement.Anchor(rawValue: number)
            {
                let key = String(parts[name]).trimmed
                guard key.utf8.count <= 128, !key.isEmpty else { continue }
                var style = ASSStyle(anchor: anchor)
                style.apply(nil, fields: parts, columns: columns)
                styles[key.lowercased()] = style
                if styles.count == 512 { break }
            }
        }
        return styles
    }
}

/// A bounded snapshot, independent of playback ticks. Measure using the active
/// platform fonts before computing rectangles in the video's coordinate space.
public struct ScriptCaptions: Hashable, Sendable {
    public let cues: [SubtitleCue]
    let canvas: ASSCanvas?
    let secondaryStyle: String

    public func usesSecondaryStyle(_ cue: SubtitleCue) -> Bool {
        !secondaryStyle.isEmpty && cue.script.dialogueName == secondaryStyle
    }

    public struct Box: Sendable {
        public let frame: CGRect
        public let horizontalAnchor: CGFloat
        public enum Fit: Sendable { case fixed, automatic, crowded }
        public let fit: Fit
    }

    /// The full picture may extend beyond the viewport under aspect fill.
    /// Explicit signs are pinned to that picture. Automatic captions stay in
    /// the safe box and move by the smallest amount that avoids an earlier cue.
    public func layout(video: CGRect, safe: CGRect, sizes: [CGSize]) -> [Box?] {
        var boxes = [Box?](repeating: nil, count: cues.count)
        guard sizes.count == cues.count, !video.isEmpty, !video.isInfinite, !video.isNull else { return boxes }
        let bounds = video.intersection(safe)
        func fixed(_ i: Int) -> Bool {
            canvas != nil && cues[i].script.x != nil && cues[i].script.y != nil
        }
        // Two dialogue styles may differ slightly in time. Keep both clocks
        // intact and reserve the bottom slot for the selected secondary style.
        func priority(_ i: Int) -> Int {
            guard usesSecondaryStyle(cues[i]) else { return 1 }
            return cues[i].script.anchor.rawValue <= 3 ? 0 : 2
        }
        let order = secondaryStyle.isEmpty ? Array(cues.indices) : cues.indices.sorted { priority($0) < priority($1) }
        for pinned in [true, false] {
            for i in order where fixed(i) == pinned {
                let style = cues[i].script
                var area = bounds
                if !pinned, let canvas, !bounds.isEmpty {
                    let x = video.width / CGFloat(canvas.width)
                    let y = video.height / CGFloat(canvas.height)
                    let left = CGFloat(style.left) * x
                    let right = CGFloat(style.right) * x
                    let vertical = CGFloat(style.vertical) * y
                    let width = video.width - left - right
                    let height = video.height - 2 * vertical
                    if width >= sizes[i].width, height >= sizes[i].height {
                        let inner = CGRect(
                            x: video.minX + left, y: video.minY + vertical, width: width, height: height)
                        let intersection = bounds.intersection(inner)
                        if intersection.width >= sizes[i].width, intersection.height >= sizes[i].height {
                            area = intersection
                        }
                    }
                }
                let point = pinned ? CGPoint(x: style.x ?? 0, y: style.y ?? 0) : nil
                let placement = ASSPlacement(anchor: style.anchor, point: point)
                guard
                    var frame = placement.frame(
                        in: video, text: sizes[i], canvas: canvas, style: style.anchor, margins: pinned ? nil : area
                    )
                else { continue }
                var fit: Box.Fit = pinned ? .fixed : .automatic
                if !pinned {
                    let avoid = boxes.compactMap { $0?.frame.insetBy(dx: 0, dy: -3) }
                    let offsets = [frame.minY] + avoid.flatMap { [$0.minY - frame.height, $0.maxY] }
                    let choices = offsets.map { CGRect(origin: CGPoint(x: frame.minX, y: $0), size: frame.size) }
                    if let best = choices.filter({ rect in
                        area.contains(rect) && !avoid.contains(where: { $0.intersects(rect) })
                    }).min(by: { abs($0.minY - frame.minY) < abs($1.minY - frame.minY) }) {
                        frame = best
                    } else {
                        fit = .crowded
                    }
                }
                boxes[i] = Box(frame: frame, horizontalAnchor: style.anchor.x, fit: fit)
            }
        }
        return boxes
    }
}
