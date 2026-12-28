import CoreGraphics
import DesignSystem

/// A hero header's banner: a picture that melts into the page, or none.
///
/// ```
///   fade
///   ┌──────────────────────────┐
///   │ ‹  ▢          [Following]│  full width, from the screen's top
///   │      ~~~ picture ~~~     │
///   │ (◯)  Name                │  the page climbs behind the name…
///   │ (◯)  @handle             │
///   │      35   12   3.5K      │
///   └                          ┘  …and is whole a little under the avatar
///      Bio …
/// ```
///
/// Any picture takes this one shape (#3210), on a profile and on a place. The
/// name, the handle and the counters wear the page's ink: `PageFade` keeps
/// them readable over any picture.
public enum HeroBannerFormat: Equatable, Sendable {
    /// A picture, or the grey that holds its place while it loads.
    case fade
    /// No picture at all: the header is the identity block on the page,
    /// starting under the chrome, with no banner drawn and nothing to fade.
    case none

    /// How far below the avatar the picture runs, for the fade's end to have
    /// room to be invisible.
    static let footBelowAvatar: CGFloat = 44

    /// The picture's own frame on `screen`, for a cut (`BannerFocalCrop`):
    /// its width by its height — the parallax reserve above the banner
    /// included — and where the middle of what SHOWS sits in it: the reserve
    /// is hidden, and so is the picture below where the page has half covered
    /// it — far above the picture's foot, and nearer the top on a short
    /// screen, whose fade starts at the top.
    @MainActor static func pictureCut(on screen: CGSize) -> (aspect: CGFloat, anchor: CGFloat) {
        typealias Metrics = HeroHeaderView.Metrics
        let reserve = HeroBannerView.parallaxReserve
        let avatarMiddle = Metrics.avatarMidline(onScreenOfHeight: screen.height)
        let foot = avatarMiddle + Metrics.avatarSize / 2 + footBelowAvatar
        // The name stands level with the avatar's top.
        let fade = PageFade.span(typeTop: avatarMiddle - Metrics.avatarSize / 2, foot: foot)
        let height = foot + reserve
        guard height > 0, screen.width > 0 else { return (BannerFocalCrop.defaultAspect, 0.5) }
        return (screen.width / height, (reserve + max(0, fade.height(atOpacity: 0.5)) / 2) / height)
    }
}
