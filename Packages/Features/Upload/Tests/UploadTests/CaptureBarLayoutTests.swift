import Testing
import UIKit
@testable import Upload

/// How a bottom bar's geometry is read from its platters, `[strip] ---- [strip]`.
@MainActor
struct CaptureBarLayoutTests {
    /// ⚠️ Read with slack in the flexible space, the bar's gap is KEPT — the
    /// slack does not pass for gap — while margin and platter are measured.
    /// Read flush, the gap is what stands between the two platters.
    @Test func theGapIsReadOnlyWhileTheFlexibleSpaceHoldsNothing() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.isHidden = false
        defer { window.isHidden = true }
        func strip(platterX: CGFloat, width: CGFloat) -> UIView {
            let platter = UIView(frame: CGRect(x: platterX, y: 800, width: width + 12, height: 48))
            let view = UIView(frame: CGRect(x: 6, y: 6, width: width, height: 36))
            platter.addSubview(view)
            window.addSubview(platter)
            return view
        }
        // Platters: 30…192 and 300…348 — 108 between them, 88 of it slack.
        let selector = strip(platterX: 30, width: 150)
        let close = strip(platterX: 300, width: 36)

        let kept = try #require(BottomBarShare.measure(leading: selector, trailing: close, flush: false, keepingGap: 20))
        #expect(kept == ToolbarGeometry(margin: 30, platter: 12, gap: 20), "the gap kept: \(kept)")

        close.superview?.frame.origin.x = 222
        let flush = try #require(BottomBarShare.measure(leading: selector, trailing: close, flush: true, keepingGap: 20))
        #expect(flush.gap == 30, "flush, the gap is read: \(flush)")
    }
}
