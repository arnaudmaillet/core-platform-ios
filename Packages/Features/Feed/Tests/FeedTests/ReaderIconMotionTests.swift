import CoreModels
import Testing
import UIKit
@testable import Feed

/// The reader's ♥ and ☆ (#3179): each moves on its own tap, and a page swiped
/// past makes no icon.
@MainActor
struct ReaderIconMotionTests {
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 200))

    private func show(_ view: UIView) {
        view.frame = CGRect(x: 0, y: 50, width: 390, height: 60)
        window.addSubview(view)
        window.isHidden = false
        window.layoutIfNeeded()
    }

    @Test func theAuthorLinesIconsAreMadeByTheirOwnTap() throws {
        let line = SnapAuthorLineActions()
        show(line)
        for id in ["a", "b", "c"] {
            line.subject = PostID(id)
            line.setLiked(id == "b")
            line.setSaved(id != "b")
        }
        #expect(line.icons.isEmpty, "a page swiped past made an icon")
        line.onAction = { [weak line] action in
            if action == .like { line?.setLiked(true) } else { line?.setSaved(false) }
        }
        for (action, count) in [(SnapAuthorLineActions.Action.like, 1), (.save, 2)] {
            let button = try #require(line.subviews.compactMap { $0 as? UIButton }.first {
                $0.accessibilityIdentifier == "feed.snap.author-actions.\(action)"
            })
            button.sendActions(for: .primaryActionTriggered)
            #expect(line.icons.count == count && line.icons[action]?.isMoving == true)
            let icon = try #require(line.icons[action])
            #expect(icon.role == .overMedia && icon.restInk == SnapAuthorLineActions.restInk, "it moves as it stands")
        }
        line.subject = PostID("d")
        #expect(line.icons.values.allSatisfy { !$0.isMoving }, "another post took the motion")
    }

    @Test func theLikePillsHeartIsMadeByItsTap() {
        let pill = SnapRailBoostButton()
        show(pill)
        pill.setSpentTotal(5)
        pill.isOverMedia = true
        pill.setSpentTotal(0)
        #expect(pill.likeIcon == nil)
        pill.onBoost = { [weak pill] _ in pill?.setSpentTotal(1) }
        pill.sendActions(for: .primaryActionTriggered)
        #expect(pill.likeIcon?.isMoving == true && pill.likeIcon?.role == .overMedia)
        pill.setSpentTotal(2)
        #expect(pill.likeIcon?.isMoving == true, "the same state, said again")
    }
}
