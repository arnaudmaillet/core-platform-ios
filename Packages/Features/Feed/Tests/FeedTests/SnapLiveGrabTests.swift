import CoreModels
import CoreNavigation
import MediaCore
import MediaCoreFixtures
import Testing
import Transitions
import UIKit
@testable import Feed
@testable import PostSurfaces

/// THE LIVE GRAB (#1915, the owner 2026-10-29, after filming Instagram,
/// TikTok and Douyin): a grab moves the live page, its whole interface on
/// it — nothing fades while the finger holds it; a commit fades it inside
/// the release spring, a cancel gives it back whole.
@MainActor
struct SnapLiveGrabTests {
    private static let container = CGRect(x: 0, y: 0, width: 390, height: 844)

    private func makeCell() -> SnapFeedCell {
        let cell = SnapFeedCell(frame: Self.container)
        cell.applyChromeInsets(UIEdgeInsets(top: 103, left: 0, bottom: 34, right: 0))
        cell.configure(
            with: FeedItemDisplayModel(
                id: PostID("post-0000"), authorID: ProfileID("profile-1"), authorName: "Ava",
                metaText: "@ava · 3m", avatarURL: nil, caption: "caption",
                mediaURL: URL(string: "mock://media/0.jpg"), mediaKind: .image, thumbnailURL: nil,
                audioText: "Original sound · @ava", likeCount: 0, timestampText: "5 days"
            ),
            pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            videoPlayback: nil
        )
        cell.layoutIfNeeded()
        return cell
    }

    private static let card = CGRect(x: 60, y: 200, width: 270, height: 585)

    /// Held: the interface rides the card — moved and scaled with the page,
    /// at full opacity — and takes no touch.
    @Test func theInterfaceRidesTheGrabWhole() throws {
        let cell = makeCell()
        let chrome = cell.debugChrome
        let resting = chrome.convert(chrome.bounds, to: cell.contentView)
        try #require(resting.width > 0)

        cell.beginLiveGrab()
        #expect(cell.isLiveGrab)
        cell.setEngagedDismissal(ZoomDismissState(progress: 0.6, card: Self.card, cornerRadius: 30, isSettling: false))

        let moved = chrome.convert(chrome.bounds, to: cell.contentView)
        #expect(moved.width < resting.width * 0.9, "the interface stood still while the page left: \(moved)")
        #expect(abs(moved.midX - Self.card.midX) < 1 && abs(moved.midY - Self.card.midY) < 1,
                "the interface is not on the card: \(moved)")
        #expect(cell.debugStageAlphas.allSatisfy { $0 == 1 }, "the interface faded under the finger")
        #expect(cell.debugStagesTakeTouches == false, "the held page takes the finger's touches")
    }

    /// The grab is staged in the commit that first puts the flight's card on
    /// screen, and that card's surface has been primed but has not drawn: the
    /// page keeps its own picture until the flight's gate hands it over, or
    /// the card's cover shows through for a frame (#3003, the owner's film).
    @Test func thePageKeepsItsPictureUntilTheCardDrawsIt() {
        let cell = makeCell()
        cell.beginLiveGrab()
        cell.setEngagedDismissal(ZoomDismissState(
            progress: 0, card: Self.container, cornerRadius: 50, isSettling: false
        ))
        #expect(cell.mediaCard.alpha > 0.99, "the page's picture left at the grab: the card's cover showed")

        cell.pageGrab.handMediaToCard()
        #expect(cell.mediaCard.alpha < 0.01, "the picture is drawn twice once the card draws it")

        cell.endEngagedDismissal()
        #expect(cell.mediaCard.alpha > 0.99, "the page did not get its picture back")
    }

    /// A commit fades the interface in the release spring; a cancel keeps it.
    @Test(arguments: [(CGFloat(1), CGFloat(0)), (0, 1)])
    func theReleaseDecidesTheFade(_ progress: CGFloat, _ alpha: CGFloat) {
        let cell = makeCell()
        cell.beginLiveGrab()
        cell.setEngagedDismissal(ZoomDismissState(progress: 0.6, card: Self.card, cornerRadius: 30, isSettling: false))
        cell.setEngagedDismissal(ZoomDismissState(progress: progress, card: Self.card, cornerRadius: 30, isSettling: true))
        #expect(cell.debugStageAlphas.allSatisfy { $0 == alpha })
    }

    /// The end gives the page back exactly: identity, opaque, touchable.
    @Test func theEndGivesThePageBack() {
        let cell = makeCell()
        cell.beginLiveGrab()
        cell.setEngagedDismissal(ZoomDismissState(progress: 1, card: Self.card, cornerRadius: 30, isSettling: true))
        cell.endEngagedDismissal()
        #expect(!cell.isLiveGrab)
        #expect(cell.debugStageAlphas.allSatisfy { $0 == 1 })
        #expect(cell.debugStagesTakeTouches)
        #expect(cell.contentView.mask == nil)
        let chrome = cell.debugChrome
        #expect(chrome.convert(chrome.bounds, to: cell.contentView) == cell.contentView.bounds)
    }

    /// A grab during a cancel's spring (#2362) is told the caught pose as a
    /// held state mid-spring: the page drops what the release left in flight,
    /// or its additive animations keep adding their remainder onto the caught
    /// pose and the page parts from the card until the spring ends.
    @Test func aHeldStateAfterAReleaseDropsTheReleasesAnimations() {
        let window = UIWindow(frame: Self.container)
        defer {
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        let cell = makeCell()
        window.addSubview(cell)
        window.isHidden = false
        cell.beginLiveGrab()
        cell.setEngagedDismissal(ZoomDismissState(progress: 0.2, card: Self.card, cornerRadius: 30, isSettling: false))
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0) {
            cell.setEngagedDismissal(ZoomDismissState(
                progress: 0, card: Self.container, cornerRadius: 50, isSettling: true
            ))
        }
        #expect(cell.debugGrabAnimates, "the release spring animated nothing; the test proves nothing")

        let caught = CGRect(x: 30, y: 100, width: 330, height: 714)
        cell.setEngagedDismissal(ZoomDismissState(progress: 0.1, card: caught, cornerRadius: 40, isSettling: false))
        #expect(!cell.debugGrabAnimates, "the release's animations still run under the caught pose")
        let chrome = cell.debugChrome
        let posed = chrome.convert(chrome.bounds, to: cell.contentView)
        #expect(abs(posed.midX - caught.midX) < 1 && abs(posed.midY - caught.midY) < 1)
    }
}
