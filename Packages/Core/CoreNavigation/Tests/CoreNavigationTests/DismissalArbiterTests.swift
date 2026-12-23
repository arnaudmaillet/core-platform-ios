import Testing
@testable import CoreNavigation
@testable import Transitions

/// The one rule every dismissal driver asks (`DismissalArbiter`), as a table.
struct DismissalArbiterTests {
    @Test func theHeroCarriesOnlyAPictureOntoALandingThatTakesOne() {
        #expect(DismissalArbiter.heroCarries(kind: .hero))
        #expect(DismissalArbiter.heroCarries(kind: .hero, landingAcceptsHero: true))
        #expect(!DismissalArbiter.heroCarries(kind: .card), "a post with no picture flew a hero")
        #expect(!DismissalArbiter.heroCarries(kind: nil), "a screen that is not a destination flew a hero")
        #expect(!DismissalArbiter.heroCarries(kind: .hero, landingAcceptsHero: false),
                "a picture flew onto a row made of words")
    }

    /// Every hero's landing, as a table: the map's media face and the row's
    /// stories fly a picture; a feed grid's text row refuses one; a text page
    /// never flies, onto anything — the map's text tile included (#3019: its
    /// text flight, #2952, is gone) — and goes home with the slide.
    @Test func eachLandingShapeTakesTheCloseItCanReceive() {
        // The map's media face, the row's stories, the feed grid's picture.
        #expect(DismissalArbiter.heroCarries(kind: .hero, landingAcceptsHero: true))
        // The feed grid's text row: a picture never flies onto words.
        #expect(!DismissalArbiter.heroCarries(kind: .hero, landingAcceptsHero: false))
        // A text page, onto any landing: the slide.
        #expect(!DismissalArbiter.heroCarries(kind: .card))
        #expect(!DismissalArbiter.heroCarries(kind: .card, landingAcceptsHero: true))
    }
}
