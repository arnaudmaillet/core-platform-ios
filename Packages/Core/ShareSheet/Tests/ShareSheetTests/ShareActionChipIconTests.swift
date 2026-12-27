import DesignSystem
import Testing
import UIKit
@testable import ShareSheet

/// A chip whose action leaves the sheet up plays its icon's animation when it
/// is tapped (#3179): Copy Link, and no other.
@MainActor
struct ShareActionChipIconTests {
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))

    private func chip(motion: AnimatedIcon.Symbol?, action: @escaping () -> Void) -> ShareActionChip {
        let chip = ShareActionChip(title: "Copy Link", symbol: "core.link", prominent: false, motion: motion, action: action)
        chip.frame = CGRect(x: 0, y: 0, width: 80, height: 90)
        window.addSubview(chip)
        window.isHidden = false
        window.layoutIfNeeded()
        return chip
    }

    @Test func aTapPlaysTheLinkAndCopiesAtOnce() {
        var copies = 0
        let link = chip(motion: .link) { copies += 1 }
        #expect(!link.debugIconMoves)
        link.debugTap()
        #expect(link.debugIconMoves && copies == 1)
        #expect(link.debugCaption == "Copy Link" && link.debugSpokenLabel == "Copy Link")
    }

    @Test func aChipGivenNoMotionStaysStill() {
        let still = chip(motion: nil) {}
        still.debugTap()
        #expect(!still.debugIconMoves)
    }
}
