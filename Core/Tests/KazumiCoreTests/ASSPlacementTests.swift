import Foundation
import Testing
@testable import KazumiCore

private let picture = CGRect(x: 20, y: 100, width: 640, height: 360)
private let box = CGSize(width: 100, height: 40)
private let header = "\u{feff} [Script Info]\r\n PlayResX : 1280\r\nplayresY:720\r\n[Events]"

@Test func assNineAnchorsAndLegacySSA() throws {
    let legacy = [1, 2, 3, 9, 10, 11, 5, 6, 7]
    let expected = [
        [20, 420], [290, 420], [560, 420],
        [20, 260], [290, 260], [560, 260],
        [20, 100], [290, 100], [560, 100],
    ]
    for index in 0..<9 {
        let modern = try #require(ASSLine(textField: "{\\an\(index + 1)}文本")?.placement)
        let old = try #require(ASSLine(textField: "{\\a\(legacy[index])}文本")?.placement)
        #expect(modern == old)
        let point = CGPoint(x: expected[index][0], y: expected[index][1])
        #expect(modern.frame(in: picture, text: box, canvas: nil, style: .center)?.origin == point)
    }
}

@Test func assPositionUsesPictureNotWindow() throws {
    let canvas = try #require(ASSCanvas(header: header))
    let line = try #require(ASSLine(textField: #"{\an8\pos(640, 120)\bord1}夏日, 车站\NSummer, station"#))
    #expect(line.text == "夏日, 车站\nSummer, station")
    let placement = try #require(line.placement)
    let margins = picture.insetBy(dx: 20, dy: 10)
    let target = placement.frame(in: picture, text: box, canvas: canvas, style: .bottom, margins: margins)
    #expect(target == CGRect(x: 290, y: 160, width: 100, height: 40))
    #expect(placement.frame(in: picture, text: box, canvas: nil, style: .center) == nil)
    let other = try #require(ASSLine(textField: #"{\pos(640,360)}居中"#)?.placement)
    #expect(other.frame(in: picture, text: box, canvas: canvas, style: .center)?.origin == CGPoint(x: 290, y: 260))
    let aligned = try #require(ASSLine(textField: #"{\an3}右下"#)?.placement)
    let offset = aligned.frame(in: picture, text: box, canvas: nil, style: .center, margins: margins)
    #expect(offset?.origin == CGPoint(x: 540, y: 410))
    let offscreen = try #require(ASSLine(textField: #"{\pos(-8, 0)\an7}片头"#)?.placement)
    #expect(
        offscreen.frame(in: picture, text: box, canvas: canvas, style: .center)?.origin == CGPoint(x: 16, y: 100))
}

