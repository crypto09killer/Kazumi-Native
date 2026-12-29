import Foundation

/// Check media framing before correcting MIME. This is a format check, not
/// a claim that the codec, audio output or the next frame will be playable.
enum HLSPayload {
    static func type(of data: Data, for item: HLSResource) throws -> String {
        let invalid = PlaybackFailure(item.stage, .init(.segment))
        guard !data.isEmpty, data.count <= item.limit else { throw invalid }
        switch item.kind {
        case .playlist:
            throw PlaybackFailure(.manifest, .init(.manifest))
        case .captions:
            guard let text = String(data: data, encoding: .utf8),
                text.hasPrefix("WEBVTT") || text.hasPrefix("\u{feff}WEBVTT"),
                !text.localizedCaseInsensitiveContains("url("), !text.localizedCaseInsensitiveContains("@import")
            else { throw invalid }
            return "text/vtt"
        case .initialization, .fragment:
            guard boxes(data, initialization: item.kind == .initialization) else { throw invalid }
            return item.track == .audio ? "audio/mp4" : "video/mp4"
        case .segment:
            if data.count >= 3 * 188, data.count.isMultiple(of: 188),
                stride(from: data.startIndex, to: data.endIndex, by: 188).allSatisfy({ data[$0] == 0x47 })
            {
                return "video/mp2t"
            }
            if item.track == .audio && adts(data) { return "audio/aac" }
            throw invalid
        }
    }

    private static func boxes(_ data: Data, initialization: Bool) -> Bool {
        var offset = data.startIndex
        var types: Set<String> = []
        let allowed: Set<String> =
            initialization ? ["ftyp", "moov", "free"] : ["styp", "sidx", "emsg", "prft", "moof", "mdat", "free"]
        while offset < data.endIndex {
            guard data.endIndex - offset >= 8 else { return false }
            let size = data[offset..<(offset + 4)].reduce(0) { $0 * 256 + Int($1) }
            let type = String(decoding: data[(offset + 4)..<(offset + 8)], as: UTF8.self)
            guard allowed.contains(type), size >= 8, size <= data.endIndex - offset else { return false }
            types.insert(type)
            offset += size
        }
        guard initialization else { return types.isSuperset(of: ["moof", "mdat"]) }
        guard types.isSuperset(of: ["ftyp", "moov"]) else { return false }
        for tag in ["pssh", "sinf", "encv", "enca", "urn ", "https:", "http:", "file:"] {
            if data.range(of: Data(tag.utf8)) != nil { return false }
        }
        // Only self-contained ISO BMFF data references are permitted.
        var start = data.startIndex
        while let field = data.range(of: Data("url ".utf8), in: start..<data.endIndex) {
            let end = field.upperBound
            guard end + 4 <= data.endIndex, data[end..<(end + 4)].elementsEqual([0, 0, 0, 1]) else { return false }
            start = end + 4
        }
        return true
    }

    private static func adts(_ data: Data) -> Bool {
        var i = data.startIndex
        if data.count >= 10 && data.prefix(3).elementsEqual("ID3".utf8) {
            let bytes = data[(i + 6)..<(i + 10)]
            guard bytes.allSatisfy({ $0 < 128 }) else { return false }
            i += 10 + bytes.reduce(0) { $0 * 128 + Int($1) }
        }
        guard i < data.endIndex else { return false }
        while i < data.endIndex {
            guard data.endIndex - i >= 7, data[i] == 255, data[i + 1] & 0xf6 == 0xf0 else { return false }
            let length = Int(data[i + 3] & 3) * 2048 + Int(data[i + 4]) * 8 + Int(data[i + 5] >> 5)
            guard length >= 7, length <= data.endIndex - i else { return false }
            i += length
        }
        return true
    }
}
