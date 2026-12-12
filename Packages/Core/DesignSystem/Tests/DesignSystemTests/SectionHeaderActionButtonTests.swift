import Testing
import UIKit
@testable import DesignSystem

/// The action on a pinning header's trailing edge (Search's "Clear all")
/// wears the pill's own glass capsule whenever the pill does — the owner on
/// PR #2865, 2026-12-12 — and keeps its title, its tap and its target.
@MainActor
struct SectionHeaderActionButtonTests {
    /// A header host the way Search's header lays one out: the pill on the
    /// leading title line, the action attached beside it.
    private func makeHeader() -> (host: UIView, pill: SectionHeaderPillButton, action: SectionHeaderActionButton) {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 60))
        let pill = SectionHeaderPillButton()
        pill.setPillTitle("Recent")
        pill.pinAsHeader(in: host)
        let action = SectionHeaderActionButton()
        action.setActionTitle("Clear all")
        action.attach(beside: pill, in: host)
        host.layoutIfNeeded()
        return (host, pill, action)
    }

    /// Pinned, the action forms the same glass capsule as the pill — and in
    /// the flow it is plain text again, beside a title with no capsule.
    @Test func theActionWearsThePillsGlassWheneverThePillDoes() {
        let (_, pill, action) = makeHeader()
        let inline = pill.configuration?.background
        #expect(action.presentation == .inline)
        #expect(action.configuration?.background == inline)

        pill.setPresentation(.pinned, animated: false)
        let glass = pill.configuration?.background
        #expect(glass != inline, "the pill's capsule is not a different background")
        #expect(action.presentation == .pinned)
        #expect(action.configuration?.background == glass)
        #expect(action.configuration?.cornerStyle == .capsule)
        #expect(action.configuration?.cornerStyle == pill.configuration?.cornerStyle)

        pill.setPresentation(.inline, animated: false)
        #expect(action.presentation == .inline)
        #expect(action.configuration?.background == inline)
    }

    /// The capsule stands on the pill's line at the pill's height, and its
    /// trailing edge stays on the surface's title line in both shapes: the
    /// text steps in as the glass forms, it does not slide.
    @Test func theCapsuleStandsBesideThePillAtItsHeight() {
        let (host, pill, action) = makeHeader()
        for shape in [SectionHeaderPillButton.Presentation.inline, .pinned] {
            pill.setPresentation(shape, animated: false)
            host.layoutIfNeeded()
            #expect(action.frame.height == pill.frame.height, "\(shape)")
            #expect(abs(action.frame.midY - pill.frame.midY) < 0.5, "\(shape)")
            #expect(abs(host.bounds.maxX - action.frame.maxX - SectionTitleView.Metrics.surfaceInset) < 0.5, "\(shape)")
        }
        let inlineWidth: CGFloat = {
            pill.setPresentation(.inline, animated: false)
            host.layoutIfNeeded()
            return action.frame.width
        }()
        // No extra layout pass: the capsule must wrap its padding in the very
        // pass that forms it, or the glass forms tight on the words.
        pill.setPresentation(.pinned, animated: false)
        let padding = SectionHeaderPillButton.Metrics.textInsets
        #expect(abs(action.frame.width - (inlineWidth + padding.leading + padding.trailing)) < 1)
    }

    /// The title, its tint, its VoiceOver label and its tap are the same in
    /// both shapes.
    @Test func theTitleTapAndLabelSurviveTheGlass() {
        let (_, pill, action) = makeHeader()
        action.tintColor = .systemPink
        var taps = 0
        action.onTap = { taps += 1 }
        for shape in [SectionHeaderPillButton.Presentation.inline, .pinned] {
            pill.setPresentation(shape, animated: false)
            #expect(action.configuration?.attributedTitle.map { String($0.characters) } == "Clear all")
            #expect(action.configuration?.baseForegroundColor == .systemPink, "\(shape)")
            #expect(action.accessibilityLabel == "Clear all")
            action.sendActions(for: .primaryActionTriggered)
        }
        #expect(taps == 2)
    }

    /// A finger-sized target, whatever the capsule draws.
    @Test func theTargetIsAtLeastAFingerTall() {
        let (_, pill, action) = makeHeader()
        for shape in [SectionHeaderPillButton.Presentation.inline, .pinned] {
            pill.setPresentation(shape, animated: false)
            let half = AppControl.Metrics.minimumHitSide / 2 - 0.5
            let centre = CGPoint(x: action.bounds.midX, y: action.bounds.midY)
            #expect(action.point(inside: CGPoint(x: centre.x, y: centre.y - half), with: nil), "\(shape)")
            #expect(action.point(inside: CGPoint(x: centre.x, y: centre.y + half), with: nil), "\(shape)")
            #expect(!action.point(inside: CGPoint(x: centre.x, y: centre.y + half + 2), with: nil), "\(shape)")
        }
    }

    /// No title, no action: the header is just a header.
    @Test func noTitleHidesTheAction() {
        let (_, _, action) = makeHeader()
        action.setActionTitle(nil)
        #expect(action.isHidden)
        action.setActionTitle("Clear all")
        #expect(!action.isHidden)
    }
}
