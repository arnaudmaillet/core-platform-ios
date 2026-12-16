import Testing
@testable import CoreNavigation
@testable import Transitions

/// The one rule every dismissal driver asks (`DismissalArbiter`), as a table.
struct DismissalArbiterTests {
    @Test func theHeroCarriesOnlyAPictureOntoALandingThatTakesOneOnItsAxis() {
        #expect(DismissalArbiter.heroCarries(kind: .hero))
        #expect(DismissalArbiter.heroCarries(kind: .hero, landingAcceptsHero: true, heroClaimsAxis: true))
        #expect(!DismissalArbiter.heroCarries(kind: .card), "a post with no picture flew a hero")
        #expect(!DismissalArbiter.heroCarries(kind: nil), "a screen that is not a destination flew a hero")
        #expect(!DismissalArbiter.heroCarries(kind: .hero, landingAcceptsHero: false),
                "a picture flew onto a row made of words")
        #expect(!DismissalArbiter.heroCarries(kind: .hero, heroClaimsAxis: false),
                "the hero took an axis its host gave to the card close")
    }

    /// Every hero's landing, as a table (#2952): the map's media face and the
    /// row's stories fly a picture; a feed grid's text row refuses one; the
    /// map's text tile — the top of a text page — takes its text page through
    /// the same hero; a text page onto anything else goes home as a card.
    @Test func eachLandingShapeTakesTheCloseItCanReceive() {
        // The map's media face, the row's stories, the feed grid's picture.
        #expect(DismissalArbiter.heroCarries(kind: .hero, landingAcceptsHero: true, landingTakesTextPage: false))
        // The feed grid's text row: a picture never flies onto words.
        #expect(!DismissalArbiter.heroCarries(kind: .hero, landingAcceptsHero: false))
        // The map's text tile: its text page flies home to it — a picture's
        // page too.
        #expect(DismissalArbiter.heroCarries(kind: .card, landingTakesTextPage: true))
        #expect(DismissalArbiter.heroCarries(kind: .hero, landingTakesTextPage: true))
        // A text page onto a media face, a bubble or a row: the card close.
        #expect(!DismissalArbiter.heroCarries(kind: .card, landingTakesTextPage: false))
        #expect(!DismissalArbiter.heroCarries(kind: .card))
        // The other votes still hold.
        #expect(!DismissalArbiter.heroCarries(kind: .card, landingAcceptsHero: false, landingTakesTextPage: true))
        #expect(!DismissalArbiter.heroCarries(kind: .card, heroClaimsAxis: false, landingTakesTextPage: true))
        #expect(!DismissalArbiter.heroCarries(kind: nil, landingTakesTextPage: true))
    }
}
