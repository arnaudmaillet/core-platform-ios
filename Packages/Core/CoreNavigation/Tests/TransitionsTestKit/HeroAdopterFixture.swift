import Transitions
import UIKit

/// One hero adopter, as the conformance kit opens and closes it
/// (`HeroConformance`): the source it builds, what it can fly, and what its
/// landing says.
@MainActor
public struct HeroAdopterFixture {
    /// Names the adopter in a failure.
    public let name: String
    /// The one flat colour of the post's still, on the source and on the card
    /// it builds: what the kit looks for on screen.
    public let picture: UIColor
    /// The adopter's source, new for each check. It reads its landing from
    /// `stage.landingIsShown` and may put its own views in `stage.presenter`.
    /// A source with no view of its own answers `stage.place` as its frame.
    public let makeSource: @MainActor (HeroStage) async -> any ZoomTransitionSource
    /// A live surface as the adopter's card takes one, holding a frame its
    /// layer has not drawn. `nil`: this card never flies live media.
    public let makeSurface: (@MainActor () -> HeroTestSurface)?
    /// The source gives `stage.departingSurface` to its card as it opens.
    public let opensLive: Bool
    /// `zoomLandingMediaIsReady` follows `stage.landingIsShown`. False for a
    /// source whose landing is always ready: nothing there to hold for.
    public let landingWaits: Bool
    /// Where the landing draws its picture, for a source with a view of its
    /// own. `nil`: a fade there cannot be seen, and that rule is skipped.
    public let landingView: (@MainActor (HeroStage) -> UIView?)?

    public init(
        name: String,
        picture: UIColor,
        makeSurface: (@MainActor () -> HeroTestSurface)? = nil,
        opensLive: Bool = false,
        landingWaits: Bool,
        landingView: (@MainActor (HeroStage) -> UIView?)? = nil,
        makeSource: @escaping @MainActor (HeroStage) async -> any ZoomTransitionSource
    ) {
        self.name = name
        self.picture = picture
        self.makeSource = makeSource
        self.makeSurface = makeSurface
        self.opensLive = opensLive
        self.landingWaits = landingWaits
        self.landingView = landingView
    }
}

/// A live surface whose layer the kit drives by hand: a test host decodes
/// nothing, so what "has drawn" is said, never measured.
@MainActor
public struct HeroTestSurface {
    public let view: UIView
    public let setDrawn: @MainActor (Bool) -> Void

    public init(view: UIView, setDrawn: @escaping @MainActor (Bool) -> Void) {
        self.view = view
        self.setDrawn = setDrawn
    }
}
