// xcrun swift Scripts/IconGallery.swift "$(xcode-select --print-path)"
// The candidates live outside of the app target. Only Xcode's renderer generates app icon pixels.
import AppKit
import Foundation

struct IconOption {
    let code: String
    let name: String
}
struct Edition {
    let flag: String
    let title: String
    let suffix: String
    let columns: Int
    let icons: [IconOption]
}
let editions = [
    Edition(
        flag: "--colors", title: "主屏配色", suffix: "FinalColors-", columns: 4,
        icons: [
            IconOption(code: "P1", name: "经典晴蓝"),
            IconOption(code: "P2", name: "暖霞琥珀"),
            IconOption(code: "P3", name: "深邃海青"),
            IconOption(code: "P4", name: "暮色钴靛"),
        ]),
    Edition(
        flag: "--g7", title: "折影与柔光", suffix: "G7-", columns: 3,
        icons: [
            IconOption(code: "G7a", name: "单侧折影"),
            IconOption(code: "G7b", name: "薄雾浮雕"),
            IconOption(code: "G7c", name: "月白微光"),
            IconOption(code: "G7d", name: "雾蓝绒影"),
            IconOption(code: "G7e", name: "浅灰宽带"),
            IconOption(code: "G7f", name: "午夜背光"),
        ]),
    Edition(
        flag: "--v5", title: "折叠的 K", suffix: "V5-", columns: 4,
        icons: [
            IconOption(code: "G1", name: "晴蓝折页"),
            IconOption(code: "G2", name: "月白折光"),
            IconOption(code: "G3", name: "海蓝刻隙"),
            IconOption(code: "G4", name: "环带放映"),
            IconOption(code: "G5", name: "陶赤留白"),
            IconOption(code: "G6", name: "暮色琥珀"),
            IconOption(code: "G7", name: "光影成 K"),
        ]),
    Edition(
        flag: "--v4", title: "几何与玻璃", suffix: "V4-", columns: 2,
        icons: [
            IconOption(code: "F1", name: "三叶放映"),
            IconOption(code: "F2", name: "钛银棱晶"),
            IconOption(code: "F3", name: "赤陶折幕"),
            IconOption(code: "F4", name: "钴蓝取景"),
        ]),
    Edition(
        flag: "--v3", title: "冷色玻璃", suffix: "V3-", columns: 3,
        icons: [
            IconOption(code: "E1", name: "冰弧流光"),
            IconOption(code: "E2", name: "双面棱镜"),
            IconOption(code: "E3", name: "折光晶环"),
            IconOption(code: "E4", name: "月牙透镜"),
            IconOption(code: "E5", name: "极光折带"),
        ]),
    Edition(
        flag: "--v2", title: "浅色玻璃", suffix: "V2-", columns: 4,
        icons: [
            IconOption(code: "C1", name: "叠光棱镜"),
            IconOption(code: "C2", name: "悬浮银幕"),
            IconOption(code: "C3", name: "流光双弧"),
            IconOption(code: "C4", name: "琥珀晚霞"),
            IconOption(code: "D1", name: "连续两帧"),
            IconOption(code: "D2", name: "飞行光束"),
            IconOption(code: "D3", name: "空心晶体"),
        ]),
    Edition(
        flag: "", title: "应用图标", suffix: "", columns: 3,
        icons: [
            IconOption(code: "A1", name: "冰蓝折角"),
            IconOption(code: "A2", name: "暮光丝带"),
            IconOption(code: "A3", name: "钛银切面"),
            IconOption(code: "B1", name: "海光折带"),
            IconOption(code: "B2", name: "影院光圈"),
            IconOption(code: "B3", name: "落日银幕"),
        ]),
]
guard let edition = editions.first(where: { $0.flag.isEmpty || CommandLine.arguments.contains($0.flag) }) else {
    fatalError("Missing gallery configuration")
}
let icons = edition.icons
let secondEdition = edition.flag == "--v2"
let thirdEdition = edition.flag == "--v3"
let refined = edition.flag == "--g7"
let palettes = edition.flag == "--colors"
let allAppearances = palettes || refined || ["--v4", "--v5"].contains(edition.flag)
let modes =
    allAppearances
    ? ["Default", "Dark", "TintedLight", "TintedDark", "ClearLight", "ClearDark"]
    : ["Default", "Dark", "TintedDark", "ClearLight"]
