import DesignSystem
import UIKit

/// A history row's "viewed" age stays alive (#3028): "now" turns into "1m"
/// on the minute clock's tick, with VoiceOver's words ("viewed 1 minute
/// ago") read again — no reload, the row redrawn only when its words change.
extension PostHistoryRowCell: TimeTicking {
    public func timeDidTick(now: Date) {
        guard let viewed = Self.viewedText(viewedAt, now: now), viewed != timeLabel.text else { return }
        timeLabel.text = viewed
        refreshEmbedAccessibility()
        wrapWidth = -1
        setNeedsLayout()
    }
}
