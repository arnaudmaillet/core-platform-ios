import Testing
import UIKit
@testable import Transitions

/// An ordinary screen riding the hero's window (#3229): scaled and cut as one
/// block on the way, and exactly as it was once the flight is over.
@MainActor
struct ZoomRidingPageTests {
    private static let bounds = CGRect(x: 0, y: 0, width: 400, height: 800)

    @MainActor
    private struct Screen {
        let root = ZoomStageView(frame: ZoomRidingPageTests.bounds)
        let content = UIView(frame: ZoomRidingPageTests.bounds)
        let page: ZoomRidingPage
        init() {
            root.addSubview(content)
            page = ZoomRidingPage(view: root)
        }
    }

    private static func state(_ card: CGRect, settling: Bool = false) -> ZoomDismissState {
        ZoomDismissState(progress: 0.5, card: card, cornerRadius: 30, isSettling: settling)
    }

    /// What the screen adds stands on the stage, in the order it asked for.
    @Test func theScreensViewsStandOnTheStage() {
        let screen = Screen(), root = screen.root
        let over = UIView(), under = UIView(), front = UIView()
        root.insertSubview(over, aboveSubview: screen.content)
        root.insertSubview(under, belowSubview: screen.content)
        root.insertSubview(front, at: 0)
        root.bringSubviewToFront(front)
        #expect(root.stage.subviews == [under, screen.content, over, front])
        root.sendSubviewToBack(front)
        #expect(root.stage.subviews == [front, under, screen.content, over])
        #expect(root.subviews == [root.stage])
        // Its guides and anchors are the root's still.
        let pinned = UIView()
        pinned.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(pinned)
        NSLayoutConstraint.activate([
            pinned.topAnchor.constraint(equalTo: root.topAnchor, constant: 40),
            pinned.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            pinned.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            pinned.heightAnchor.constraint(equalToConstant: 50),
        ])
        root.layoutIfNeeded()
        #expect(pinned.frame == CGRect(x: 0, y: 40, width: 400, height: 50))
    }

    /// Covering the card, its middle in the card's, and nothing laid out again.
    @Test func thePageCoversTheCard() {
        let screen = Screen()
        let card = CGRect(x: 100, y: 200, width: 200, height: 300)
        screen.page.ride(Self.state(card))
        #expect(screen.page.isRiding)
        #expect(screen.content.frame == Self.bounds, "the page was laid out again")
        let drawn = screen.root.layer.convert(screen.content.bounds, from: screen.content.layer)
        #expect(abs(drawn.width - 200) < 0.01 && abs(drawn.height - 400) < 0.01, "\(drawn)")
        #expect(abs(drawn.midX - card.midX) < 0.01 && abs(drawn.midY - card.midY) < 0.01, "\(drawn)")
    }

    /// ⚠️ Cut ONCE, at the card: a mask scaled with the page cut it a second
    /// time, inside the card (filmed 2026-12-30).
    @Test func theWindowIsTheCardAndNothingScalesIt() throws {
        let screen = Screen()
        let card = CGRect(x: 100, y: 200, width: 200, height: 300)
        screen.page.ride(Self.state(card))
        let window = try #require(screen.root.mask)
        #expect(window.frame == card && window.layer.cornerRadius == 30)
        #expect(CATransform3DIsIdentity(screen.root.layer.sublayerTransform))
        #expect(!screen.root.stage.subviews.contains(window))
    }

    /// ⚠️ THE SCREEN TAKES TOUCHES AGAIN. The mask went on the stage when it
    /// was taken off: invisible, over everything, so no gesture closed the
    /// screen again (filmed 2026-12-30).
    @Test func theEndGivesTheScreenBack() {
        let screen = Screen()
        for _ in 0..<2 {
            screen.page.ride(Self.state(CGRect(x: 100, y: 200, width: 200, height: 300)))
            #expect(screen.page.setOpacity(0.3))
            screen.page.end()
            #expect(!screen.page.isRiding && screen.root.mask == nil && screen.root.alpha == 1)
            #expect(CATransform3DIsIdentity(screen.root.stage.layer.sublayerTransform))
            #expect(screen.root.subviews == [screen.root.stage])
            #expect(screen.root.stage.subviews == [screen.content], "something was left over the screen")
            #expect(screen.root.hitTest(CGPoint(x: 200, y: 400), with: nil) === screen.content)
        }
    }

    @Test func itsOpacityIsItsOwnOnlyWhileItRides() {
        let screen = Screen()
        #expect(!screen.page.setOpacity(0.3) && screen.root.alpha == 1)
        screen.page.ride(Self.state(CGRect(x: 100, y: 200, width: 200, height: 300)))
        #expect(screen.page.setOpacity(0.3))
        #expect(abs(screen.root.alpha - 0.3) < 0.001)
        screen.page.animateOpacity(CAKeyframeAnimation(keyPath: "opacity"))
        #expect(screen.root.layer.animationKeys()?.count == 1)
        screen.page.animateOpacity(nil)
        #expect(screen.root.layer.animationKeys()?.isEmpty != false)
    }

    /// Caught during a spring, the page drops what the release left running.
    @Test func aHeldStateDropsTheSpring() {
        let screen = Screen()
        let window = UIWindow(frame: Self.bounds)
        window.addSubview(screen.root)
        window.isHidden = false
        defer { window.isHidden = true }
        screen.page.ride(Self.state(CGRect(x: 100, y: 200, width: 200, height: 300)))
        UIView.animate(withDuration: 0.4) { screen.page.ride(Self.state(Self.bounds, settling: true)) }
        let stage = screen.root.stage.layer
        #expect(stage.animationKeys()?.isEmpty == false, "nothing animates: the test proves nothing")
        screen.page.ride(Self.state(CGRect(x: 40, y: 80, width: 320, height: 640)))
        #expect(stage.animationKeys()?.isEmpty != false)
        #expect(screen.root.mask?.layer.animationKeys()?.isEmpty != false)
    }
}
