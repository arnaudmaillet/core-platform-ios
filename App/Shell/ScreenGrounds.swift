import DesignSystem
import UIKit

// What each of this module's screens stands on (#2901): one line per
// screen, applied by the stack or the window that brings it on
// (`ScreenGroundRule`). `ScreenGroundGuardTests` lists a screen missing here.

extension GuestSignInViewController: GroundedScreen { var ground: ScreenGround { .content } }
/// Media: the launch screen's twin: the storyboard's ground, which no level reaches.
extension LaunchViewController: GroundedScreen { var ground: ScreenGround { .media } }
extension ScreenTimeReminderViewController: GroundedScreen { var ground: ScreenGround { .content } }
