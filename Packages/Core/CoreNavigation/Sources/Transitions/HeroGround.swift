import DesignSystem
import UIKit

/// THE GROUND A HERO FLIES ON (#3129): the destination says what the page it
/// opens stands on (`ZoomTransitionDestination.zoomGround`), the hero reads
/// it once while it stages, before its first frame, and hands it to
/// everything that takes part. A caller passes nothing.
///
/// Why: each participant used to find its look alone, from its own model or
/// in one appearance callback or another. The one UIKit builds late — the
/// toolbar's glass, a view of the stack's made only once it hosts its items —
/// missed them all and flew in the presenter's look, over a photograph.
///
/// | Participant | Who dresses it, and when |
/// |---|---|
/// | The flying card's page end: its framing, its picture | the destination's `zoomPageFraming`, at staging |
/// | The page's chrome replica (`zoomFlightChrome`) | the hero, at staging (`handOver`) |
/// | Navigation bar, toolbar and its glass, status bar and its blur, bottom blur | the destination, told by the hero (`zoomWearGround`); glass made later takes the look already lent as it joins the window |
/// | The quick composer at rest | the toolbar's field: the toolbar's look |
/// | The flying card's source end: ring, badge, resting chrome | nobody: it must match the source it leaves and lands on |
///
/// THE WAY BACK. The bars turn to the presenter's look once: at the chevron's
/// tap, or at a grab's committed release. The hero hands the ground over on
/// a close too, so the replica is dressed as it was on the way in; a
/// destination that has already given its bars back leaves them alone. A
/// cancelled grab never gave them back.
///
/// A text-only post opens with UIKit's own push (#3019), which flies nothing:
/// its bars are lent its ground as it appears, by the same lender.
///
/// `HeroGroundGuardTests` (RepoGuards) keeps every other file of the engine
/// from deciding a look.
@MainActor
enum HeroGround {
    /// Reads `destination`'s ground and hands it to what it borrows and to
    /// `replica`. Called once per flight, by the one place that stages them
    /// all (`ZoomFlight.build`).
    static func handOver(from destination: any ZoomTransitionDestination, to replica: UIView?) {
        let ground = destination.zoomGround
        destination.zoomWearGround(ground)
        // A replica inherits the transition container's look, the presenter's.
        replica?.overrideUserInterfaceStyle = ground.chromeStyle
    }
}

extension ScreenGround {
    /// What chrome standing on this ground wears. Over a picture its contrast
    /// comes from its own material, so it is dark whatever the device says;
    /// over words it follows the device.
    public var chromeStyle: UIUserInterfaceStyle {
        switch self {
        case .media: .dark
        case .content: .unspecified
        }
    }
}
