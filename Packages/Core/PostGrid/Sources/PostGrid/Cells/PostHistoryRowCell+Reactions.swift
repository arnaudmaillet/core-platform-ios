import CoreModels
import UIKit

/// A Rows row draws its post's number as every card does (#3216): every
/// reaction, live (`PostCardStaking.bindCount`). A count, never the viewer's.
extension PostHistoryRowCell: PostCardLikeReadout {
    public func setViewerStake(_ total: Int) {}

    public var postLikeCount: Int64? { post?.reactionCount }

    public func showLikeCount(_ count: Int64, besideLikes: Int64) {
        guard var drawn = post, let shown = drawn.reactionCount, shown != count + besideLikes else { return }
        drawn.reactionCount = count + besideLikes
        updateCounts(from: drawn)
    }
}
