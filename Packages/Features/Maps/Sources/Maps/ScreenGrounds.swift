import DesignSystem
import UIKit

// What each of this module's screens stands on (#2901): one line per
// screen, applied by the stack or the window that brings it on
// (`ScreenGroundRule`). `ScreenGroundGuardTests` lists a screen missing here.

extension CountryShopViewController: GroundedScreen { public var ground: ScreenGround { .content } }
/// Media: the map, full screen.
extension MapsViewController: GroundedScreen { var ground: ScreenGround { .media } }
extension PostPlaceSearchViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension ShopStorefrontViewController: GroundedScreen { public var ground: ScreenGround { .content } }
