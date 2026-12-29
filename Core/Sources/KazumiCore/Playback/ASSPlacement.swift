import CoreGraphics
import Foundation

/// Only trust an explicit, unambiguous coordinate system in the script header.
struct ASSCanvas: Hashable, Sendable {
    let width: Int
    let height: Int

    init?(header: String) {
        guard header.utf8.count <= 256 * 1024, !header.contains("\0") else { return nil }
        var width: Int?
        var height: Int?
        var inInfo = false
        var seenInfo = false
        let trim = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{feff}"))
        for line in header.split(whereSeparator: \.isNewline) {
            let row = line.trimmingCharacters(in: trim)
            if row.hasPrefix("[") {
                inInfo = row.lowercased() == "[script info]"
                if inInfo {
                    guard !seenInfo else { return nil }
                    seenInfo = true
                }
                continue
            }
            guard inInfo, let colon = row.firstIndex(of: ":") else { continue }
            let key = row[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            if key == "layoutresx" || key == "layoutresy" { return nil }
            guard key == "playresx" || key == "playresy" else { continue }
            let field = row[row.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard field.utf8.count <= 5, let value = Int(field), (1...65_535).contains(value) else { return nil }
            if key == "playresx" {
                guard width == nil else { return nil }
                width = value
            } else {
                guard height == nil else { return nil }
                height = value
            }
        }
        guard let width, let height else { return nil }
        self.width = width
        self.height = height
    }
}

/// Static line-level overrides. Position and alignment describe the same anchor.
/// The drawing layer supplies the actual video rectangle, y increasing down.
struct ASSPlacement: Sendable, Equatable {
    enum Anchor: Int, CaseIterable, Sendable {
        case bottomLeft = 1, bottom, bottomRight, left, center, right, topLeft, top, topRight

        var x: CGFloat { CGFloat((rawValue - 1) % 3) / 2 }
        fileprivate var y: CGFloat { 1 - CGFloat((rawValue - 1) / 3) / 2 }

        init?(legacy: Int) {
            switch legacy {
            case 1...3: self.init(rawValue: legacy)
            case 5...7: self.init(rawValue: legacy + 2)
            case 9...11: self.init(rawValue: legacy - 5)
            default: return nil
            }
        }
    }

    let anchor: Anchor?
    let point: CGPoint?

    /// Use the style's margin box for alignment. Explicit coordinates refer to the
    /// entire picture, including off-screen positions. Clip to video when drawing.
    func frame(
        in video: CGRect, text: CGSize, canvas: ASSCanvas?, style: Anchor, margins: CGRect? = nil
    ) -> CGRect? {
        let bounds = point == nil ? margins ?? video : video
        guard video.size.width > 0, video.size.height > 0, bounds.size.width > 0, bounds.size.height > 0,
            text.width > 0, text.height > 0,
            [video, bounds].allSatisfy({
                !$0.isInfinite && $0.minX.isFinite && $0.minY.isFinite && $0.maxX.isFinite && $0.maxY.isFinite
            }),
            text.width.isFinite, text.height.isFinite, video.contains(bounds)
        else { return nil }
        let alignment = anchor ?? style
        var x = alignment.x
        var y = alignment.y
        if let point {
            guard let canvas else { return nil }
            x = point.x / CGFloat(canvas.width)
            y = point.y / CGFloat(canvas.height)
        }
        let result = CGRect(
            x: bounds.minX + bounds.width * x - text.width * alignment.x,
            y: bounds.minY + bounds.height * y - text.height * alignment.y,
            width: text.width, height: text.height)
        guard result.minX.isFinite, result.minY.isFinite, result.maxX.isFinite, result.maxY.isFinite else {
            return nil
        }
        return result
    }

    init(anchor: Anchor?, point: CGPoint?) {
        self.anchor = anchor
        self.point = point
    }

    fileprivate init?(_ field: String) {
        var alignment: Anchor?
        var position: CGPoint?
        var rest = field[...]
        var tagCount = 0
        while let open = rest.firstIndex(of: "{") {
            guard !rest[..<open].contains("}"), let close = rest[open...].firstIndex(of: "}") else { return nil }
            let block = rest[rest.index(after: open)..<close]
            guard !block.contains("{") else { return nil }
            rest = rest[rest.index(after: close)...]
            // The prefix before the first backslash is a comment, not a tag.
            for raw in block.split(separator: "\\", omittingEmptySubsequences: false).dropFirst() {
                tagCount += 1
                guard tagCount <= 128, raw.utf8.count < 256 else { return nil }
                let tag = raw.trimmingCharacters(in: .whitespaces)
                if tag.hasPrefix("an") {
                    guard alignment == nil, tag.utf8.count == 3,
                        let number = Int(tag.dropFirst(2)), let anchor = Anchor(rawValue: number)
                    else { return nil }
                    alignment = anchor
                } else if tag.hasPrefix("a"), !tag.hasPrefix("alpha") {
                    guard alignment == nil, let number = Int(tag.dropFirst()),
                        let anchor = Anchor(legacy: number)
                    else { return nil }
                    alignment = anchor
                } else if tag.hasPrefix("pos("), tag.hasSuffix(")") {
                    let fields = tag.dropFirst(4).dropLast().split(separator: ",", omittingEmptySubsequences: false)
                    guard position == nil, fields.count == 2,
                        let x = Self.coordinate(fields[0]), let y = Self.coordinate(fields[1])
                    else { return nil }
                    position = CGPoint(x: x, y: y)
                } else {
                    // Leave motion, vector paths, transformations, karaoke, resets
                    // and unknown geometry to the plain-text path.
                    let key = tag.prefix { $0.isLetter }
                    let color =
                        tag.first.map { "1234".contains($0) } == true
                        && (tag.dropFirst().hasPrefix("c") || tag.dropFirst().hasPrefix("a"))
                    guard !tag.contains("("), !tag.contains(")"),
                        color || tag.hasPrefix("fn")
                            || ["b", "i", "u", "s", "c", "alpha", "fs", "bord", "shad"].contains(key)
                    else { return nil }
                }
            }
        }
        guard !rest.contains("}"), alignment != nil || position != nil else { return nil }
        self.anchor = alignment
        self.point = position
    }

    private static func coordinate(_ field: Substring) -> Int? {
        let value = field.trimmingCharacters(in: .whitespaces)
        guard value.utf8.count <= 8, let n = Int(value), (-1_000_000...1_000_000).contains(n) else { return nil }
        return n
    }
}

/// The Text field of an external Dialogue event. Keep readable text when placement is unknown.
struct ASSLine: Sendable {
    let text: String
    let placement: ASSPlacement?
    let allowsStyleChoice: Bool

    init?(textField: String, effect: String = "") {
        guard textField.utf8.count < 32_768, !textField.contains("\0"),
            let text = SubtitleTrack.scriptText(textField)
        else { return nil }
        self.text = text
        let plainEvent = effect.trimmingCharacters(in: .whitespaces).isEmpty
        placement = plainEvent ? ASSPlacement(textField) : nil
        // Keep authored signs, scrolling events and already bilingual rows independent.
        allowsStyleChoice = plainEvent && !text.contains("\n")
            && !textField.contains(#"\pos"#) && !textField.contains(#"\move"#)
    }
}
