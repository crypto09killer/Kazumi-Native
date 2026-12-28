import UIKit
import XCTest
@testable import Kazumi

@MainActor final class HomeIconTests: XCTestCase {
    private final class Service: HomeIconService {
        var supportsAlternateIcons = true
        var alternateIconName: String?
        var failure = false
        var applyChanges = true
        var requests: [String?] = []
        var beforeChange: (@MainActor () async -> Void)?

        func setAlternateIconName(_ name: String?) async throws {
            requests.append(name)
            if requests.count == 1 { await beforeChange?() }
            if failure { throw CocoaError(.userCancelled) }
            if applyChanges { alternateIconName = name }
        }
    }

    func testCompiledIconDeclarationsAndPreviews() throws {
        let declaration = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let main = try XCTUnwrap(declaration["CFBundlePrimaryIcon"] as? [String: Any])
        XCTAssertEqual(main["CFBundleIconName"] as? String, "Kazumi")
        let choices = try XCTUnwrap(declaration["CFBundleAlternateIcons"] as? [String: [String: Any]])
        let names = HomeIcon.allCases.compactMap(\.alternateName)
        XCTAssertEqual(Set(names), ["KazumiOcean", "KazumiTeal", "KazumiIndigo"])
        XCTAssertEqual(Set(choices.keys), Set(names))
        XCTAssertEqual(HomeIcon.allCases.count, 4)
        let launch = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UILaunchScreen") as? [String: Any])
        XCTAssertEqual(launch["UIImageName"] as? String, HomeIcon.amber.launch)
        XCTAssertNil(HomeIcon.amber.alternateName)
        for icon in HomeIcon.allCases {
            if let name = icon.alternateName {
                XCTAssertEqual(choices[name]?["CFBundleIconName"] as? String, icon.assetName)
            }
            let light = try XCTUnwrap(UIImage(named: icon.daylight))
            let dark = try XCTUnwrap(UIImage(named: icon.night))
            XCTAssertEqual(light.size, CGSize(width: 60, height: 60))
            XCTAssertEqual(light.size, dark.size)
            XCTAssertNotEqual(light.pngData(), dark.pngData())
            let mark = try XCTUnwrap(UIImage(named: icon.launch))
            let width: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 116 : 92
            XCTAssertEqual(mark.size, CGSize(width: width, height: width))
        }
    }

    func testLaunchAssetsContainOnlyTheFoldAndTheLightFadesBeforeThePage() throws {
        for icon in HomeIcon.allCases {
            for style in [UIUserInterfaceStyle.light, .dark] {
                let image = try XCTUnwrap(
                    UIImage(
                        named: icon.launch, in: .main, compatibleWith: UITraitCollection(userInterfaceStyle: style))?
                        .cgImage)
                let sample = try XCTUnwrap(
                    CGContext(
                        data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                            | CGBitmapInfo.byteOrder32Big.rawValue))
                sample.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
                let pixels = try XCTUnwrap(sample.data).assumingMemoryBound(to: UInt8.self)
                func alpha(_ x: Int, _ y: Int) -> UInt8 { pixels[(y * 32 + x) * 4 + 3] }
                XCTAssertEqual(alpha(4, 16), 0, "图标外侧不应残留矩形底色")
                XCTAssertEqual(alpha(16, 4), 0)
                XCTAssertGreaterThan(alpha(12, 16), 200)
            }
        }
        let first = KazumiLaunchMark.Frame(0)
        XCTAssertEqual(first.scale, 1)
        XCTAssertEqual(first.selection, 0)
        XCTAssertEqual(first.lightOpacity, 0)
        XCTAssertEqual(first.backgroundOpacity, 1)
        XCTAssertEqual(KazumiLaunchMark.Frame(0.22).lightOpacity, 0)
        let sweep = KazumiLaunchMark.Frame(0.338)
        XCTAssertEqual(sweep.selection, 1)
        XCTAssertEqual(sweep.lightOpacity, 1)
        XCTAssertEqual(sweep.reach, 0.99, accuracy: 0.001)
        XCTAssertEqual(KazumiLaunchMark.Frame(0.90).lightOpacity, 0)
        XCTAssertEqual(KazumiLaunchMark.Frame(1).iconOpacity, 0)
        XCTAssertEqual(KazumiLaunchMark.Frame(1).backgroundOpacity, 0)
    }

    func testAllChoicesAndRestoringPrimaryAreReadFromTheSystem() async {
        let client = Service()
        let state = HomeIconSelection(service: client)
        XCTAssertEqual(state.current, .amber)
        await state.select(.amber)
        XCTAssertTrue(client.requests.isEmpty)
        for icon in [HomeIcon.ocean, .teal, .indigo, .amber] {
            await state.select(icon)
            XCTAssertNil(state.notice)
            XCTAssertNil(state.pending)
            XCTAssertEqual(state.current, icon)
            XCTAssertEqual(HomeIconSelection(service: client).current, icon)
        }
        XCTAssertEqual(client.requests, ["KazumiOcean", "KazumiTeal", "KazumiIndigo", nil])
        client.alternateIconName = "Unknown"
        state.refresh()
        XCTAssertNil(state.current)
        await state.select(.amber)
        XCTAssertEqual(state.current, .amber)
        XCTAssertNil(client.alternateIconName)
    }

    func testErrorUnsupportedAndUnchangedResponseRetainActualSelection() async {
        let client = Service()
        client.alternateIconName = "KazumiTeal"
        let state = HomeIconSelection(service: client)
        client.supportsAlternateIcons = false
        await state.select(.indigo)
        XCTAssertFalse(state.supported)
        XCTAssertEqual(state.current, .teal)
        XCTAssertNotNil(state.notice)
        XCTAssertTrue(client.requests.isEmpty)
        client.supportsAlternateIcons = true
        client.failure = true
        await state.select(.amber)
        XCTAssertNotNil(state.notice)
        XCTAssertEqual(state.current, .teal)
        XCTAssertNil(state.pending)
        client.failure = false
        client.applyChanges = false
        await state.select(.indigo)
        XCTAssertEqual(state.current, .teal)
        XCTAssertNotNil(state.notice)
        client.applyChanges = true
        await state.select(.amber)
        XCTAssertEqual(state.current, .amber)
        XCTAssertNil(state.notice)
    }

    func testIgnoreASecondTapUntilTheFirstRequestFinishes() async {
        let client = Service()
        let state = HomeIconSelection(service: client)
        client.beforeChange = { [weak state] in
            XCTAssertEqual(state?.pending, .ocean)
            XCTAssertEqual(state?.current, .amber)
            await state?.select(.teal)
        }
        await state.select(.ocean)
        XCTAssertEqual(state.current, .ocean)
        XCTAssertEqual(client.requests, ["KazumiOcean"])
        XCTAssertNil(state.pending)
    }
}
