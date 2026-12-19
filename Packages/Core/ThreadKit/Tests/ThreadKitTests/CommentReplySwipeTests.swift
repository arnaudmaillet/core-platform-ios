import CoreModels
import CoreNavigation
import Testing
import UIKit
@testable import ThreadKit

/// SWIPE LEFT ON A COMMENT OR A MESSAGE TO REPLY (#3043): one gesture in
/// `CommentRowView`, claimed through the gesture contract, ahead of the
/// screen's stages and the comments' tabs; a tap no longer replies.
///
/// A real drag cannot be injected headless: the claim and the feel are asked
/// through the swipe's own seams (`debugTouch`, `follow`, `debugRelease`),
/// which are the paths the pan's callbacks run.
@Suite(.serialized)
@MainActor
struct CommentReplySwipeTests {
    /// A comment's cell in a window, its row answerable unless told.
    @MainActor
    private final class Rig {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let cell = CommentCell(frame: CGRect(x: 0, y: 100, width: 402, height: 80))
        var replies = 0

        init(answerable: Bool = true) {
            window.addSubview(cell)
            window.isHidden = false
            cell.row.configure(with: CommentDisplayModel(
                id: "c1", authorID: ProfileID("a1"), authorName: "Ava", metaText: "2h",
                body: "Weekend build log", avatarURL: nil
            ))
            if answerable { cell.row.onReply = { [weak self] in self?.replies += 1 } }
            cell.layoutIfNeeded()
        }

        deinit { MainActor.assumeIsolated { window.isHidden = true } }

        var row: CommentRowView { cell.row }
        var swipe: CommentReplySwipe { cell.row.replySwipe }

        /// A touch starting `trailingGap` points from the screen's trailing
        /// edge, on the row's body.
        func touch(trailingGap: CGFloat) {
            let origin = CGPoint(x: window.bounds.maxX - trailingGap, y: cell.frame.midY)
            swipe.debugTouch(at: origin, on: row.bodyTextLabel)
        }
    }

    // MARK: - The claim

