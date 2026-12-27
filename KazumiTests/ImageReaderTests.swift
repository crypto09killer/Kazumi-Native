import ImageIO
import KazumiCore
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import Kazumi

@MainActor
final class ImageReaderTests: XCTestCase {
    func testRedrawRemovesImageMetadataAndReadsTitle() async throws {
        let size = CGSize(width: 1600, height: 800)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ("KAZUMI" as NSString).draw(
                at: CGPoint(x: 240, y: 240),
                withAttributes: [
                    .foregroundColor: UIColor.black, .font: UIFont.systemFont(ofSize: 200, weight: .bold),
                ])
        }
        let input = NSMutableData()
        let output = try XCTUnwrap(
            CGImageDestinationCreateWithData(input, UTType.jpeg.identifier as CFString, 1, nil))
        let properties: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 45, kCGImagePropertyGPSLatitudeRef: "N"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: "fixture-only-name"],
        ]
        CGImageDestinationAddImage(output, try XCTUnwrap(image.cgImage), properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(output))
        let original = try XCTUnwrap(CGImageSourceCreateWithData(input, nil))
        let sourceInfo = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(original, 0, nil) as? [CFString: Any])
        XCTAssertNotNil(sourceInfo[kCGImagePropertyGPSDictionary])
        let jpeg = try await ScreenshotReader.prepare(input as Data)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let info = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertNil(info[kCGImagePropertyGPSDictionary])
        XCTAssertNil((info[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFArtist])
        XCTAssertEqual(info[kCGImagePropertyPixelWidth] as? Int, 1280)
        let words = try await ScreenshotReader.suggestions(jpeg)
        XCTAssertTrue(words.contains(where: { $0.uppercased().contains("KAZUMI") }))
    }
}
