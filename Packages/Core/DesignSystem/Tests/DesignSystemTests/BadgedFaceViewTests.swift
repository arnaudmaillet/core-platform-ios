import Testing
import UIKit
@testable import DesignSystem

/// A round badge on a round face, the face cut round it (#2719, #3151): both
/// come and go together, from wherever an interrupted change had got to.
@MainActor
struct BadgedFaceViewTests {
    private static let geometry = BadgedFaceView.Geometry(diameter: 40, badgeSide: 20, gap: 2, tipRadius: 2.5)

    private static func badged(in window: UIWindow? = nil) -> (view: BadgedFaceView, face: UIView, badge: UIView) {
        let face = UIView(), badge = UIView()
        let view = BadgedFaceView(face: face, badge: badge, geometry: geometry)
        window?.addSubview(view)
        view.layoutIfNeeded()
        return (view, face, badge)
    }

    /// The badge's centre is on the face's circle, on its diagonal.
    @Test func theBadgesCentreIsOnTheCircle() {
        let centre = Self.geometry.badgeCenter
        #expect(abs(hypot(centre.x - 20, centre.y - 20) - 20) < 0.001 && abs(centre.x - centre.y) < 0.001)
        let (view, face, badge) = Self.badged()
        #expect(face.frame == CGRect(x: 0, y: 0, width: 40, height: 40))
        #expect(badge.center == centre && badge.bounds.size == CGSize(width: 20, height: 20))
        #expect(view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize) == CGSize(width: 40, height: 40),
                "the badge changed the face's size")
    }

    /// Off screen it lands at once, whole both ways; a face with no badge
    /// carries no mask.
    @Test func outOfAWindowTheBadgeLandsAtOnce() throws {
        let (view, face, badge) = Self.badged()
        #expect(!view.showsBadge && badge.isHidden && face.layer.mask == nil)
        view.setBadgeShown(true, animated: true)
        #expect(view.showsBadge && !badge.isHidden && badge.alpha == 1 && badge.transform == .identity)
        let mask = try #require(face.layer.mask as? CAShapeLayer)
        #expect(mask.animationKeys() == nil && mask.path?.contains(Self.geometry.badgeCenter) == false, "the face is not cut")
        view.setBadgeShown(false, animated: false)
        #expect(badge.isHidden && badge.alpha == 0 && face.layer.mask == nil)
    }

    /// On screen the cut closes with the badge, on a spring; a change of mind
    /// before the end keeps the badge, and the first change's end undoes
    /// nothing.
    @Test func anInterruptedChangeEndsOnTheLastAnswer() async throws {
        guard !MotionPreference.reducesMotion else { return }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        let (view, face, badge) = Self.badged(in: window)
        view.setBadgeShown(true, animated: false)
        view.setBadgeShown(false, animated: true)
        let mask = try #require(face.layer.mask as? CAShapeLayer)
        #expect(mask.animation(forKey: "cut") is CASpringAnimation, "the cut does not close with the badge")
        #expect(!badge.isHidden && badge.alpha == 0, "the badge left before its spring")
        view.setBadgeShown(true, animated: true)
        for _ in 0..<150 where mask.animation(forKey: "cut") != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(view.showsBadge && !badge.isHidden && badge.alpha == 1 && face.layer.mask === mask)
    }
}
