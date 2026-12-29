import Foundation

/// RFC 9559. Inspection and indexing share one parser. Inspection exits once
/// it has the track table. Indexing reads packet boundaries in the private copy.
public struct MatroskaMovie: Sendable {
    public enum Codec: Sendable { case avc, hevc, av1, aac, flac, opus, ac3, eac3, utf8, ass, webvtt }

    public struct Packet: Sendable {
        public let offset: Int
        public let size: Int
        public let time: Int64
        public let duration: Int64
        public let sync: Bool
    }

    public struct Track: Sendable {
        public let codec: Codec
        public let language: String?
        public let name: String?
        public let isDefault: Bool
        public let configuration: Data
        public let packets: [Packet]
        public internal(set) var number = 0
        public internal(set) var width = 0
        public internal(set) var height = 0
        public internal(set) var codecDelay: Int64 = 0
        public internal(set) var trimStart: Int64 = 0
        public internal(set) var trimEnd: Int64 = 0
    }

    public let video: Track
    public let audio: [Track]
    public let subtitles: [Track]
    public let origin: Int64

    public static func inspect(file: URL) throws -> MatroskaInspection {
        let scan = try Indexer(file: file)
        try scan.parse(inspectionOnly: true)
        return scan.inspection
    }

    public init(file: URL, skippingTracks: Set<Int> = [], expected: MatroskaInspection? = nil) throws {
        let scan = try Indexer(file: file)
        try scan.parse(inspectionOnly: false, skipping: skippingTracks, expected: expected)
        let tracks = try scan.order.map { try $0.complete() }
        let pictures = tracks.filter { [.avc, .hevc, .av1].contains($0.codec) }
        guard pictures.count == 1, let video = pictures.first else { throw MatroskaIssue.video }
        guard let initial = video.packets.first, initial.sync, !video.packets.contains(where: { $0.time < initial.time })
        else { throw MatroskaIssue.openGOP }
        self.video = video
        audio = tracks.filter { [.aac, .flac, .opus, .ac3, .eac3].contains($0.codec) }
        subtitles = tracks.filter { [.utf8, .ass, .webvtt].contains($0.codec) }
        origin = ([video] + audio).compactMap { $0.packets.first?.time }.min() ?? 0
    }

    private final class Stream {
        let header: MatroskaTrackHeader
        let codec: Codec
        let duration: Int64
        var packets: [Packet] = []
        var trimStart: Int64 = 0
        var trimEnd: Int64 = 0

        init(header: MatroskaTrackHeader, codec: Codec) throws {
            self.header = header
            self.codec = codec
            if codec == .flac {
                let audio = try MatroskaFLAC(configuration: header.configuration)
                duration = Int64(audio.blockSize) * 1_000_000_000 / Int64(audio.frequency)
            } else {
                duration = header.duration
            }
        }

        func complete() throws -> Track {
            guard !packets.isEmpty else { throw MatroskaIssue.invalidFile }
            return Track(
                codec: codec, language: header.languageTag ?? header.language, name: header.name,
                isDefault: header.isDefault, configuration: header.configuration, packets: packets,
                number: header.number, width: header.width, height: header.height,
                codecDelay: header.delay, trimStart: trimStart, trimEnd: trimEnd)
        }
    }

    private final class Indexer {
        typealias Element = MatroskaReader.Element
        let reader: MatroskaReader
        let fileName: String
        var order: [Stream] = []
        var tracks: [Int: Stream] = [:]
        var ids = Set<Int>()
        var items: [MatroskaInspection.Item] = []
        var scale = 1_000_000
        var total = 0
        var metadata = 0

        init(file: URL) throws {
            reader = try MatroskaReader(url: file)
            fileName = MatroskaInspection.Item.singleLine(file.lastPathComponent)
        }

        var inspection: MatroskaInspection {
            MatroskaInspection(fileName: fileName, tracks: items, fileSize: reader.size)
        }

        private struct HeaderComplete: Error {}