let root = URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
let output = root.appending(path: ".builds/IconGallery/Previews", directoryHint: .isDirectory)
let cache = root.appending(path: ".builds/IconGallery", directoryHint: .isDirectory)
let developer = URL(
    filePath: CommandLine.arguments.dropFirst().first ?? "/Applications/Xcode.app/Contents/Developer")
let tool = developer.deletingLastPathComponent().appending(
    path: "Applications/Icon Composer.app/Contents/Executables/ictool")
try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

enum IconError: Error { case renderer(String), bitmap }
func render(_ code: String, _ rendition: String, _ size: Int) throws -> NSImage {
    let suffix = rendition == "Dark" ? "-Dark" : ""
    let path =
        size == 1024
        ? output.appending(path: "IconConcept-\(code)\(suffix).png")
        : cache.appending(path: "\(code)-\(rendition)-\(size).png")
    let doc = root.appending(path: "Documentation/IconConcepts/\(code).icon")
    if !CommandLine.arguments.contains("--layout-only") {
        let command = Process()
        command.executableURL = tool
        var args = [
            doc.path, "--export-image", "--output-file", path.path, "--platform", "iOS",
            "--rendition", rendition, "--width", String(size), "--height", String(size), "--scale", "1",
            "--design-generation", "27",
        ]
        if rendition.hasPrefix("Tinted") { args += ["--tint-color", "0.58", "--tint-strength", "0.72"] }
        command.arguments = args
        command.standardOutput = FileHandle.nullDevice
        try command.run()
        command.waitUntilExit()
        guard command.terminationStatus == 0 else { throw IconError.renderer(code) }
    }
    guard let icon = NSImage(contentsOf: path),
        icon.representations.first?.pixelsWide == size
    else { throw IconError.renderer(code) }
    return icon
}

func gallery(_ name: String, width: Int, height: Int, draw: () throws -> Void) throws {
    guard
        let buffer = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: buffer)
    else {
        throw IconError.bitmap
    }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let background =
        allAppearances
        ? NSColor(srgbRed: 0.923, green: 0.929, blue: 0.941, alpha: 1)
        : secondEdition || thirdEdition
            ? NSColor(srgbRed: 0.888, green: 0.901, blue: 0.931, alpha: 1)
            : NSColor(srgbRed: 0.965, green: 0.968, blue: 0.978, alpha: 1)
    background.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    try draw()
    guard let png = buffer.representation(using: .png, properties: [:]) else { throw IconError.bitmap }
    try png.write(to: output.appending(path: name + ".png"), options: .atomic)
    print(name, width, height)
}

func label(
    _ text: String, at anchor: CGPoint, size: CGFloat, weight: NSFont.Weight = .regular,
    secondary: Bool = false, alignment: NSTextAlignment = .center
) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(
            srgbRed: secondary ? 0.35 : 0.075, green: secondary ? 0.37 : 0.09,
            blue: secondary ? 0.43 : 0.125, alpha: 1),
    ]
    let measure = text.size(withAttributes: attributes)
    let start =
        alignment == .left
        ? anchor.x : alignment == .right ? anchor.x - measure.width : anchor.x - measure.width / 2
    text.draw(
        at: NSPoint(x: start.rounded(), y: (anchor.y - measure.height / 2).rounded()), withAttributes: attributes)
}

let prefix = "IconConcepts-" + edition.suffix
let columns = edition.columns
let sheetWidth = columns == 2 ? 1568 : columns == 4 ? 2896 : 2304
let bitmaps = try icons.map { try render($0.code, "Default", 1024) }

func sheet(name: String, count: Int, width: Int, columns: Int) throws {
    try gallery(name, width: width, height: 1752) {
        label("Kazumi", at: .init(x: 152, y: 1640), size: 70, weight: .bold, alignment: .left)
        let subtitle = edition.title + "    /    iOS 27"
        label(
            subtitle, at: .init(x: width - 152, y: 1634), size: 38, weight: .medium, secondary: true,
            alignment: .right)
        NSColor(white: secondEdition || thirdEdition ? 0.77 : 0.84, alpha: 1).setFill()
        NSRect(x: 152, y: 1552, width: width - 304, height: 2).fill()
        for (index, icon) in icons.prefix(count).enumerated() {
            let rowCount = min(columns, count - (index / columns) * columns)
            let spacing = (width - 832) / (columns - 1)
            let offset = (width - (rowCount - 1) * spacing) / 2
            let x = CGFloat(offset + index % columns * spacing), y = CGFloat(1200 - index / columns * 725)
            bitmaps[index].draw(in: NSRect(x: x - 256, y: y - 256, width: 512, height: 512))
            label(icon.code, at: .init(x: x - 68, y: y - 343), size: 44, weight: .bold, alignment: .right)
            label(
                icon.name, at: .init(x: x - 38, y: y - 343), size: 42, weight: .medium, secondary: true,
                alignment: .left)
        }
    }
}

