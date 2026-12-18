/// WHO CARRIES A CLOSE: the hero (a picture flown between two places that both
/// have it) or the slide (`InteractiveSlideDismissal`, the plain push's close,
/// for a page with nothing to fly — #3019).
///
/// ⚠️ ONE RULE, ASKED FROM SEVERAL PLACES, AND IT USED TO BE WRITTEN IN EACH.
/// The zoom grab's begin gate, the chevron's pop, the scripted grab, the slide
/// driver's begin gate and its forwarding of a `.hero` pop all asked "is this
/// the hero's close?", each in its own words. They agreed only because nobody
/// had changed one of them yet: the landing's vote reached the grabs and not
/// the chevron (fixed in the hero push audit, 1.11).
///
/// The hero carries a close when BOTH of these hold:
/// - the post on screen has a picture to fly (`zoomDismissalKind == .hero`;
///   a screen that is not a destination at all has nothing to fly) — or it is
///   a text page and the landing is the top of one (`landingTakesTextPage`,
///   #2952: the map's text tile), whose own picture the card flies;
/// - the row it lands on can receive a picture (`zoomLandingAcceptsHero`).
///
/// A missing answer (`nil`) is "no objection": only an explicit `false`
/// refuses. Pure, so the arbitration is a table rather than a story.
public enum DismissalArbiter {
    public static func heroCarries(
        kind: ZoomDismissalKind?,
        landingAcceptsHero: Bool? = nil,
        landingTakesTextPage: Bool? = nil
    ) -> Bool {
        let flies = kind == .hero || (kind == .card && landingTakesTextPage == true)
        return flies && landingAcceptsHero != false
    }
}