        func parse(inspectionOnly: Bool, skipping: Set<Int> = [], expected: MatroskaInspection? = nil) throws {
            try Task.checkCancellation()
            var valid = false
            var segment: Range<Int>?
            try reader.elements(in: 0..<reader.size) { element in
                switch element.id {
                case 0x1A45DFA3:
                    guard !valid, element.size < 16_384 else { throw MatroskaIssue.invalidFile }
                    try reader.elements(in: element.payload) { part in
                        if part.id == 0x4282 { valid = try reader.text(part) == "matroska" }
                    }
                case 0x18538067:
                    guard valid, segment == nil else { throw MatroskaIssue.unsupportedLayout }
                    segment = element.payload
                default: break
                }
            }
            guard valid, let segment else { throw MatroskaIssue.invalidFile }
            var clusters: [Range<Int>] = []
            var hasTracks = false
            do {
                try reader.elements(in: segment) { element in
                    switch element.id {
                    case 0x1549A966:
                        try reader.elements(in: element.payload) { field in
                            if field.id == 0x2AD7B1 {
                                scale = try reader.integer(field)
                                guard (1...1_000_000_000).contains(scale) else { throw MatroskaIssue.timing }
                            }
                        }
                    case 0x1654AE6B:
                        guard !hasTracks else { throw MatroskaIssue.invalidFile }
                        hasTracks = true
                        try reader.elements(in: element.payload) { track in
                            if track.id == 0xAE { try add(track, inspectionOnly: inspectionOnly) }
                        }
                        if inspectionOnly { throw HeaderComplete() }
                    case 0x1F43B675:
                        // Never walk an entire movie looking for a missing header.
                        if inspectionOnly { throw MatroskaIssue.unsupportedLayout }
                        guard clusters.count < 150_000 else { throw MatroskaIssue.resourceLimit }
                        clusters.append(element.payload)
                    default: break
                    }
                }
            } catch is HeaderComplete {}
            guard !items.isEmpty else { throw MatroskaIssue.invalidFile }
            if inspectionOnly { return }
            if let expected, !expected.matches(inspection) { throw MatroskaIssue.selectionChanged }
            if skipping.isEmpty, expected == nil, let first = inspection.incompatible.first?.issue { throw first }
            try inspection.validate(skippingTracks: skipping)
            guard !clusters.isEmpty else { throw MatroskaIssue.invalidFile }
            for cluster in clusters { try readCluster(cluster) }
        }

        func add(_ track: Element, inspectionOnly: Bool) throws {
            guard ids.count < 24 else { throw MatroskaIssue.resourceLimit }
            var h = MatroskaTrackHeader()
            var seen = Set<Int>()
            try reader.elements(in: track.payload) { field in
                if [0xd7, 0x83, 0xb9, 0x86, 0x63a2, 0x56aa, 0x73c5].contains(field.id),
                    !seen.insert(field.id).inserted { throw MatroskaIssue.invalidFile }
                switch field.id {
                case 0xD7: h.number = try reader.integer(field)
                case 0x73C5: h.identity = try reader.read(field.payload.lowerBound, count: field.size, limit: 8)
                case 0x83: h.type = try reader.integer(field)
                case 0xB9: h.enabled = try reader.integer(field) != 0
                case 0x88: h.isDefault = try reader.integer(field) != 0
                case 0x86: h.codecID = try reader.text(field)
                case 0x536E: h.name = try reader.text(field).nonEmpty
                case 0x22B59C: h.language = try reader.text(field).nonEmpty
                case 0x22B59D: h.languageTag = try reader.text(field).nonEmpty
                case 0x63A2:
                    metadata += field.size
                    guard metadata <= 4 << 20 else { throw MatroskaIssue.resourceLimit }
                    h.configuration = try reader.read(field.payload.lowerBound, count: field.size, limit: 1 << 20)
                case 0x23E383:
                    h.duration = Int64(try reader.integer(field))
                    guard h.duration <= 60_000_000_000 else { throw MatroskaIssue.timing }
                case 0x6D80: h.encoded = true
                case 0x23314F, 0x537F, 0x6FAB: h.unsupported = true
                case 0x56AA: h.delay = Int64(try reader.integer(field))
                case 0xE0:
                    try reader.elements(in: field.payload) { info in
                        if info.id == 0xb0 { h.width = try reader.integer(info) }
                        if info.id == 0xba { h.height = try reader.integer(info) }
                    }
                case 0xE1:
                    try reader.elements(in: field.payload) { info in
                        if info.id == 0x9f { h.channels = try reader.integer(info) }
                    }
                default: break
                }
            }
            guard h.number > 0, ids.insert(h.number).inserted, !h.codecID.isEmpty, h.type > 0 else {
                throw MatroskaIssue.invalidFile
            }
            guard h.enabled else { items.append(h.item(issue: nil)); return }
            do {
                let codec = try h.codec()
                if !inspectionOnly {
                    let stream = try Stream(header: h, codec: codec)
                    tracks[h.number] = stream
                    order.append(stream)
                }
                items.append(h.item(issue: nil))
            } catch let issue as MatroskaIssue {
                items.append(h.item(issue: issue))
            }
        }

        func nanoseconds(_ ticks: Int) throws -> Int64 {
            let (result, overflow) = Int64(ticks).multipliedReportingOverflow(by: Int64(scale))
            guard !overflow, (-60_000_000_000...604_800_000_000_000).contains(result) else {
                throw MatroskaIssue.timing
            }
            return result
        }

