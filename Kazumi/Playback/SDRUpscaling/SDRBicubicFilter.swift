import Foundation
import KazumiCore
import Metal

/// Encode into the caller's command buffer. Alternate filters may add more
/// compute passes, but never schedule frames, present the drawable or commit.
@MainActor
protocol SDRComputeFilter {
    func encode(
        frame: SDRVideoFrame, plan: SDRScalePlan, into output: any MTLTexture, on command: any MTLCommandBuffer
    ) -> Bool
}

struct SDRBicubicFilter: SDRComputeFilter {
    private let pipeline: any MTLComputePipelineState

    /// Compile only on demand. Keep the same optional module buildable without
    /// installing a standalone Metal compiler on every contributor's Mac.
    nonisolated init?(device: any MTLDevice) async {
        guard let library = try? await device.makeLibrary(source: Self.shader, options: nil),
            let function = library.makeFunction(name: "scaleSDR"),
            let state = try? await device.makeComputePipelineState(function: function)
        else { return nil }
        pipeline = state
    }

    func encode(
        frame: SDRVideoFrame, plan: SDRScalePlan, into output: any MTLTexture, on command: any MTLCommandBuffer
    ) -> Bool {
        guard output.pixelFormat == .bgra8Unorm, output.width == Int(plan.drawable.width),
            output.height == Int(plan.drawable.height), let encoder = command.makeComputeCommandEncoder()
        else { return false }
        let rect = plan.picture
        var picture = SIMD4<Float>(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
        var color = SIMD4<Float>(
            frame.fullRange ? 1 : 0, frame.bt601 ? 1 : 0, frame.chromaOffset.x, frame.chromaOffset.y)
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(frame.luma, index: 0)
        encoder.setTexture(frame.chroma, index: 1)
        encoder.setTexture(output, index: 2)
        encoder.setBytes(&picture, length: MemoryLayout.size(ofValue: picture), index: 0)
        encoder.setBytes(&color, length: MemoryLayout.size(ofValue: color), index: 1)
        let w = pipeline.threadExecutionWidth
        let h = min(8, pipeline.maxTotalThreadsPerThreadgroup / w)
        encoder.dispatchThreads(
            MTLSize(width: output.width, height: output.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
        encoder.endEncoding()
        return true
    }

    // Catmull-Rom luma reconstruction. Combining the two inner taps with
    // bilinear filtering reduces the 4 x 4 neighborhood to nine texture reads.
    private nonisolated static let shader = """
        #include <metal_stdlib>
        using namespace metal;

        constexpr sampler linearSampler(coord::pixel, address::clamp_to_edge, filter::linear);

        inline float cubic(texture2d<float> image, float2 p) {
            float2 base = floor(p - 0.5f) + 0.5f;
            float2 t = p - base;
            float2 a = -0.5f * t * (1.0f - t) * (1.0f - t);
            float2 d = -0.5f * t * t * (1.0f - t);
            float2 c = t * (0.5f + t * (2.0f - 1.5f * t));
            float2 mid = 1.0f - a - d;
            float2 center = base + c / mid;
            float3 x(base.x - 1.0f, center.x, base.x + 2.0f);
            float3 y(base.y - 1.0f, center.y, base.y + 2.0f);
            float3 wx(a.x, mid.x, d.x);
            float3 wy(a.y, mid.y, d.y);
            float value = 0.0f;
            for (int j = 0; j < 3; ++j) {
                float row = 0.0f;
                for (int i = 0; i < 3; ++i) {
                    row += wx[i] * image.sample(linearSampler, float2(x[i], y[j])).r;
                }
                value += wy[j] * row;
            }
            return value;
        }

        kernel void scaleSDR(texture2d<float> luma [[texture(0)]],
                             texture2d<float> chroma [[texture(1)]],
                             texture2d<float, access::write> target [[texture(2)]],
                             constant float4 &picture [[buffer(0)]],
                             constant float4 &color [[buffer(1)]],
                             uint2 gid [[thread_position_in_grid]]) {
            float2 uv = (float2(gid) + 0.5f - picture.xy) / picture.zw;
            if (any(uv < 0.0f) || any(uv >= 1.0f)) {
                target.write(float4(0, 0, 0, 1), gid);
                return;
            }
            float2 p = uv * float2(luma.get_width(), luma.get_height());
            float y = cubic(luma, p);
            float2 cbcr = chroma.sample(linearSampler, (p + color.zw) * 0.5f).rg - 128.0f / 255.0f;
            if (color.x == 0.0f) {
                y = (y - 16.0f / 255.0f) * (255.0f / 219.0f);
                cbcr *= 255.0f / 224.0f;
            }
            float3 delta = color.y == 1.0f
                ? float3(1.402f * cbcr.y, dot(cbcr, float2(-0.344136f, -0.714136f)), 1.772f * cbcr.x)
                : float3(1.5748f * cbcr.y, dot(cbcr, float2(-0.187324f, -0.468124f)), 1.8556f * cbcr.x);
            target.write(float4(saturate(y + delta), 1.0f), gid);
        }
        """
}
