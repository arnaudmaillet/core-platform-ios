import Testing
@testable import CoreNavigation
@testable import Transitions

/// The one rule every hero close asks (`DismissalArbiter`), as a table — its
/// one question since #2984: does the post on screen have content the landing
/// can receive? There is no second driver to hand a refusal to (#2988).
struct DismissalArbiterTests {
    @Test func theHeroCarriesWhatTheLandingReceives() {
        #expect(DismissalArbiter.heroCarries(pageDrawsWords: false))
        #expect(DismissalArbiter.heroCarries(pageDrawsWords: false, landing: ZoomLandingReception(pictures: true)))
        #expect(!DismissalArbiter.heroCarries(pageDrawsWords: true), "words flew onto a landing that never took them")
        #expect(!DismissalArbiter.heroCarries(pageDrawsWords: nil), "a screen that is not a destination flew a hero")
        #expect(!DismissalArbiter.heroCarries(pageDrawsWords: false, landing: ZoomLandingReception(pictures: false)),
                "a picture flew onto a landing that refuses one")
    }

    /// Every post list and grid, and every map face, receives words and
    /// pictures (#2987, #2988): a reader opened through the hero closes
    /// through it whatever it paged onto.
    @Test func aLandingThatReceivesBothTakesEveryPage() {
        let everything = ZoomLandingReception(pictures: true, words: true)
        #expect(DismissalArbiter.heroCarries(pageDrawsWords: true, landing: everything))
        #expect(DismissalArbiter.heroCarries(pageDrawsWords: false, landing: everything))
        #expect(!DismissalArbiter.heroCarries(pageDrawsWords: nil, landing: everything))
    }

    /// The question is about the CONTENT: a landing that receives words does
    /// not have to receive pictures, and the other way round.
    @Test func picturesAndWordsAreReceivedSeparately() {
        let wordsOnly = ZoomLandingReception(pictures: false, words: true)
        #expect(wordsOnly.receives(pageDrawsWords: true))
        #expect(!wordsOnly.receives(pageDrawsWords: false))
        let picturesOnly = ZoomLandingReception(pictures: true, words: false)
        #expect(picturesOnly.receives(pageDrawsWords: false))
        #expect(!picturesOnly.receives(pageDrawsWords: true))
        #expect(ZoomLandingReception().receives(pageDrawsWords: false), "no answer is no objection to a picture")
        #expect(!ZoomLandingReception().receives(pageDrawsWords: true), "words are received only when a landing says so")
    }
}
