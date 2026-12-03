import Testing
import UIKit
@testable import DesignSystem

/// The owner's device, 2026-12-03: back from a conversation, the inbox's
/// selector grew into place and its platter's ring read 2.3pt short while it
/// did. The titles were laid out on that ring, then jumped 2.7pt when the true
/// one was read at rest. A ring read while the strip is drawn scaled is not
/// kept; the first reading is, and the one at rest is.
@MainActor
struct PagedTabBarPlatterRingTests {
    @Test func aRingReadWhileTheStripGrowsIsNotKept() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        defer { window.isHidden = true }
        let strip = PagedTabBar(titles: ["Chats", "Requests", "Suggestions"], style: .navigationTitle)
        strip.hosting = .platter
        // A platter 6pt larger on every side, centred on the strip.
        let platter = UIView(frame: CGRect(x: 20, y: 100, width: 312, height: 56))
        window.addSubview(platter)
        strip.frame = CGRect(x: 6, y: 6, width: 300, height: 44)
        platter.addSubview(strip)
        strip.setNeedsLayout()
        strip.layoutIfNeeded()
        let atRest = strip.preferredWidth(at: .regular)

        // Mid-growth: the item scaled, its glass a ring of 10pt for now.
        platter.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        platter.bounds.size = CGSize(width: 320, height: 64)
        strip.frame.origin = CGPoint(x: 10, y: 10)
        #expect(SelectorHosting.isDrawnScaled(strip))
        strip.setNeedsLayout()
        strip.layoutIfNeeded()
        #expect(abs(strip.preferredWidth(at: .regular) - atRest) < 0.01, "a ring read mid-growth was kept")

        // At its own size: the ring it reads now is taken.
        platter.transform = .identity
        #expect(!SelectorHosting.isDrawnScaled(strip))
        strip.setNeedsLayout()
        strip.layoutIfNeeded()
        #expect(abs(strip.preferredWidth(at: .regular) - (atRest - 8)) < 0.01, "the ring at rest was not taken")
    }

    @Test func theFirstRingIsTakenWhatever() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        defer { window.isHidden = true }
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
        window.addSubview(view)
        view.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        let ring = CGSize(width: 4, height: 4)
        let thin = CGSize(width: 2, height: 2)
        #expect(SelectorHosting.platter.takes(ring, over: nil, around: view), "the first reading")
        #expect(!SelectorHosting.platter.takes(thin, over: ring, around: view), "mid-growth")
        #expect(!SelectorHosting.platter.takes(nil, over: ring, around: view), "no platter found mid-growth")
        #expect(SelectorHosting.standalone.takes(nil, over: ring, around: view), "off a platter")
        #expect(!SelectorHosting.platter.takes(ring, over: ring, around: view), "the same reading")
        view.transform = .identity
        #expect(SelectorHosting.platter.takes(thin, over: ring, around: view), "at rest")
        #expect(SelectorHosting.platter.takes(nil, over: ring, around: view), "at rest, no platter")
        view.removeFromSuperview()
        #expect(!SelectorHosting.platter.takes(nil, over: ring, around: view), "off screen, the ring stands")
        #expect(SelectorHosting.platter.takes(ring, over: nil, around: view), "off screen, a first reading")
    }
}
