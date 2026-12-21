import DesignSystem
import UIKit

/// A comment's age stays alive (#3028): "now" turns into "1m" on the minute
/// clock's tick, with no reload. A conversation's message shows its hour,
/// which never moves, so only a comment's age follows the clock.
extension CommentRowView: TimeTicking {
    /// The header line: the name, the time (an age, or a message's hour),
    /// and the held marker. VoiceOver hears the age spoken ("5 minutes ago").
    func showHeader(_ model: CommentDisplayModel, clock: MinuteClock = .shared) {
        liveHeader = model.metaAge.map { (model.authorName, model.isHeld, $0) }
        if liveHeader == nil { clock.unfollow(self) } else { clock.follow(self) }
        let spoken = model.metaAge.map { TimeText.spoken($0, as: .age, now: clock.now) }
        renderHeader(name: model.authorName, meta: model.metaText, spoken: spoken, isHeld: model.isHeld)
    }

    public func timeDidTick(now: Date) {
        guard let live = liveHeader, delivery == nil else { return }
        let meta = TimeText.string(live.age, as: .age, now: now)
        guard headerTextLabel.text?.contains(" · \(meta)") != true else { return }
        renderHeader(name: live.name, meta: meta, spoken: TimeText.spoken(live.age, as: .age, now: now), isHeld: live.isHeld)
    }

    private func renderHeader(name: String, meta: String, spoken: String?, isHeld: Bool) {
        headerTextLabel.text = isHeld ? "\(name) · \(meta) · \(Self.heldMarker)" : "\(name) · \(meta)"
        headerTextLabel.accessibilityLabel = spoken.map { time in
            [authorMark.spoken(name), time, isHeld ? Self.heldMarker : nil].compactMap(\.self).joined(separator: ", ")
        }
    }
}
