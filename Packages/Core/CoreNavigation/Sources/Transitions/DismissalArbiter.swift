/// WHO CARRIES A CLOSE: the hero (a window and its content flown between two
/// places that both have it) or the card-shaped close (a whole page carried
/// into its row).
///
/// ⚠️ ONE RULE, ASKED FROM SIX PLACES, AND IT USED TO BE WRITTEN IN EACH.
/// The zoom grab's begin gate, the chevron's pop, the scripted grab, the slide
/// driver's begin gate, its forwarding of a `.hero` pop and its staging of a
/// card (`closeCarriesCard`) all asked "is this the hero's close?", each in
/// its own words. They agreed only because nobody had changed one of them
/// yet: the landing's vote reached the grabs and not the chevron (fixed in the
/// hero push audit, 1.11), and an axis claim reached the slide's begin gate
/// but was asked about the wrong axis on its forwarding branch.
///
/// ⚠️ AND ONE QUESTION (#2984): **does the post on screen have content the
/// landing can receive?** It replaced `zoomDismissalKind == .hero` plus the
/// text-page exception of #2952, which asked the same thing twice in two
/// shapes. The post's content is what its page says it carries
/// (`ZoomTransitionDestination.zoomDismissalKind`: `.hero` a picture, `.card`
/// words — the card close keeps them until #2988 has moved every text
/// opening onto the hero); the landing says what it receives
/// (`ZoomLandingReception`). The hero carries the close when the landing
/// receives the content and the host has not given this drag's axis to the
/// card close (`heroClaimsAxis`).
///
/// A missing answer (`nil`) is "no objection": only an explicit `false`
/// refuses. Pure, so the arbitration is a table rather than a story.
public enum DismissalArbiter {
    public static func heroCarries(
        content: ZoomDismissalKind?,
        landing: ZoomLandingReception = ZoomLandingReception(),
        heroClaimsAxis: Bool? = nil
    ) -> Bool {
        landing.receives(content) && heroClaimsAxis != false
    }
}

/// What the landing a close would end on can RECEIVE (#2984): the landing's
/// half of `DismissalArbiter`'s one question.
public struct ZoomLandingReception: Sendable, Equatable {
    /// Whether it can receive a post's picture: a map face, a grid tile, a
    /// story. Nil is "no objection"; `false` is a row made of words, which
    /// no picture flies onto (`ZoomTransitionSource.zoomLandingAcceptsHero`).
    public let pictures: Bool?
    /// Whether it can receive a post's words: the top of a text page — the
    /// map's heard text tile (#2952) so far; text rows with #2985
    /// (`ZoomTransitionSource.zoomLandingReceivesWords`). Words are never
    /// received by default: until a landing says so, the card close carries
    /// them.
    public let words: Bool

    public init(pictures: Bool? = nil, words: Bool = false) {
        self.pictures = pictures
        self.words = words
    }

    /// The landing `source` would be, as it answers now.
    @MainActor
    public init(_ source: (any ZoomTransitionSource)?) {
        self.init(pictures: source?.zoomLandingAcceptsHero, words: source?.zoomLandingReceivesWords ?? false)
    }

    /// Whether it can receive what a page carrying `content` would fly. Nil
    /// content — a screen that is not a hero destination — has nothing to fly.
    public func receives(_ content: ZoomDismissalKind?) -> Bool {
        switch content {
        case .hero: pictures != false
        case .card: words
        case nil: false
        }
    }
}