    /// The pure rule: leftward, mostly horizontal, outside the 28 pt edge
    /// strip, on a row that can be answered.
    @Test func theRowClaimsOnlyALeftwardInteriorDragItCanAnswer() {
        let leftward = CGPoint(x: -600, y: 40)
        #expect(CommentReplySwipe.claims(velocity: leftward, trailingGap: 200, canReply: true))
        #expect(!CommentReplySwipe.claims(velocity: leftward, trailingGap: 20, canReply: true), "the edge strip")
        #expect(!CommentReplySwipe.claims(velocity: CGPoint(x: -100, y: 400), trailingGap: 200, canReply: true),
                "a vertical drag")
        #expect(!CommentReplySwipe.claims(velocity: CGPoint(x: 600, y: 0), trailingGap: 200, canReply: true),
                "a rightward drag")
        #expect(!CommentReplySwipe.claims(velocity: leftward, trailingGap: 200, canReply: false), "no reply")
    }

    /// The claim reaches the contract: the screen's stages (`isClaimed`)
    /// and the tabs pager (`claimsHorizontalDrag`) see the row's drag as the
    /// content's — from the interior, not from the edge strip, and not on a
    /// row that cannot be answered.
    @Test func theClaimReachesTheStagesAndThePager() {
        let rig = Rig()
        let point = rig.row.bodyTextLabel.convert(CGPoint(x: 4, y: 4), to: rig.window)
        rig.touch(trailingGap: 200)
        #expect(SwipeContent.isClaimed(at: point, slot: .leftward, in: rig.window))
        #expect(!SwipeContent.isClaimed(at: point, slot: .fromTrailingEdge, in: rig.window), "the edge slot")
        #expect(!SwipeContent.isClaimed(at: point, slot: .upward, in: rig.window), "a vertical drag")
        #expect(rig.row.claimsHorizontalDrag(velocity: CGPoint(x: -500, y: 0)))

        rig.touch(trailingGap: 12)
        #expect(!rig.row.claimsHorizontalDrag(velocity: CGPoint(x: -500, y: 0)), "the pager lost the edge strip")

        let silent = Rig(answerable: false)
        silent.touch(trailingGap: 200)
        let silentPoint = silent.row.bodyTextLabel.convert(CGPoint(x: 4, y: 4), to: silent.window)
        #expect(!SwipeContent.isClaimed(at: silentPoint, slot: .leftward, in: silent.window))
        #expect(!silent.row.claimsHorizontalDrag(velocity: CGPoint(x: -500, y: 0)))
    }

    /// A row on its way or failed cannot be answered: no claim, no menu item,
    /// no VoiceOver action.
    @Test func aRowOnItsWayOrFailedHasNoReply() {
        for delivery in [CommentRowView.Delivery.sending, .failed] {
            let rig = Rig()
            rig.row.setDelivery(delivery, time: "2h")
            #expect(!rig.row.canReply)
            #expect(!rig.row.menuElements().contains { $0.title == "Reply" })
            rig.touch(trailingGap: 200)
            #expect(!rig.row.claimsHorizontalDrag(velocity: CGPoint(x: -500, y: 0)))
        }
    }

    // MARK: - The feel

    /// The row follows with resistance, never past its cap.
    @Test func theRowFollowsWithResistanceAndACap() {
        #expect(CommentReplySwipe.travel(forTranslationX: 40) == 0, "a rightward drag moved the row")
        #expect(CommentReplySwipe.travel(forTranslationX: -50) == 50 * CommentReplySwipe.resistance)
        #expect(CommentReplySwipe.travel(forTranslationX: -1000) == CommentReplySwipe.maximumTravel)
        #expect(CommentReplySwipe.maximumTravel > CommentReplySwipe.threshold)
    }

    /// Past the threshold the arrow is full and the impact is armed, once;
    /// back under it, it re-arms. Released past it, the reply is armed and
    /// the row goes home; short of it, nothing happens.
    @Test func theThresholdDecidesTheRelease() {
        let rig = Rig()
        rig.swipe.follow(travel: CommentReplySwipe.threshold / 2)
        #expect(!rig.swipe.debugIsArmed)
        #expect(rig.swipe.debugArrow.alpha > 0 && rig.swipe.debugArrow.alpha < 1, "the arrow does not grow in")
        rig.swipe.debugRelease(replying: CommentReplySwipe.replies(atTravel: rig.swipe.travel))
        #expect(rig.replies == 0, "a short release replied")
        #expect(rig.row.transform == .identity)

        rig.swipe.follow(travel: CommentReplySwipe.threshold + 4)
        #expect(rig.swipe.debugIsArmed, "the threshold's impact did not arm")
        #expect(rig.swipe.debugArrow.alpha > 0.99, "the arrow is not full at the threshold")
        #expect(rig.row.transform.tx < 0, "the row does not follow the finger")
        rig.swipe.follow(travel: CommentReplySwipe.threshold - 10)
        #expect(!rig.swipe.debugIsArmed, "falling back under the threshold did not re-arm")
        rig.swipe.follow(travel: CommentReplySwipe.threshold + 10)
        rig.swipe.debugRelease(replying: CommentReplySwipe.replies(atTravel: rig.swipe.travel))
        #expect(rig.replies == 1, "a release past the threshold did not reply")
        #expect(rig.row.transform == .identity, "the row did not go home")
    }

    // MARK: - The tap and the equivalents

    /// ⚠️ A TAP NO LONGER REPLIES: the row's tap begins only to send a failed
    /// row again.
    @Test func aTapNoLongerReplies() throws {
        let rig = Rig()
        let tap = try #require(rig.row.gestureRecognizers?.first {
            $0 is UITapGestureRecognizer && $0.delegate === rig.row
        })
        #expect(!rig.row.gestureRecognizerShouldBegin(tap), "a tap on the body still begins")
        var retried = 0
        rig.row.onRetry = { retried += 1 }
        #expect(rig.row.gestureRecognizerShouldBegin(tap), "a failed row's tap no longer retries")
        #expect(rig.replies == 0)
    }

    /// Never a gesture alone: "Reply" heads the comment menu and is a
    /// VoiceOver custom action; neither on a row that cannot be answered.
    @Test func replyIsInTheMenuAndAVoiceOverAction() throws {
        let rig = Rig()
        #expect(rig.row.menuElements().first?.title == "Reply")
        let action = try #require(rig.row.accessibilityCustomActions?.first)
        #expect(action.name == "Reply")
        _ = action.actionHandler?(action)
        #expect(rig.replies == 1)

        let silent = Rig(answerable: false)
        #expect(silent.row.menuElements().first?.title != "Reply")
        #expect(silent.row.accessibilityCustomActions == nil)
    }
}
