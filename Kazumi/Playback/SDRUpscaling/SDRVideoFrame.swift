import CoreGraphics
import CoreVideo
import Foundation
import KazumiCore
import Metal

/// The cache exposes the original IOSurface planes. Hold both Core Video
/// wrappers and their source until the command buffer has finished reading.
@MainActor
final class SDRVideoFrame {
    private let buffer: CVReadOnlyPixelBuffer
    private let lumaPlane: CVMetalTexture
    private let chromaPlane: CVMetalTexture
    let luma: any MTLTexture
    let chroma: any MTLTexture
    let size: CGSize
    let fullRange: Bool
    let bt601: Bool
    let chromaOffset: SIMD2<Float>
    let colorSpace: CGColorSpace

    init?(buffer: CVReadOnlyPixelBuffer, cache: CVMetalTextureCache) {
        self.buffer = buffer
        var mapped: Mapping?
        buffer.withUnsafeBuffer { raw in mapped = Mapping(raw, cache: cache) }
        guard let mapped, let y = CVMetalTextureGetTexture(mapped.y), let uv = CVMetalTextureGetTexture(mapped.uv)
        else { return nil }
        lumaPlane = mapped.y
        chromaPlane = mapped.uv
        luma = y
        chroma = uv
        size = CGSize(width: y.width, height: y.height)
        fullRange = mapped.fullRange
        bt601 = mapped.bt601
        chromaOffset = mapped.chromaOffset
        colorSpace = mapped.space
    }

    private struct Mapping {
        let y: CVMetalTexture
        let uv: CVMetalTexture
        let fullRange: Bool
        let bt601: Bool
        let chromaOffset: SIMD2<Float>
        let space: CGColorSpace

        /// The YCbCr matrix converts to RGB in the source primaries. A
        /// BT.601 matrix does not by itself distinguish PAL from NTSC.
        private static func displaySpace(
            _ raw: CVPixelBuffer, primaries: String?, transfer: String?
        ) -> CGColorSpace? {
            if let declared = CVImageBufferGetColorSpace(raw)?.takeUnretainedValue() {
                guard declared.model == .rgb, !CGColorSpaceUsesITUR_2100TF(declared),
                    !CGColorSpaceUsesExtendedRange(declared)
                else { return nil }
                return declared
            }
            guard CVBufferCopyAttachment(raw, kCVImageBufferICCProfileKey, nil) == nil else { return nil }
            if let primaries, primaries != "ITU_R_709_2" {
                guard let transfer else { return nil }
                return standardDefinition[primaries]?[transfer]
            }
            return CGColorSpace(name: transfer == "sRGB" ? CGColorSpace.sRGB : CGColorSpace.itur_709)
        }

        // Synthesize only the four supported combinations, once, off the
        // per-frame path. Failure to construct a profile means native video.
        private static let standardDefinition: [String: [String: CGColorSpace]] = {
            var profiles: [String: [String: CGColorSpace]] = [:]
            for primary in ["SMPTE_C", "EBU_3213"] {
                for transfer in ["ITU_R_709_2", "sRGB"] {
                    let description: [String: String] = [
                        kCVImageBufferColorPrimariesKey as String: primary,
                        kCVImageBufferTransferFunctionKey as String: transfer,
                        kCVImageBufferYCbCrMatrixKey as String: kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String,
                    ]
                    profiles[primary, default: [:]][transfer] =
                        CVImageBufferCreateColorSpaceFromAttachments(description as CFDictionary)?.takeRetainedValue()
                }
            }
            return profiles
        }()

        init?(_ raw: CVPixelBuffer, cache: CVMetalTextureCache) {
            // Apple silicon may supply an internally compressed IOSurface.
            // Its planes are sampled directly by Metal using the same formats.
            let full: Bool
            switch CVPixelBufferGetPixelFormatType(raw) {
            case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                kCVPixelFormatType_Lossless_420YpCbCr8BiPlanarVideoRange,
                kCVPixelFormatType_Lossy_420YpCbCr8BiPlanarVideoRange:
                full = false
            case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelFormatType_Lossless_420YpCbCr8BiPlanarFullRange,
                kCVPixelFormatType_Lossy_420YpCbCr8BiPlanarFullRange:
                full = true
            default:
                return nil
            }
            let width = CVPixelBufferGetWidth(raw)
            let height = CVPixelBufferGetHeight(raw)
            let size = CGSize(width: width, height: height)
            guard SDRScalePlan.supports(size), CVPixelBufferGetPlaneCount(raw) == 2,
                CVPixelBufferGetIOSurface(raw) != nil,
                CVImageBufferGetCleanRect(raw) == CGRect(origin: .zero, size: size),
                CVImageBufferGetDisplaySize(raw) == size
            else { return nil }

            // Recheck the decoder's attachments on each frame. HLS may change
            // dimensions, transfer function, chroma siting or range mid-stream.
            func tag(_ key: CFString) -> String? { CVBufferCopyAttachment(raw, key, nil) as? String }
            let transfer = tag(kCVImageBufferTransferFunctionKey)
            let matrix = tag(kCVImageBufferYCbCrMatrixKey)
            let primaries = tag(kCVImageBufferColorPrimariesKey)
            let siting = tag(kCVImageBufferChromaLocationTopFieldKey)
            let fields = CVBufferCopyAttachment(raw, kCVImageBufferFieldCountKey, nil) as? Int
            guard fields == nil || fields == 1,
                CVBufferCopyAttachment(raw, kCVImageBufferMasteringDisplayColorVolumeKey, nil) == nil,
                CVBufferCopyAttachment(raw, kCVImageBufferContentLightLevelInfoKey, nil) == nil,
                transfer == nil || transfer == "ITU_R_709_2" || transfer == "sRGB",
                matrix == nil || matrix == "ITU_R_709_2" || matrix == "ITU_R_601_4",
                primaries == nil || primaries == "ITU_R_709_2" || primaries == "SMPTE_C" || primaries == "EBU_3213",
                siting == nil || siting == "Left" || siting == "Center" || siting == "TopLeft",
                let space = Self.displaySpace(raw, primaries: primaries, transfer: transfer)
            else { return nil }

            func plane(_ index: Int, _ type: MTLPixelFormat) -> CVMetalTexture? {
                var texture: CVMetalTexture?
                let result = CVMetalTextureCacheCreateTextureFromImage(
                    nil, cache, raw, nil, type, width >> index, height >> index, index, &texture)
                return result == kCVReturnSuccess ? texture : nil
            }
            guard let luma = plane(0, .r8Unorm), let chroma = plane(1, .rg8Unorm) else { return nil }
            y = luma
            uv = chroma
            fullRange = full
            bt601 = matrix == "ITU_R_601_4" || (matrix == nil && height <= 576)
            chromaOffset = SIMD2(siting == "Center" ? 0 : 0.5, siting == "TopLeft" ? 0.5 : 0)
            self.space = space
        }
    }
}