func finalColors() throws {
    let dark = try icons.map { try render($0.code, "Dark", 1024) }
    let names = ["Ocean", "Sunset Amber", "Deep Teal", "Twilight Indigo"]
    try gallery("IconConcepts-FinalColors", width: 2240, height: 1816) {
        label("Kazumi", at: .init(x: 88, y: 1716), size: 62, weight: .bold, alignment: .left)
        label(
            "主屏图标    /    iOS 27", at: .init(x: 2152, y: 1710), size: 36, weight: .medium, secondary: true,
            alignment: .right)
        NSColor.black.withAlphaComponent(0.1).setFill()
        for y in [1629, 494] { NSRect(x: 88, y: y, width: 2064, height: 2).fill() }
        for (y, title) in [(1221, "默认"), (759, "深色"), (342, "60 pt"), (145, "29 pt")] {
            label(title, at: .init(x: 88, y: y), size: 34, weight: .medium, secondary: true, alignment: .left)
        }
        label("2×", at: .init(x: 88, y: 278), size: 26, weight: .medium, secondary: true, alignment: .left)
        label("2×", at: .init(x: 88, y: 81), size: 26, weight: .medium, secondary: true, alignment: .left)
        for (column, icon) in icons.enumerated() {
            let center = CGFloat(472 + column * 484)
            label("\(icon.code)   \(icon.name)", at: .init(x: center, y: 1551), size: 43, weight: .semibold)
            label(names[column], at: .init(x: center, y: 1493), size: 31, weight: .medium, secondary: true)
            bitmaps[column].draw(in: NSRect(x: center - 206, y: 1015, width: 412, height: 412))
            dark[column].draw(in: NSRect(x: center - 206, y: 553, width: 412, height: 412))
            for (dx, mode) in [(-102, "Default"), (102, "Dark")] {
                let x = center + CGFloat(dx)
                let large = try render(icon.code, mode, 120)
                let small = try render(icon.code, mode, 58)
                large.draw(in: NSRect(x: x - 60, y: 282, width: 120, height: 120))
                small.draw(in: NSRect(x: x - 29, y: 116, width: 58, height: 58))
            }
        }
    }
}
if palettes {
    try finalColors()
} else {
    try sheet(
        name: prefix + (refined ? "Refine" : "Sheet"), count: icons.count, width: sheetWidth, columns: columns)
}
if secondEdition { try sheet(name: prefix + "Quartet", count: 4, width: 1568, columns: 2) }
let appearanceWidth = 336 + 232 * icons.count
let extra = allAppearances ? 404 : 0
try gallery(prefix + (refined ? "Refine-Appearances" : "Appearances"), width: appearanceWidth, height: 1336 + extra)
{
    label("Kazumi", at: .init(x: 88, y: 1230 + extra), size: 58, weight: .bold, alignment: .left)
    label(
        "主屏与小图标    /    2×", at: .init(x: appearanceWidth - 88, y: 1226 + extra), size: 34, weight: .medium,
        secondary: true, alignment: .right)
    let captions =
        allAppearances
        ? ["默认 60 pt", "深色 60 pt", "浅色着色", "深色着色", "浅色透明", "深色透明", "默认 29 pt"]
        : ["默认 60 pt", "深色 60 pt", "着色 60 pt", "透明 60 pt", "默认 29 pt"]
    for (row, title) in captions.enumerated() {
        let y = CGFloat(922 + extra - row * 202)
        label(title, at: .init(x: 88, y: y), size: 32, weight: .medium, secondary: true, alignment: .left)
        let small = row == modes.count
        let size = small ? 58 : 120
        for (column, icon) in icons.enumerated() {
            let x = CGFloat(414 + column * 232)
            if row == 0 { label(icon.code, at: .init(x: x, y: CGFloat(1086 + extra)), size: 38, weight: .semibold) }
            let image = try render(icon.code, small ? "Default" : modes[row], size)
            image.draw(
                in: NSRect(
                    x: x - CGFloat(size / 2), y: y - CGFloat(size / 2), width: CGFloat(size), height: CGFloat(size))
            )
        }
    }
}
