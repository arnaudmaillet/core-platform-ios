import DesignSystem
import Testing
import UIKit
@testable import ThreadKit

/// The composer's size and place (#3160), the same on every host: 40 pt high,
/// 28 pt from the screen's foot and sides at rest. Over the keys it is the
/// block, at its own margin (`ComposerOneLookTests`).
@MainActor
struct ComposerPlaceTests {
    /// A phone's window: a test's has no scene, and no home indicator.
    private final class PhoneWindow: UIWindow {
        var indicator: CGFloat = 34
        override var safeAreaInsets: UIEdgeInsets { UIEdgeInsets(top: 0, left: 0, bottom: indicator, right: 0) }
    }

    private static func stage(
        _ configuration: ComposerConfiguration, indicator: CGFloat = 34, width: CGFloat = 440
    ) -> (bar: CommentsInputBar, window: UIWindow) {
        let window = PhoneWindow(frame: CGRect(x: 0, y: 0, width: width, height: 800))
        window.indicator = indicator
        window.isHidden = false
        let bar = CommentsInputBar()
        bar.configuration = configuration
        bar.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(bar)
        bar.stand(in: window)
        window.layoutIfNeeded()
        return (bar, window)
    }

    private struct Margins { var start, end, foot: CGFloat }

    private static func margins(_ bar: CommentsInputBar, in window: UIWindow) -> Margins {
        let first = bar.leadingBubble.isHidden ? bar.field : bar.leadingBubble
        let start = first.convert(first.bounds, to: window).minX
        let end = bar.convert(bar.ownBubbleSlot.layoutFrame, to: window).maxX
        let foot = bar.field.convert(bar.field.bounds, to: window).maxY
        return Margins(start: start, end: window.bounds.width - end, foot: window.bounds.height - foot)
    }

    private static let photos = ComposerAttachmentSource(id: "library", symbol: "photo", title: "Photo Library") {}
    private static let hosts: [ComposerConfiguration] = [
        .commentsSheet, .conversation(voice: .none, attachments: [photos]), .conversation(voice: .none, attachments: []),
    ]

    @Test(arguments: [0, 1, 2]) func theRowRestsAtItsPlace(_ host: Int) {
        let (bar, window) = Self.stage(Self.hosts[host])
        defer { window.isHidden = true }
        let rest = Self.margins(bar, in: window)
        #expect(abs(rest.start - 28) < 0.5 && abs(rest.end - 28) < 0.5 && abs(rest.foot - 28) < 0.5, "\(rest)")
        #expect(abs(bar.field.bounds.height - 40) < 0.5)
        #expect(abs(bar.bounds.height - 40) < 0.5, "something else holds the bar open: \(bar.bounds.height)")
        bar.draftText = "Hello"
        window.layoutIfNeeded()
        #expect(abs(bar.field.bounds.height - 40) < 0.5, "a line of draft moves the field")
    }

    /// Square corners, no indicator: narrower margins, the toolbar's foot.
    @Test(arguments: [CGFloat(375), 320]) func aPhoneWithoutAnIndicatorKeepsItsRoomToWrite(_ width: CGFloat) {
        let (bar, window) = Self.stage(.commentsSheet, indicator: 0, width: width)
        defer { window.isHidden = true }
        let rest = Self.margins(bar, in: window)
        #expect(abs(rest.start - Spacing.lg) < 0.5 && abs(rest.end - Spacing.lg) < 0.5, "\(rest)")
        #expect(abs(rest.foot - SnapToolbarZone.composerRestingLift) < 0.5, "\(rest)")
        #expect(bar.field.frame.minX >= bar.leadingBubble.frame.maxX && bar.field.frame.width > 150)
    }

    /// A post's column stands on the media page's bubbles: its insets, and its
    /// own size.
    @Test func thePostsColumnKeepsItsPlaceAndSize() {
        let (bar, window) = Self.stage(.comments)
        defer { window.isHidden = true }
        let slot = bar.convert(bar.debugRailButton.frame, to: window)
        #expect(abs(window.bounds.width - slot.maxX - SnapActionColumn.trailingInset) < 0.5)
        #expect(abs(slot.height - SnapActionColumn.bubbleSize) < 0.5 && SnapActionColumn.bubbleSize > ComposerPlace.height)
        #expect(SnapActionColumn.bubbleSize == CommentBandMetrics.bandHeight)
    }

    @Test func aLargerTextGrowsTheFieldAlone() {
        #expect(CommentsInputBar.restingInputRowHeight(for: .large) == 40)
        #expect(CommentsInputBar.restingInputRowHeight(for: .accessibilityExtraExtraExtraLarge) > 60)
        #expect(CommentsInputBar.restingHeight(for: .large, showsStake: false, hasColumn: false) == 40)
    }

    /// The comments item and the emote rail over the keys (the owner).
    @Test func theRowOverTheKeysIsAsTall() { #expect(ComposerAccessoryRow.height == ComposerPlace.height) }

    /// 44 pt under a finger round 40 pt of glass, on every side of the row.
    @Test func aTouchJustOutsideAControlIsTheControls() {
        let (bar, window) = Self.stage(Self.hosts[1])
        defer { window.isHidden = true }
        let bubble = bar.leadingBubble.frame, field = bar.field.frame
        for point in [
            CGPoint(x: bubble.midX, y: bubble.minY - 1.5), CGPoint(x: bubble.midX, y: bubble.maxY + 1.5),
            CGPoint(x: bubble.minX - 1.5, y: bubble.midY),
        ] {
            #expect(bar.point(inside: point, with: nil) && bar.hitTest(point, with: nil) === bar.attachButton, "\(point)")
        }
        #expect(bar.hitTest(CGPoint(x: field.maxX - 20, y: field.maxY + 1.5), with: nil) === bar.emoteButton)
        #expect(abs(bar.emoteButton.bounds.width - 44) < 0.5)
    }
}
