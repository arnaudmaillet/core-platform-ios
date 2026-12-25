import DesignSystem
import UIKit

/// The writing row stands at the conversation's foot, over its own soft edge
/// (`composerEdge`): the stack's band, over the screens, blurred the row's
/// lower third (the owner's capture, 2026-12-26, #3160). A bare footer has no
/// bar, so its foot is the stack's band (#2236).
extension ConversationThreadViewController: BottomEdgeDeclaring {
    var bottomEdge: ScreenBottomEdge {
        mode == .full && !footerIsBare ? .underOwnBar : .standard
    }
}
