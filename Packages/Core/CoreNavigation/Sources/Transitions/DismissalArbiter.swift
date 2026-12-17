/// WHO CARRIES A CLOSE: the hero, or nobody — the stack's own pop.
///
/// ⚠️ ONE QUESTION (#2984), asked from every place that starts a close (the
/// zoom grab's begin gate, the chevron's pop, the scripted grab): **does the
/// post on screen have content the landing can receive?** The post's content
/// is what its page says it carries (`ZoomTransitionDestination
/// .zoomPageDrawsWords`: words, or a picture); the landing says what it
/// receives (`ZoomLandingReception`).
///
/// Since #2988 there is no second driver to hand a declined close to: the
/// text window and its card-shaped close are gone, and a post opens and closes
/// through ONE hero (`OneHeroGuardTests`). A close the hero declines falls
/// back to the stack's own pop.
///
/// A missing answer (`nil`) is "no objection": only an explicit `false`
/// refuses. Pure, so the arbitration is a table rather than a story.
public enum DismissalArbiter {
    /// `pageDrawsWords` nil: the screen is not a hero destination.
    public static func heroCarries(
        pageDrawsWords: Bool?,
        landing: ZoomLandingReception = ZoomLandingReception()
    ) -> Bool {
        landing.receives(pageDrawsWords: pageDrawsWords)
    }
}

/// What the landing a close would end on can RECEIVE (#2984): the landing's
/// half of `DismissalArbiter`'s one question.
public struct ZoomLandingReception: Sendable, Equatable {
    /// Whether it can receive a post's picture: a map face, a grid tile, a
    /// story. Nil is "no objection"; `false` declines
    /// (`ZoomTransitionSource.zoomLandingAcceptsHero`).
    public let pictures: Bool?
    /// Whether it can receive a post's words: every post list and grid, every
    /// map face (`ZoomTransitionSource.zoomLandingReceivesWords`). Never by
    /// default: a landing that does not say so declines a page of words.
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

    /// Whether it can receive what a page drawing words (`true`) or a picture
    /// (`false`) would fly. Nil — a screen that is not a hero destination —
    /// has nothing to fly.
    public func receives(pageDrawsWords: Bool?) -> Bool {
        switch pageDrawsWords {
        case false?: pictures != false
        case true?: words
        case nil: false
        }
    }
}
