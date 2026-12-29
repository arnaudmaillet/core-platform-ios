import Testing
import UIKit
@testable import DesignSystem

/// The owner's device, 2026-12-03: back from a conversation, the inbox's
/// selector grew into place and its platter's ring read 2.3pt short while it
/// did. The titles were laid out on that ring, then jumped 2.7pt when the true
/// one was read at rest. A ring read while the strip is drawn scaled is not
/// kept, the first one included (#3225); the one at rest is.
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

    /// The profile's strip enters the bar while the bar's glass morphs: the
    /// first ring it could read is one of the morph's (#3225).
    @Test func aFirstRingReadWhileTheStripGrowsIsNotKept() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        defer { window.isHidden = true }
        let strip = PagedTabBar(titles: ["Posts", "Channels"], style: .navigationTitle)
        strip.hosting = .platter
        strip.frame = CGRect(x: 0, y: 0, width: 300, height: 36)
        strip.layoutIfNeeded()
        strip.debugEndPillLayout()
        let stated = strip.debugPillInViewport

        // Mid-growth: the item scaled, a ring of 1 × 3 pt for now.
        let platter = UIView(frame: CGRect(x: 20, y: 100, width: 302, height: 42))
        platter.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        window.addSubview(platter)
        strip.frame.origin = CGPoint(x: 1, y: 3)
        platter.addSubview(strip)
        strip.setNeedsLayout()
        strip.layoutIfNeeded()
        let growing = strip.debugPillInViewport
        #expect(abs(growing.height - stated.height) < 0.05 && abs(growing.midX - stated.midX) < 0.05,
                "the pill took a ring of the morph: \(growing), not \(stated)")

        // At rest, the ring is the stated 4 pt: nothing moves.
        platter.transform = .identity
        platter.bounds.size = CGSize(width: 308, height: 44)
        strip.frame.origin = CGPoint(x: 4, y: 4)
        strip.setNeedsLayout()
        strip.layoutIfNeeded()
        let rest = strip.debugPillInViewport
        #expect(abs(rest.height - stated.height) < 0.05 && abs(rest.midX - stated.midX) < 0.05,
                "the pill moved once at rest: \(rest), not \(stated)")
    }

    @Test func aFirstRingWaitsForTheStripsOwnSizeOrTheLastAsk() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        defer { window.isHidden = true }
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
        window.addSubview(view)
        view.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        let ring = CGSize(width: 4, height: 4)
        let thin = CGSize(width: 2, height: 2)
        #expect(!SelectorHosting.platter.takes(ring, over: nil, around: view), "a first reading, mid-growth")
        #expect(SelectorHosting.platter.takes(ring, over: nil, around: view, lastAsk: true), "always drawn scaled")
        #expect(!SelectorHosting.platter.takes(thin, over: ring, around: view, lastAsk: true), "a kept ring stands")
        view.transform = CGAffineTransform(scaleX: 0.997, y: 0.997)
        #expect(!SelectorHosting.platter.takes(ring, over: nil, around: view), "0.3 pt from its own size")
        view.transform = .identity
        #expect(SelectorHosting.platter.takes(ring, over: nil, around: view), "a first reading, at rest")
        view.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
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
