import DesignSystem
import UIKit

// What each of this module's screens stands on (#2901): one line per
// screen, applied by the stack or the window that brings it on
// (`ScreenGroundRule`). `ScreenGroundGuardTests` lists a screen missing here.

extension HashtagRecentViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension HashtagViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension SearchResultsViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension SearchViewController: GroundedScreen { var ground: ScreenGround { .content } }
