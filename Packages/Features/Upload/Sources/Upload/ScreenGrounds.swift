import DesignSystem
import UIKit

// What each of this module's screens stands on (#2901): one line per
// screen, applied by the stack or the window that brings it on
// (`ScreenGroundRule`). `ScreenGroundGuardTests` lists a screen missing here.

/// Media: the camera.
extension CaptureViewController: GroundedScreen { var ground: ScreenGround { .media } }
extension MediaDraftsViewController: GroundedScreen { var ground: ScreenGround { .content } }
/// Media: a photo or a clip being edited, full bleed.
extension MediaEditorViewController: GroundedScreen { var ground: ScreenGround { .media } }
extension MediaPickerViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension NewPostViewController: GroundedScreen { var ground: ScreenGround { .content } }
