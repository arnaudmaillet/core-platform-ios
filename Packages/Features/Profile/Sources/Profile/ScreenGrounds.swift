import DesignSystem
import UIKit

// What each of this module's screens stands on (#2901): one line per
// screen, applied by the stack or the window that brings it on
// (`ScreenGroundRule`). `ScreenGroundGuardTests` lists a screen missing here.

extension EditLinksViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension EditProfileViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension ProfileMediaGalleryViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension ProfileRelationshipsViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension ProfileViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension VideoBannerPickerViewController: GroundedScreen { var ground: ScreenGround { .content } }
