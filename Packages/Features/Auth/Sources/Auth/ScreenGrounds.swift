import DesignSystem
import UIKit

// What each of this module's screens stands on (#2901): one line per
// screen, applied by the stack or the window that brings it on
// (`ScreenGroundRule`). `ScreenGroundGuardTests` lists a screen missing here.

extension AuthStepTableViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension OTPVerificationViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension PlaceholderViewController: GroundedScreen { var ground: ScreenGround { .content } }
