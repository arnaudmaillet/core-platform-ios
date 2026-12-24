import DesignSystem
import Testing
import UIKit
@testable import Feed

private func cue(_ id: String, at: TimeInterval? = nil) -> SubtitleCue {
    SubtitleCue(id: id, text: "A longer semantic thought \(id) worth reading.", at: at)
}

@MainActor
struct SnapSubtitleViewTests {
    private func makeView(_ cues: [SubtitleCue]) -> SnapSubtitleView {
        let view = SnapSubtitleView(frame: CGRect(x: 0, y: 0, width: 350, height: 50))
        view.setCues(cues)
        return view
    }

    private func cueAnimation(_ view: SnapSubtitleView) -> CAKeyframeAnimation? {
        view.debugRow.layer.animation(forKey: "subtitle-cue") as? CAKeyframeAnimation
    }

    // MARK: - Segment envelopes

    /// The first appearance: dark lead-in, fade-in, then clamped at full
    /// opacity until the successor arrives — persistence means no segment
    /// ever closes back to 0.
    @Test func firstSegmentFadesInAndFillsForwards() {
        let animation = SnapSubtitleView.segmentAnimation(fadingIn: true)
        #expect((animation.values as? [NSNumber])?.map(\.doubleValue) == [0, 0, 1, 1])
        #expect(animation.fillMode == .forwards)
        #expect(!animation.isRemovedOnCompletion)
        let expected = SnapSubtitleView.leadInDelay + SnapSubtitleView.fadeDuration
            + SnapSubtitleView.cueInterval
        #expect(abs(animation.duration - expected) < 0.001)
    }

    /// A handoff segment is nothing but the successor's arrival clock: flat
    /// full opacity for one interval, filled forwards so the row never dips
    /// while the completion swaps the text.
    @Test func handoffSegmentsHoldFullOpacityForOneInterval() {
        let animation = SnapSubtitleView.segmentAnimation(fadingIn: false)
        #expect((animation.values as? [NSNumber])?.map(\.doubleValue) == [1, 1])
        #expect(animation.fillMode == .forwards)
        #expect(!animation.isRemovedOnCompletion)
        #expect(abs(animation.duration - SnapSubtitleView.cueInterval) < 0.001)
    }

    // MARK: - Lifecycle

    /// A page that already owns its cues (prefetched at dequeue, revisit)
    /// presents INSTANTLY on activation: during a swipe the row is static
    /// content riding the cell — an entrance fade would be the pop-in the
    /// visibility seam exists to prevent.
    @Test func activationWithOwnedCuesPresentsInstantly() {
        let view = makeView([cue("a"), cue("b"), cue("c")])
        view.setActive(true)

        let animation = try! #require(cueAnimation(view))
        #expect(animation.values?.count == 2) // flat clamp at 1 — no ramp
        #expect((animation.values?.first as? NSNumber)?.doubleValue == 1)
        #expect(!animation.isRemovedOnCompletion)
    }

    /// Content landing while the page is already on screen announces
    /// itself: lead-in + fade entrance.
    @Test func cuesArrivingWhileVisibleFadeIn() {
        let view = SnapSubtitleView(frame: CGRect(x: 0, y: 0, width: 350, height: 50))
        view.setActive(true)
        view.setCues([cue("a"), cue("b"), cue("c")])

        let animation = try! #require(cueAnimation(view))
        #expect(animation.values?.count == 4) // the fade-in envelope
        #expect(!animation.isRemovedOnCompletion)
    }

    /// The persistent row's ONLY exits: deactivation (swipe, playback
    /// stop) and reuse must clear the filled segment and drop the layer to
    /// its invisible model value — a fill-forwards row outliving its page
    /// would be the stranded-content bug the model-at-0 doctrine prevents.
    @Test func deactivationRemovesTheFilledSegment() {
        let view = makeView([cue("a"), cue("b"), cue("c")])
        view.setActive(true)
        #expect(cueAnimation(view) != nil)

        view.setActive(false)
        #expect(cueAnimation(view) == nil)
        #expect(view.debugRow.layer.opacity == 0)
    }

