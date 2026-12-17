import Testing
@testable import CoreNavigation
@testable import Transitions

/// The one rule every dismissal driver asks (`DismissalArbiter`), as a table —
/// and since #2984 its one question: does the post on screen have content the
/// landing can receive?
struct DismissalArbiterTests {
    @Test func theHeroCarriesOnlyAPictureOntoALandingThatTakesOneOnItsAxis() {
        #expect(DismissalArbiter.heroCarries(content: .hero))
        #expect(DismissalArbiter.heroCarries(
            content: .hero, landing: ZoomLandingReception(pictures: true), heroClaimsAxis: true
        ))
        #expect(!DismissalArbiter.heroCarries(content: .card), "words flew onto a landing that never took them")
        #expect(!DismissalArbiter.heroCarries(content: nil), "a screen that is not a destination flew a hero")
        #expect(!DismissalArbiter.heroCarries(content: .hero, landing: ZoomLandingReception(pictures: false)),
                "a picture flew onto a row made of words")
        #expect(!DismissalArbiter.heroCarries(content: .hero, heroClaimsAxis: false),
                "the hero took an axis its host gave to the card close")
    }

    /// Every hero's landing, as a table: the map's media face and the row's
    /// stories receive a picture; a feed grid's text row refuses one; the
    /// map's text tile — the top of a text page — receives its page's words
    /// (#2952) and a picture's page too; words onto anything else go home as
    /// a card until the landing says it receives them (#2985, #2988).
    @Test func eachLandingReceivesTheContentItCan() {
        // The map's media face, the row's stories, the feed grid's picture.
        #expect(DismissalArbiter.heroCarries(content: .hero, landing: ZoomLandingReception(pictures: true)))
        // The feed grid's text row: a picture never flies onto words.
        #expect(!DismissalArbiter.heroCarries(content: .hero, landing: ZoomLandingReception(pictures: false)))
        // The map's text tile: its text page flies home to it, and a
        // picture's page too.
        let textTile = ZoomLandingReception(pictures: true, words: true)
        #expect(DismissalArbiter.heroCarries(content: .card, landing: textTile))
        #expect(DismissalArbiter.heroCarries(content: .hero, landing: textTile))
        // Words onto a media face, a bubble or a row that does not take them.
        #expect(!DismissalArbiter.heroCarries(content: .card, landing: ZoomLandingReception(pictures: true)))
        #expect(!DismissalArbiter.heroCarries(content: .card))
        // The axis still votes, and a screen that is no destination has
        // nothing to fly whatever the landing takes.
        #expect(!DismissalArbiter.heroCarries(content: .card, landing: textTile, heroClaimsAxis: false))
        #expect(!DismissalArbiter.heroCarries(content: nil, landing: textTile))
    }

    /// The question is about the CONTENT: a landing that receives words does
    /// not have to receive pictures, and the other way round.
    @Test func picturesAndWordsAreReceivedSeparately() {
        let wordsOnly = ZoomLandingReception(pictures: false, words: true)
        #expect(wordsOnly.receives(.card))
        #expect(!wordsOnly.receives(.hero))
        let picturesOnly = ZoomLandingReception(pictures: true, words: false)
        #expect(picturesOnly.receives(.hero))
        #expect(!picturesOnly.receives(.card))
        #expect(ZoomLandingReception().receives(.hero), "no answer is no objection to a picture")
        #expect(!ZoomLandingReception().receives(.card), "words are received only when a landing says so")
        #expect(!ZoomLandingReception(pictures: true, words: true).receives(nil))
    }
}
