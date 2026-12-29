import Testing
@testable import KazumiCore

@Suite struct PlaybackIntentTests {
    @Test(arguments: [true, false])
    func resumeOnlyAfterBothHoldsEnd(closeFirst: Bool) {
        var intent = PlaybackIntent()
        intent.hold(.sheet, true)
        intent.interrupt(sharing: false)
        if closeFirst { intent.hold(.sheet, false) } else { intent.resumeAudio(allowed: true) }
        #expect(!intent.shouldPlay)
        if closeFirst { intent.resumeAudio(allowed: true) } else { intent.hold(.sheet, false) }
        #expect(intent.shouldPlay)
        let allowedTwice = intent.resumeAudio(allowed: false)
        #expect(!allowedTwice)
        #expect(intent.shouldPlay)
    }

    @Test func aPauseWinsEvenDuringScrubbingOrASecondInterruption() {
        var intent = PlaybackIntent()
        intent.hold(.scrub, true)
        intent.interrupt(sharing: false)
        intent.request(false)
        intent.interrupt(sharing: false)
        intent.hold(.scrub, false)
        intent.resumeAudio(allowed: true)
        #expect(!intent.shouldPlay)
        intent.request(true)
        intent.interrupt(sharing: true)
        intent.resumeAudio(allowed: true)
        #expect(!intent.shouldPlay)
        intent.request(true)
        intent.interrupt(sharing: false)
        intent.resumeAudio(allowed: false)
        #expect(!intent.shouldPlay)
    }

    @Test func staleGraceCannotStopTheNextEpisodeOrAResumedScene() {
        var intent = PlaybackIntent()
        let old = intent.enterBackground()
        intent.enterForeground()
        let afterReturn = intent.finishGrace(old, canContinue: false)
        #expect(!afterReturn)
        let beforeOpen = intent.enterBackground()
        intent.open(playing: true, sheet: true)
        let afterEpisode = intent.finishGrace(beforeOpen, canContinue: false)
        #expect(!afterEpisode)
        #expect(!intent.shouldPlay)
        intent.hold(.sheet, false)
        let pip = intent.enterBackground()
        let whileInPicture = intent.finishGrace(pip, canContinue: true)
        #expect(!whileInPicture)
        #expect(intent.shouldPlay)
        let final = intent.enterBackground()
        let shouldStop = intent.finishGrace(final, canContinue: false)
        #expect(shouldStop)
        intent.enterForeground()
        #expect(!intent.shouldPlay)
    }
}