    @Test func reuseResetClearsContentAndAnimation() {
        let view = makeView([cue("a"), cue("b"), cue("c")])
        view.setActive(true)

        view.reset()
        #expect(cueAnimation(view) == nil)
        #expect(view.isHidden)
        #expect(view.debugRow.layer.opacity == 0)
    }

    @Test func emptyCueListKeepsTheZoneHidden() {
        let view = makeView([])
        view.setActive(true)
        #expect(view.isHidden)
        #expect(cueAnimation(view) == nil)
    }

    // MARK: - The row (#3151)

    /// One row, and nothing under it: no ground, no blur, no count — its face
    /// and its text are its only parts, and the face and the text come and
    /// go on one layer.
    @Test func theStreamIsTheSharedRowWithNoGroundAndNoCount() {
        let view = makeView([cue("a"), cue("b"), cue("c")])
        view.setActive(true)
        view.layoutIfNeeded()
        #expect(view.subviews.count == 1 && view.subviews.first === view.debugRow)
        #expect(view.debugRow.subviews.count == 2, "something else than the face and the text: \(view.debugRow.subviews)")
        for part in [view, view.debugRow, view.debugRow.debugLabel] as [UIView] {
            #expect((part.backgroundColor?.cgColor.alpha ?? 0) == 0, "a ground")
            #expect(part.layer.mask == nil && part.layer.shadowOpacity == 0)
        }
        #expect(view.debugRow.debugLabel.outline == OutlinedText.outline(increasedContrast: false))
    }

    /// The face is a rock-solid anchor at the zone's centre: the same place
    /// under a cue of one line or two; the text starts past it and grows
    /// both ways.
    @Test func theFaceStaysPutWhileTheTextTakesASecondLine() {
        let view = makeView([cue("a")])
        var faces: [CGRect] = []
        for text in ["Short cue.", String(repeating: "A much longer semantic comment. ", count: 6)] {
            view.setCues([SubtitleCue(id: text, text: text), cue("b"), cue("c")])
            view.setActive(true)
            view.layoutIfNeeded()
            let face = view.debugRow.avatarView.frame
            #expect(face.minX == 0 && abs(face.midY - view.bounds.midY) < 0.5)
            let label = view.debugRow.debugLabel
            #expect(label.frame.minX + OutlinedText.inkMargin == face.maxX + Spacing.sm, "the text's gap is not the row's")
            #expect(label.numberOfLines == 2)
            faces.append(face)
            view.setActive(false)
        }
        #expect(faces[0] == faces[1], "the face moved with the text's length")
    }

    /// The two lines and the ink past them fit the zone, whose height is what
    /// it was with a ground: the page above and below does not move.
    @Test func twoLinesFitTheZonesUnchangedHeight() {
        let view = makeView([cue("a")])
        let twoLines = ceil(UIFont.appFont(forTextStyle: .footnote).lineHeight * 2)
        #expect(view.intrinsicContentSize.height == twoLines + 12)
        let label = view.debugRow.debugLabel
        #expect(ceil(label.font.lineHeight * 2) <= view.intrinsicContentSize.height)
    }

    /// Increased Contrast is read at each cue: the outline widens, in opaque
    /// black, without leaving the page.
    @Test func theOutlineFollowsTheContrastSettingAtEachCue() {
        let view = makeView([cue("a"), cue("b")])
        view.increasesContrast = { true }
        view.setActive(true)
        #expect(view.debugRow.debugLabel.outline == OutlinedText.outline(increasedContrast: true))
        view.setActive(false)
        view.increasesContrast = { false }
        view.setActive(true)
        #expect(view.debugRow.debugLabel.outline == OutlinedText.outline(increasedContrast: false))
    }
}
