import DesignSystem
import UIKit

// What each of this module's screens stands on (#2901): one line per
// screen, applied by the stack or the window that brings it on
// (`ScreenGroundRule`). `ScreenGroundGuardTests` lists a screen missing here.

extension ChannelCreationViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension ChannelJoinRequestsViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension ConversationInfoPageViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension ConversationThreadViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension GroupMemberPickerViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension GroupNameViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension MessageRequestsViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension MessagesInboxViewController: GroundedScreen { var ground: ScreenGround { .content } }
extension NewMessageViewController: GroundedScreen { var ground: ScreenGround { .content } }
/// Media: a photo full screen.
extension ThreadPhotoViewerController: GroundedScreen { var ground: ScreenGround { .media } }