        func readCluster(_ payload: Range<Int>) throws {
            var start: Int?
            try reader.elements(in: payload) { item in
                switch item.id {
                case 0xE7:
                    guard start == nil else { throw MatroskaIssue.invalidFile }
                    start = try reader.integer(item)
                    guard let start, start <= 604_800_000_000_000 else { throw MatroskaIssue.timing }
                case 0xA3:
                    try block(item, base: start, duration: 0, sync: nil)
                case 0xA0:
                    var frame: Element?, duration: Int64 = 0, sync = true
                    var padding: Int64?
                    var codecState = false
                    try reader.elements(in: item.payload) { child in
                        switch child.id {
                        case 0xA1:
                            guard frame == nil else { throw MatroskaIssue.invalidFile }
                            frame = child
                        case 0x9B: duration = try nanoseconds(reader.integer(child))
                        case 0xFB: sync = false
                        case 0xA4: codecState = true
                        case 0x75A2:
                            guard padding == nil else { throw MatroskaIssue.timing }
                            padding = try reader.signed(child)
                        default: break
                        }
                    }
                    guard let frame else { throw MatroskaIssue.invalidFile }
                    try block(frame, base: start, duration: duration, sync: sync,
                              padding: padding ?? 0, codecState: codecState)
                case 0xAF: throw MatroskaIssue.encoded
                default: break
                }
            }
        }

        func block(
            _ element: Element, base: Int?, duration: Int64, sync: Bool?,
            padding: Int64 = 0, codecState: Bool = false
        ) throws {
            guard let base else { throw MatroskaIssue.timing }
            var position = element.payload.lowerBound
            let end = element.payload.upperBound
            let id = try reader.variable(at: &position, until: end).value
            guard ids.contains(id) else { throw MatroskaIssue.invalidFile }
            guard let stream = tracks[id] else { return }
            guard !codecState else { throw MatroskaIssue.unsupportedLayout }
            // A pad at the end is legal only on the final block. Refuse edits
            // inside the stream instead of shifting the rest of the audio.
            guard stream.trimEnd == 0 else { throw MatroskaIssue.timing }
            if padding != 0 {
                guard stream.header.kind == .audio, (-1_000_000_000...1_000_000_000).contains(padding) else {
                    throw MatroskaIssue.timing
                }
                if padding < 0 {
                    guard stream.packets.isEmpty else { throw MatroskaIssue.timing }
                    stream.trimStart = -padding
                } else {
                    stream.trimEnd = padding
                }
            }
            let high = try reader.byte(at: &position, until: end)
            let low = try reader.byte(at: &position, until: end)
            let relative = Int16(bitPattern: UInt16(high) << 8 | UInt16(low))
            let flags = try reader.byte(at: &position, until: end)
            var time = try nanoseconds(base + Int(relative))
            guard flags & 0x08 == 0 else { throw MatroskaIssue.unsupportedLayout }
            let mode = Int(flags >> 1 & 3)
            let sizes = try reader.frameSizes(at: &position, until: end, mode: mode)
            total += sizes.count
            guard total <= 2_000_000 else { throw MatroskaIssue.resourceLimit }
            var step = duration > 0 ? duration / Int64(sizes.count) : stream.duration
            if sizes.count > 1 {
                guard stream.header.kind == .audio else { throw MatroskaIssue.unsupportedLayout }
                if stream.codec == .flac {
                    step = stream.duration
                } else if stream.codec == .aac && step == 0 {
                    let aac = try MatroskaAAC(configuration: stream.header.configuration)
                    step = 1_024_000_000_000 / Int64(aac.frequency)
                }
            }
            for size in sizes {
                if sizes.count > 1 && stream.codec == .opus {
                    let bytes = try reader.read(position, count: min(size, 2), limit: 2)
                    let samples = try MatroskaOpus.samples(prefix: bytes)
                    step = Int64(samples) * 1_000_000_000 / 48_000
                } else if sizes.count > 1 && (stream.codec == .ac3 || stream.codec == .eac3) {
                    let bytes = try reader.read(position, count: min(size, 8), limit: 8)
                    let frame = try MatroskaDolby(codec: stream.codec, prefix: bytes, packetSize: size)
                    step = Int64(frame.samples) * 1_000_000_000 / Int64(frame.frequency)
                }
                guard time <= 604_800_000_000_000 else { throw MatroskaIssue.timing }
                stream.packets.append(Packet(
                    offset: position, size: size, time: time, duration: step,
                    sync: sync ?? (flags & 0x80 != 0)))
                position += size
                time += step
            }
        }
    }
}
