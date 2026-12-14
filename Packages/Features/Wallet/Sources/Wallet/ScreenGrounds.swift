import DesignSystem
import UIKit

// What each of this module's screens stands on (#2901): one line per
// screen, applied by the stack or the window that brings it on
// (`ScreenGroundRule`). `ScreenGroundGuardTests` lists a screen missing here.

extension WalletHistoryViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension WalletHowItWorksViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension WalletStakesViewController: GroundedScreen { var ground: ScreenGround { .content } }
