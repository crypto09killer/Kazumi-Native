import AVFoundation
import KazumiCore

/// The host already knows which item it authorized. Never resolve the URL
/// again, choose a different HLS rendition or create another player.
enum SDRVideoSource {
    case localFile
    case hls

    @MainActor
    func frameRate(for item: AVPlayerItem) async -> Double? {
        guard item.status == .readyToPlay, item.videoComposition == nil,
            let asset = item.asset as? AVURLAsset, asset.url.isFileURL == (self == .localFile),
            (try? await asset.load(.hasProtectedContent)) == false
        else { return nil }
        do {
            switch self {
            case .localFile:
                let tracks = try await asset.loadTracks(withMediaType: .video)
                guard tracks.count == 1, let track = tracks.first else { return nil }
                let (size, transform, rate, flags) = try await track.load(
                    .naturalSize, .preferredTransform, .nominalFrameRate, .mediaCharacteristics)
                guard transform.isIdentity, SDRScalePlan.supports(size),
                    !flags.contains(.containsHDRVideo), !flags.contains(.containsAlphaChannel)
                else { return nil }
                return Double(rate)
            case .hls:
                // A single media playlist can omit both variants and FRAME-RATE.
                // Hardware formats and attachments are checked again for every frame.
                let variants = try await asset.load(.variants).compactMap(\.videoAttributes)
                let size = item.presentationSize
                guard variants.allSatisfy({ $0.videoRange == .sdr }) else { return nil }
                if size != .zero && !SDRScalePlan.supports(size) {
                    // Remain dormant until AVPlayer chooses a low rendition.
                    return variants.contains { SDRScalePlan.supports($0.presentationSize) } ? 60 : nil
                }
                let matching = variants.filter { $0.presentationSize == size || $0.presentationSize == .zero }
                if let fps = matching.compactMap(\.nominalFrameRate).max() { return fps }
                for track in item.tracks where track.isEnabled {
                    if let media = track.assetTrack, media.mediaType == .video,
                        let fps = try? await media.load(.nominalFrameRate), fps > 0
                    {
                        return Double(fps)
                    }
                }
                // Start with at most sixty queries while measuring real PTS.
                // No query triggers a GPU pass without a new frame.
                return 60
            }
        } catch {
            return nil
        }
    }

    static func output() -> AVPlayerItemVideoOutput {
        // Let the decoder choose its native format. Forcing 8-bit output
        // here could hide an HDR switch or require a conversion.
        let attributes = CVPixelBufferAttributes(rawAttributes: [
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Int](),
        ])
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: attributes)
        output.suppressesPlayerRendering = false
        return output
    }
}
