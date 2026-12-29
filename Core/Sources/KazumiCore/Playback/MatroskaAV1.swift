import Foundation

/// AV1 in Matroska uses an AV1CodecConfigurationRecord and low-overhead OBUs.
/// This path only advertises the Main profile, 8/10-bit 4:2:0. The platform
/// adapter additionally checks its hardware decoder before staging the movie.
public struct MatroskaAV1: Sendable {
    public let configuration: Data
    public let width: Int
    public let height: Int
    public let bits: Int

    public init(configuration: Data, width: Int, height: Int) throws {
        guard (4...(1 << 20)).contains(configuration.count),
            (1...8192).contains(width), (1...8192).contains(height)
        else { throw MatroskaIssue.video }
        let b = Array(configuration.prefix(4))
        guard b[0] == 0x81, b[1] >> 5 == 0, b[2] & 0x3c == 0x0c, b[2] & 3 != 3,
            b[3] & 0xe0 == 0, b[3] & 0x10 != 0 || b[3] == 0
        else { throw MatroskaIssue.video }
        if configuration.count > 4 {
            let units = try Self.units(configuration.dropFirst(4))
            guard units.first?.type == 1, units.dropFirst().allSatisfy({ $0.type == 5 }) else {
                throw MatroskaIssue.video
            }
        }
        self.configuration = configuration
        self.width = width
        self.height = height
        bits = b[2] & 0x40 == 0 ? 8 : 10
    }

    private struct Unit {
        let type: Int
        let start: Int
        let payload: Range<Int>
        let sized: Bool
    }

    private static func units(_ data: Data) throws -> [Unit] {
        var p = data.startIndex
        let end = data.endIndex
        var result: [Unit] = []
        func byte() throws -> Int {
            guard p < end else { throw MatroskaIssue.video }
            defer { p += 1 }
            return Int(data[p])
        }
        while p < end {
            let first = p
            let header = try byte()
            let type = header >> 3 & 15
            guard header & 0x81 == 0, (1...8).contains(type) || type == 15, result.count < 8192 else {
                throw MatroskaIssue.video
            }
            if header & 4 != 0 {
                // A single spatial layer only.
                guard try byte() & 31 == 0 else { throw MatroskaIssue.video }
            }
            let sized = header & 2 != 0
            var n = end - p
            if sized {
                n = 0
                for index in 0..<8 {
                    let b = try byte()
                    n |= (b & 127) << (7 * index)
                    if b < 128 { break }
                    guard index < 7 else { throw MatroskaIssue.video }
                }
            }
            guard n <= end - p, n > 0 || type == 2 || type == 15, type != 2 || n == 0 else {
                throw MatroskaIssue.video
            }
            result.append(Unit(type: type, start: first, payload: p..<(p + n), sized: sized))
            p += n
        }
        return result
    }

    /// ISO BMFF samples omit temporal delimiters. Add a length to an unsized
    /// final OBU, without decoding or changing the compressed frame.
    public func sample(_ packet: Data, first: Bool) throws -> Data {
        let units = try Self.units(packet)
        guard let frame = units.firstIndex(where: { $0.type == 3 || $0.type == 6 }),
            !first || configuration.count > 4 || units[..<frame].contains(where: { $0.type == 1 })
        else { throw MatroskaIssue.video }
        if units.allSatisfy({ $0.sized && $0.type != 2 }) { return packet }
        var data = Data()
        for unit in units where unit.type != 2 {
            if unit.sized {
                data.append(packet[unit.start..<unit.payload.upperBound])
                continue
            }
            data.append(packet[unit.start] | 2)
            data.append(packet[(unit.start + 1)..<unit.payload.lowerBound])
            var count = unit.payload.count
            repeat {
                let value = UInt8(count & 127)
                count >>= 7
                data.append(count == 0 ? value : value | 128)
            } while count > 0
            data.append(packet[unit.payload])
        }
        return data
    }
}
