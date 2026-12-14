import DesignSystem
import UIKit

// What each of this module's screens stands on (#2901): one line per
// screen, applied by the stack or the window that brings it on
// (`ScreenGroundRule`). `ScreenGroundGuardTests` lists a screen missing here.

extension ShowcasePlacePickerViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension SoundSheetGalleryViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension TextPostDraftsViewController: GroundedScreen { var ground: ScreenGround { .content } }
