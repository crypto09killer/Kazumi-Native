import AVFoundation
import Foundation
import KazumiCore
import VideoToolbox

extension MatroskaRemux {
    static func requireDeviceSupport(_ report: MatroskaInspection) throws {
        for track in report.kept where track.codecID == "V_AV1" {
            guard VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) else {
                throw MatroskaIssue.file(
                    report.fileName, track.summary + "\n" + MatroskaIssue.unsupportedDevice.localizedDescription)
            }
        }
    }

    static func av1Format(_ config: MatroskaAV1) throws -> CMFormatDescription {
        guard VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) else { throw MatroskaIssue.unsupportedDevice }
        let extensions = [
            kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String: ["av1C": config.configuration]
        ]
        var result: CMVideoFormatDescription?
        let status = CMVideoFormatDescriptionCreate(
            allocator: kCFAllocatorDefault, codecType: kCMVideoCodecType_AV1, width: Int32(config.width),
            height: Int32(config.height), extensions: extensions as CFDictionary, formatDescriptionOut: &result)
        guard status == noErr, let result else { throw MatroskaIssue.video }
        return result
    }
}

/// Decode one Opus packet at a time, with continuous predictor state. Use
/// Apple Lossless in the playback copy so the system can select the track
/// without depending on whether the MP4 player recognizes an Opus sample entry.
final class MatroskaOpusDecoder {
    private let header: MatroskaOpus
    private let input: AVAudioFormat
    private let pcm: AVAudioFormat
    private let converter: AVAudioConverter
    private let gain: Float
    private var trim: MatroskaOpus.Trim
    var format: CMFormatDescription { pcm.formatDescription }
    var settings: [String: Any] {
        [AVFormatIDKey: kAudioFormatAppleLossless, AVSampleRateKey: 48_000,
         AVNumberOfChannelsKey: header.channels, AVEncoderBitDepthHintKey: 24]
    }

    init(_ track: MatroskaMovie.Track) throws {
        let header = try MatroskaOpus(configuration: track.configuration, delay: track.codecDelay)
        var description = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: 0, mBytesPerFrame: 0, mChannelsPerFrame: UInt32(header.channels),
            mBitsPerChannel: 0, mReserved: 0)
        guard let input = AVAudioFormat(streamDescription: &description),
            let pcm = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000,
                                    channels: UInt32(header.channels), interleaved: true),
            let converter = AVAudioConverter(from: input, to: pcm)
        else { throw MatroskaIssue.audio }
        self.header = header
        self.input = input
        self.pcm = pcm
        self.converter = converter
        gain = pow(10, Float(header.gain) / (20 * 256))
        trim = try MatroskaOpus.Trim(header: header, start: track.trimStart, end: track.trimEnd)
    }

    struct Chunk {
        let data: Data
        let frames: Int
        let offset: Int
    }

    func decode(_ packet: Data, samples: Int, last: Bool) throws -> Chunk? {
        let compressed = AVAudioCompressedBuffer(format: input, packetCapacity: 1, maximumPacketSize: packet.count)
        packet.copyBytes(to: compressed.data.assumingMemoryBound(to: UInt8.self), count: packet.count)
        compressed.byteLength = UInt32(packet.count)
        compressed.packetCount = 1
        guard let desc = compressed.packetDescriptions,
            let buffer = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: AVAudioFrameCount(samples))
        else { throw MatroskaIssue.audio }
        desc.pointee = AudioStreamPacketDescription(
            mStartOffset: 0, mVariableFramesInPacket: UInt32(samples), mDataByteSize: UInt32(packet.count))
        var sent = false
        var error: NSError?
        let result = converter.convert(to: buffer, error: &error) { _, status in
            if sent { status.pointee = .noDataNow; return nil }
            sent = true
            status.pointee = .haveData
            return compressed
        }
        guard sent, result != .error else { throw MatroskaIssue.audio }
        guard let window = try trim.take(samples: samples, decoded: Int(buffer.frameLength), last: last) else {
            return nil
        }
        guard let source = buffer.floatChannelData?[0] else { throw MatroskaIssue.audio }
        let count = window.range.count
        let start = source.advanced(by: window.range.lowerBound * header.channels)
        let values = count * header.channels
        if header.gain != 0 {
            for index in 0..<values {
                start[index] = min(1, max(-1, start[index] * gain))
            }
        }
        return Chunk(data: Data(bytes: start, count: values * MemoryLayout<Float>.size),
                     frames: count, offset: window.offset)
    }
}