@Test func assReadOrderAndCommas() throws {
    let track = try scriptFixture(
        #"""
        Dialogue: 0:00:00,0:00:02,Base,,0,{\an7}{\fnArial\pos(40,80)\i1}冬日,旅途\NWinter, journey
        Dialogue: 0:00:01,0:00:02,Base,Banner,0,{\an7\pos(40,80)}横幅, 字幕
        """#)
    let captions = try #require(track.scriptCaptions(at: 1))
    #expect(captions.cues.map(\.text) == ["冬日,旅途\nWinter, journey", "横幅, 字幕"])
    let boxes = captions.layout(video: picture, safe: picture, sizes: [box, box])
    #expect(boxes[0]?.frame.origin == CGPoint(x: 40, y: 140))
    #expect(boxes[1]?.frame.origin == CGPoint(x: 290, y: 420))
}

@Test func assInvalidOrAnimatedFallsBack() throws {
    for tag in [
        #"\an0"#, #"\an10"#, #"\a8"#, #"\an5\an6"#, #"\an5\a6"#, #"\pos(,10)"#,
        #"\pos(2,3,4)"#, #"\pos(nan,0)"#, #"\pos(1,1e3)"#, #"\pos(1.5,2)"#,
        #"\pos(0,2)\pos(4,6)"#, #"\pos(999999999999999999999999,0)"#,
        #"\an7\move(0,0,40,80)"#, #"\t(0,250,\an8)"#, #"\an2\clip(1,1,3,3)"#,
        #"\pos(3,4)\rDefault"#, #"\an5\k40"#, #"\an5\invalid"#,
    ] {
        let line = try #require(ASSLine(textField: "{\(tag)}上下\\N两行"))
        #expect(line.text == "上下\n两行")
        #expect(line.placement == nil, "\(tag)")
    }
    #expect(ASSLine(textField: #"\an7 这是普通文字"#)?.placement == nil)
    #expect(ASSLine(textField: #"{an5}注释"#)?.placement == nil)
    #expect(ASSLine(textField: #"{\p1}m 1 2 l 3 4"#) == nil)
    let vector = try #require(ASSLine(textField: #"{\an7\p1}m 1 2 l 3 4{\p0}河岸"#))
    #expect(vector.text == "河岸" && vector.placement == nil)
}

@Test func assLimitsAndMalformedHeaders() throws {
    let info = "[Script Info]\nPlayResX:1280\n"
    for s in [
        "", "[Events]\nPlayResX:1280\nPlayResY:720", info, info + "PlayResY:0",
        info + "PlayResY:-1", info + "PlayResY:NaN", info + "PlayResY:70000",
        info + "PlayResY:720\nPlayResX:640", info + "PlayResY:720\nLayoutResX:1920",
        info + "PlayResY:720\n[Script Info]", header + "\0", String(repeating: " ", count: 262_145) + header,
    ] {
        #expect(ASSCanvas(header: s) == nil)
    }
    #expect(ASSLine(textField: String(repeating: "a", count: 32_768)) == nil)
    let many = String(repeating: #"{\i1}"#, count: 128) + #"{\an8}文本"#
    #expect(ASSLine(textField: many)?.placement == nil)
    let placement = try #require(ASSLine(textField: #"{\an2}底部"#)?.placement)
    for bad in [CGRect.zero, .infinite, .null, CGRect(x: 0, y: 0, width: -4, height: 8)] {
        #expect(placement.frame(in: bad, text: box, canvas: nil, style: .bottom) == nil)
    }
    let invalid = CGSize(width: CGFloat.nan, height: 20)
    #expect(placement.frame(in: picture, text: invalid, canvas: nil, style: .bottom) == nil)
}

private func scriptFixture(_ events: String) throws -> SubtitleTrack {
    let source = """
        [Script Info]
        PlayResX: 1280
        PlayResY: 720
        [V4+ Styles]
        Format: Name, Alignment, MarginL, MarginR, MarginV
        Style: Top,7,48,24,20
        Style: Base,2,0,0,0
        [Events]
        Format: Start, End, Style, Effect, MarginL, Text
        \(events)
        """
    return try SubtitleTrack(data: Data(source.utf8))
}

@Test func assTrackStylesAndActiveWindow() throws {
    let track = try scriptFixture(
        #"""
        Dialogue: 0:00:01,0:00:03,Top,,0,河边\NBy the river
        Dialogue: 0:00:02,0:00:04,Top,,80,{\an7}路牌
        """#)
    #expect(track.scriptCaptions(at: 0) == nil)
    #expect(track.scriptCaptions(at: .nan) == nil)
    let first = try #require(track.scriptCaptions(at: 1))
    #expect(first.cues[0].text == "河边\nBy the river")
    let start = first.layout(video: picture, safe: picture, sizes: [box])
    #expect(start[0]?.frame.origin == CGPoint(x: 44, y: 110))
    let after = try #require(track.scriptCaptions(at: 3))
    let positioned = after.layout(video: picture, safe: picture, sizes: [box])
    #expect(positioned[0]?.frame.origin == CGPoint(x: 60, y: 110))
    #expect(track.scriptCaptions(at: 4) == nil)
    #expect(track.scriptCaptions(at: 1.5) == first)
    #expect(track.text(at: 2.5) == "河边\nBy the river\n路牌")
}

@Test func assExplicitSignsStayPinnedAndDialogueAvoidsThem() throws {
    let track = try scriptFixture(
        #"""
        Dialogue: 0:00:00,0:00:05,Base,,0,第一行
        Dialogue: 0:00:01,0:00:05,Base,,0,{\pos(640,720)}标牌
        Dialogue: 0:00:02,0:00:05,Base,,0,第二行
        """#)
    let captions = try #require(track.scriptCaptions(at: 2.5))
    let rects = captions.layout(video: picture, safe: picture, sizes: [box, box, box]).compactMap { $0?.frame }
    try #require(rects.count == 3)
    #expect(rects[1] == CGRect(x: 290, y: 420, width: 100, height: 40))
    #expect(rects[0].maxY <= rects[1].minY && rects[2].maxY <= rects[0].minY)
    #expect(rects.allSatisfy(picture.contains))
    #expect(captions.layout(video: picture, safe: picture, sizes: [box]).compactMap { $0 }.isEmpty)
}

@Test func assCropCoordinatesAndPlainFallback() throws {
    let track = try scriptFixture(
        #"""
        Dialogue: 0:00:00,0:00:04,Base,,0,{\an7\pos(0,0)}左上
        Dialogue: 0:00:00,0:00:04,Base,,0,{\move(0,0,1,1)}对白
        """#)
    let captions = try #require(track.scriptCaptions(at: 2))
    let safe = CGRect(x: 0, y: 60, width: 300, height: 200)
    let full = CGRect(x: -170, y: -20, width: 640, height: 360)
    let frames = captions.layout(video: full, safe: safe, sizes: [box, box])
    #expect(frames[0]?.frame.origin == full.origin)
    #expect(frames[1]?.frame.origin == CGPoint(x: 100, y: 220))
    let srt = try SubtitleTrack(data: Data("00:00:01 --> 00:00:03\n文本".utf8))
    #expect(srt.text(at: 2) == "文本" && srt.scriptCaptions(at: 2) == nil)
}

@Test func assLegacyStyleAndOverlapLimit() throws {
    let input = """
        [V4 Styles]
        Format: Name, Alignment
        Style: Caption,6
        [Events]
        Format: End, Start, Style, Text
        """ + String(repeating: "\nDialogue: 0:00:05,0:00:00,Caption,标题", count: 18)
    let track = try SubtitleTrack(data: Data(input.utf8))
    let captions = try #require(track.scriptCaptions(at: 1))
    #expect(captions.cues.count == 8)
    let frames = captions.layout(video: picture, safe: picture, sizes: Array(repeating: box, count: 8))
    #expect(frames[0]?.frame.origin == CGPoint(x: 290, y: 100))
    #expect((frames[1]?.frame.minY ?? .zero) > 140)
}

@Test func assSecondaryStyleKeepsIndependentTimesAndOrder() throws {
    let track = try scriptFixture(
        #"""
        Dialogue: 0:00:01.00,0:00:03.00,Base,,0,中文
        Dialogue: 0:00:01.12,0:00:03.08,English,,0,English
        """#)
    #expect(track.dialogueStyles == ["Base", "English"])
    let start = try #require(track.scriptCaptions(at: 1.03, secondaryStyle: "english"))
    #expect(start.cues.map(\.text) == ["中文"])
    let pair = try #require(track.scriptCaptions(at: 1.25, secondaryStyle: "ENGLISH"))
    #expect(pair.cues.map(pair.usesSecondaryStyle) == [false, true])
    let frames = pair.layout(video: picture, safe: picture, sizes: [box, box])
    let primary = try #require(frames[0]?.frame)
    let secondary = try #require(frames[1]?.frame)
    #expect(primary.maxY <= secondary.minY && secondary.maxY == picture.maxY)
    let end = try #require(track.scriptCaptions(at: 3.01, secondaryStyle: "english"))
    #expect(end.cues.map(\.text) == ["English"] && end.usesSecondaryStyle(end.cues[0]))
    #expect(end.layout(video: picture, safe: picture, sizes: [box])[0]?.frame == secondary)
    for key in ["", "missing"] {
        let normal = try #require(track.scriptCaptions(at: 1.25, secondaryStyle: key))
        #expect(!normal.cues.contains(where: normal.usesSecondaryStyle))
    }
}

@Test func assSecondaryStyleLeavesSignsEffectsAndExplicitBreaksAlone() throws {
    let track = try scriptFixture(
        #"""
        Dialogue: 0:00:00,0:00:05,Base,,0,主行
        Dialogue: 0:00:00,0:00:05,English,,0,Secondary
        Dialogue: 0:00:00,0:00:05,English,,0,{\pos(100,200)}标牌
        Dialogue: 0:00:00,0:00:05,English,,0,{\move(0,1,2,3)}移动
        Dialogue: 0:00:00,0:00:05,English,Banner,0,横幅
        Dialogue: 0:00:00,0:00:05,English,,0,首行\NSecond
        Dialogue: 0:00:00,0:00:05,Sign,,0,{\pos(320,90)}站牌
        """#)
    #expect(track.dialogueStyles == ["Base", "English"])
    let captions = try #require(track.scriptCaptions(at: 1, secondaryStyle: "english"))
    #expect(captions.cues.filter(captions.usesSecondaryStyle).map(\.text) == ["Secondary"])
    let next = try scriptFixture("Dialogue: 0:00:00,0:00:03,English,,0,Only line")
    let only = try #require(next.scriptCaptions(at: 1, secondaryStyle: "english"))
    #expect(!only.usesSecondaryStyle(only.cues[0]))
}

@Test func assCrowdedDialogueRequestsReflowButKeepsPositionedSigns() throws {
    let track = try scriptFixture(
        #"""
        Dialogue: 0:00:00,0:00:05,Base,,0,{\an7\pos(40,20)}标牌
        Dialogue: 0:00:00,0:00:05,Base,,0,较长的主行
        Dialogue: 0:00:00,0:00:05,English,,0,Second line
        """#)
    let pair = try #require(track.scriptCaptions(at: 1, secondaryStyle: "English"))
    let video = CGRect(x: 0, y: 0, width: 375, height: 211)
    let safe = video.insetBy(dx: 12, dy: 8)
    let sign = CGSize(width: 170, height: 40)
    let wide = CGSize(width: 320, height: 92)
    let before = pair.layout(video: video, safe: safe, sizes: [sign, wide, wide])
    #expect(before.map { $0?.fit } == [.fixed, .crowded, .automatic])
    let compact = CGSize(width: 312, height: 61)
    let after = pair.layout(video: video, safe: safe, sizes: [sign, compact, compact])
    #expect(after.map { $0?.fit } == [.fixed, .automatic, .automatic])
    #expect(after[0]?.frame == before[0]?.frame)
    let frames = after.compactMap { $0?.frame }
    try #require(frames.count == 3)
    #expect(frames[0].maxY <= frames[1].minY && frames[1].maxY <= frames[2].minY)
}
