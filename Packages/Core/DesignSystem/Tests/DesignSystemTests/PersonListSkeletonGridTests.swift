import Testing
import UIKit
@testable import DesignSystem

/// The skeleton's rows on one grid (#2880): built and placed outside any
/// animation, at one pitch, never overlapping. Rows built in an animated
/// pass (a drawer's slide, a title folding) would fly in from a zero frame
/// and pile up at the top.
@MainActor
struct PersonListSkeletonGridTests {
    private func hosted(_ skeleton: PersonListSkeletonView) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.addSubview(skeleton)
        window.isHidden = false
        return window
    }

    /// The heading's band, then each row, in the skeleton's space.
    private func bands(_ skeleton: PersonListSkeletonView) -> [CGRect] {
        skeleton.debugBandFrames(in: skeleton)
    }

    /// Rows built in the pass of an animation block carried frame
    /// animations from a zero frame. Built now, they carry none, and stand
    /// at their final frames.
    @Test func rowsBuiltInsideAnAnimationLandAtTheirFinalFrames() {
        let skeleton = PersonListSkeletonView(
            avatarSize: 44, trailing: .timeBone, header: .sectionTitle, rowPadding: 10
        )
        let window = hosted(skeleton)
        defer { window.isHidden = true }
        skeleton.frame = CGRect(x: 0, y: 100, width: 402, height: 0)
        window.layoutIfNeeded()
        UIView.animate(withDuration: 1) {
            skeleton.frame = CGRect(x: 0, y: 100, width: 402, height: 700)
            skeleton.layoutIfNeeded()
        }
        #expect(skeleton.debugFrameAnimationCount == 0, "a row flies in from its zero frame")
        let frames = bands(skeleton)
        let band = SectionTitleView.barHeight(traits: skeleton.traitCollection)
        #expect(frames.count > 2)
        #expect(abs(frames[0].minY) < 0.5 && abs(frames[0].height - band) < 0.5)
        for (index, row) in frames.dropFirst().enumerated() {
            #expect(abs(row.minY - (band + CGFloat(index) * 64)) < 0.5, "row \(index) off the pitch")
            #expect(abs(row.height - 64) < 0.5)
        }
        skeleton.layer.removeAllAnimations()
    }

    /// A height that changes the row count while an animation runs (the
    /// title folding, the drawer's slide) rebuilds the rows out of it too.
    @Test func aRebuildInsideAnAnimationIsNotAnimated() {
        let skeleton = PersonListSkeletonView(trailing: .timeBone, lines: .preview, header: .largeTitle)
        let window = hosted(skeleton)
        defer { window.isHidden = true }
        skeleton.frame = CGRect(x: 0, y: 0, width: 402, height: 200)
        window.layoutIfNeeded()
        let before = bands(skeleton).count
        UIView.animate(withDuration: 1) {
            skeleton.frame = CGRect(x: 0, y: 0, width: 402, height: 800)
            skeleton.layoutIfNeeded()
        }
        #expect(bands(skeleton).count > before, "no rebuild for a taller view")
        #expect(skeleton.debugFrameAnimationCount == 0)
        skeleton.layer.removeAllAnimations()
    }

    /// Rows never overlap, whatever the height: each one its pitch, each
    /// one under the last.
    @Test(arguments: [1, 59, 61, 300, 437.5, 874] as [CGFloat])
    func rowsNeverOverlap(height: CGFloat) {
        let skeleton = PersonListSkeletonView(trailing: .timeBone, header: .sectionTitle)
        skeleton.frame = CGRect(x: 0, y: 0, width: 402, height: height)
        let frames = bands(skeleton)
        #expect(frames.count >= 2, "a band and at least one row")
        for (above, below) in zip(frames, frames.dropFirst()) {
            #expect(below.minY >= above.maxY - 0.5, "\(below) runs into \(above)")
        }
        for row in frames.dropFirst() {
            #expect(abs(row.height - skeleton.rowHeight) < 0.5, "a squeezed row")
        }
        #expect((frames.last?.maxY ?? 0) >= height, "the rows stop short of the view's foot")
    }

    /// The section title's band follows the text size, so the first row
    /// starts where the list's does at the largest size too.
    @Test func theSectionTitlesBandFollowsTheTextSize() {
        let skeleton = PersonListSkeletonView(trailing: .timeBone, header: .sectionTitle)
        skeleton.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        let window = hosted(skeleton)
        defer { window.isHidden = true }
        skeleton.frame = CGRect(x: 0, y: 0, width: 402, height: 600)
        window.layoutIfNeeded()
        let band = SectionTitleView.barHeight(traits: skeleton.traitCollection)
        #expect(band > SectionTitleView.Metrics.height, "the bar does not grow at this size")
        #expect(abs(bands(skeleton)[0].height - band) < 0.5)
    }
}
