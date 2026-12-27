// Generate a soft-edged K mask using the same 30° and 90° lines as the folded triangle.
// Pixel RGB is constant. Icon Composer supplies the appearance-specific fill.
import AppKit
import Foundation

enum LightError: Error { case bitmap, arguments }

let arguments = CommandLine.arguments
guard arguments.count >= 2 else { throw LightError.arguments }

func argument(_ index: Int, _ defaultValue: Double) -> Double {
    arguments.count > index ? Double(arguments[index]) ?? defaultValue : defaultValue
}

let stem = argument(2, 288)
let span = argument(3, 328)
let blur = argument(4, 31)
let opacity = argument(5, 0.34)
let diffuse = argument(6, 0.70)
let size = 1024
let slope = sqrt(3.0) * 0.5

func fade(_ t: Double) -> Double {
    let value = min(1, max(0, t))
    return 1 - value * value * (3 - 2 * value)
}

func profile(_ normal: Double, _ axial: Double, _ from: Double, _ to: Double) -> Double {
    let distance = max(0, (axial - from) / (to - from))
    guard distance < 1 else { return 0 }
    let width = blur * (0.85 + diffuse * distance)
    let u = normal / width
    return opacity * exp(-0.5 * u * u) * fade(distance)
}

guard
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bitmapFormat: .alphaNonpremultiplied, bytesPerRow: size * 4, bitsPerPixel: 32
    ), let pixels = bitmap.bitmapData
else { throw LightError.bitmap }
for row in 0..<size {
    let y = abs(Double(row) + 0.5 - 512)
    for column in 0..<size {
        let x = Double(column) + 0.5 - stem
        let vertical = profile(x, y, span - 90, 470)
        let axis = slope * x + 0.5 * y
        let wing = profile(slope * y - 0.5 * x, axis, span, 734) * fade((span - axis) / 128)
        let alpha = max(vertical, wing) * fade((abs(x + stem - 512) - 398) / 75)
        let index = (row * size + column) * 4
        pixels[index] = 91
        pixels[index + 1] = 134
        pixels[index + 2] = 214
        pixels[index + 3] = UInt8(clamping: Int((alpha * 255).rounded()))
    }
}
guard let png = bitmap.representation(using: .png, properties: [:]) else { throw LightError.bitmap }
try png.write(to: URL(filePath: arguments[1]), options: .atomic)
