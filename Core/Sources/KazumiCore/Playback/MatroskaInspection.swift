import Foundation

/// Only track metadata. No frame payloads, attachments or paths belong in the confirmation UI.
public struct MatroskaInspection: Sendable, Equatable {
    public enum Kind: Int, Sendable {
        case video = 1, audio = 2, subtitle = 17, other = 0

        public var title: String {
            switch self {
            case .video: "视频"
            case .audio: "音频"
            case .subtitle: "字幕"
            case .other: "其他"
            }
        }
    }

    public struct Item: Sendable, Equatable, Identifiable {
        public let id: Int
        public let kind: Kind
        public let codecID: String
        public let name: String?
        public let language: String?
        public let enabled: Bool
        public let isDefault: Bool
        public let issue: MatroskaIssue?
        // Bind the decision to the original track, even when a replacement reuses its number.
        let identity: Data
        let configuration: Data
        let delay: Int64

        public var summary: String {
            let detail = [language, name].compactMap { $0 }.map { Self.singleLine($0) }.joined(separator: " · ")
            let label = "第 \(id) 轨 · \(kind.title) · \(Self.singleLine(codecID))"
            return detail.isEmpty ? label : label + " · " + detail
        }

        static func singleLine(_ value: String) -> String {
            let text = value.unicodeScalars.filter {
                !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0)
            }
            return String(String.UnicodeScalarView(text.prefix(128)))
        }
    }

    public let fileName: String
    public let tracks: [Item]
    let fileSize: Int

    public var kept: [Item] { tracks.filter { $0.enabled && $0.issue == nil } }
    public var incompatible: [Item] { tracks.filter { $0.enabled && $0.issue != nil } }
    public var proposedSkips: Set<Int> { Set(incompatible.map(\.id)) }

    /// The user can only waive unsupported *side* tracks. A silent source is fine,
    /// but no decision may turn a movie with sound into a silent one.
    public func validate(skippingTracks skips: Set<Int> = []) throws {
        let active = tracks.filter(\.enabled)
        let videos = active.filter { $0.kind == .video }
        guard videos.count == 1 else {
            throw MatroskaIssue.file(fileName, "需要一路启用的视频，当前有 \(videos.count) 路。")
        }
        guard skips.isSubset(of: proposedSkips) else { throw MatroskaIssue.selectionChanged }
        let audio = kept.filter { $0.kind == .audio }
        let mustKeepSound = !skips.isEmpty || active.contains { $0.kind == .audio }
        for item in incompatible {
            if skips.contains(item.id), (item.kind == .audio || item.kind == .subtitle), !audio.isEmpty {
                continue
            }
            var reason = item.issue?.errorDescription ?? "无法保留此轨道。"
            if mustKeepSound && audio.isEmpty && item.kind != .video { reason += "没有可保留的兼容音轨。" }
            throw MatroskaIssue.file(fileName, "\(item.summary)\n\(reason)")
        }
        guard audio.count <= 6, kept.filter({ $0.kind == .subtitle }).count <= 12 else {
            throw MatroskaIssue.file(fileName, "最多保留 6 条音轨和 12 条字幕。")
        }
        if mustKeepSound && audio.isEmpty { throw MatroskaIssue.file(fileName, "没有可保留的兼容音轨。") }
    }

    public func matches(_ other: Self) -> Bool {
        // The private staging file has a different name.
        tracks == other.tracks && fileSize == other.fileSize
    }
}

struct MatroskaTrackHeader {
    var number = 0
    var type = 0
    var kind: MatroskaInspection.Kind { .init(rawValue: type) ?? .other }
    var codecID = ""
    var name: String?
    var language: String?
    var languageTag: String?
    var identity = Data()
    var configuration = Data()
    var enabled = true
    var isDefault = true
    var duration: Int64 = 0
    var delay: Int64 = 0
    var width = 0
    var height = 0
    var channels: Int?
    var encoded = false
    var unsupported = false

    func item(issue: MatroskaIssue?) -> MatroskaInspection.Item {
        .init(id: number, kind: kind, codecID: codecID, name: name, language: languageTag ?? language,
              enabled: enabled, isDefault: isDefault, issue: issue, identity: identity,
              configuration: configuration, delay: delay)
    }

    func codec() throws -> MatroskaMovie.Codec {
        guard !encoded else { throw MatroskaIssue.encoded }
        guard !unsupported else { throw MatroskaIssue.unsupportedLayout }
        guard delay == 0 || (kind == .audio && codecID == "A_OPUS") else { throw MatroskaIssue.timing }
        switch (kind, codecID) {
        case (.video, "V_MPEG4/ISO/AVC"), (.video, "V_MPEGH/ISO/HEVC"):
            let format: MatroskaMovie.Codec = codecID == "V_MPEG4/ISO/AVC" ? .avc : .hevc
            _ = try MatroskaVideo(codec: format, configuration: configuration)
            return format
        case (.video, "V_AV1"):
            _ = try MatroskaAV1(configuration: configuration, width: width, height: height)
            return .av1
        case (.audio, "A_AAC"):
            let audio = try MatroskaAAC(configuration: configuration)
            guard channels == nil || channels == audio.channels else { throw MatroskaIssue.audio }
            return .aac
        case (.audio, "A_FLAC"):
            let audio = try MatroskaFLAC(configuration: configuration)
            guard channels == nil || channels == audio.channels else { throw MatroskaIssue.audio }
            return .flac
        case (.audio, "A_OPUS"):
            let head = try MatroskaOpus(configuration: configuration, delay: delay)
            guard channels == nil || head.channels == channels else { throw MatroskaIssue.audio }
            return .opus
        case (.audio, "A_AC3"), (.audio, "A_EAC3"):
            guard configuration.isEmpty, channels.map({ (1...6).contains($0) }) ?? true else {
                throw MatroskaIssue.audio
            }
            return codecID == "A_AC3" ? .ac3 : .eac3
        case (.subtitle, "S_TEXT/UTF8"): return .utf8
        case (.subtitle, "S_TEXT/ASS"), (.subtitle, "S_TEXT/SSA"): return .ass
        case (.subtitle, "S_TEXT/WEBVTT"): return .webvtt
        case (.video, _): throw MatroskaIssue.video
        case (.audio, _): throw MatroskaIssue.audio
        case (.subtitle, _): throw MatroskaIssue.subtitle
        default: throw MatroskaIssue.unsupportedLayout
        }
    }
}
