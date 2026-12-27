import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// A text page's like pill (#669, the layout since #680): the lower bubble
/// sits on the composer's field line and the like button is a vertical pill
/// above it — the page's and the composer's on the same window frames.
@MainActor
struct SnapLikePillLayoutTests {
    private typealias Layout = SnapActionColumnLayoutTests

    private static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.01 && abs(a.minY - b.minY) < 0.01
            && abs(a.width - b.width) < 0.01 && abs(a.height - b.height) < 0.01
    }

    private static func model(likes: Int64 = 1_203) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID("post-1"), authorID: ProfileID("profile-1"), authorName: "Ana",
            metaText: "@ana", avatarURL: nil, caption: "A caption",
            mediaURL: nil, mediaKind: .image,
            thumbnailURL: nil, audioText: nil, likeCount: likes
        )
    }

    private static func chrome(_ model: FeedItemDisplayModel) -> SnapChromeView {
        let chrome = SnapChromeView(frame: Layout.screen)
        chrome.setFixedInsets(Layout.insets)
        chrome.configure(with: model)
        chrome.layoutIfNeeded()
        return chrome
    }

    /// The sound bubble's bottom is `glassGap` above the toolbar's glass, the
    /// same width on the same edge as the like pill above it, which runs
    /// from the band's top down to `gap` above it, taller than wide.
    @Test func theSoundSitsOnTheFieldLineAndTheLikeIsAPill() {
        let column = Layout.textColumn()
        #expect(abs(column.sound.maxY - (Layout.toolbarGlassTop - SnapActionColumn.glassGap - SnapActionColumn.bottomBreath)) < 0.5,
                "the sound ends at \(column.sound.maxY), not glassGap above the glass at \(Layout.toolbarGlassTop)")
        #expect(abs(column.like.maxY - (column.sound.minY - SnapActionColumn.gap)) < 0.5)
        #expect(column.like.width == column.sound.width && column.like.maxX == column.sound.maxX)
        #expect(column.like.height > column.like.width)
        #expect(abs(column.like.height - SnapActionColumn.likePillHeight) < 0.5)
    }

    /// The composer's stake pill and rail slot stand on the page's frames.
    @Test func theComposerStandsOnThePillExactly() throws {
        let page = Layout.textColumn()
        let (controller, window) = Layout.engagedPanel()
        let composer = try Layout.composerColumn(in: controller.view, space: window)
        let stake = try #require(composer.stake)
        // Equal to the float: the pill's height is a sum of font-derived terms
        // the two sides add in a different order.
        #expect(Self.same(stake, page.like), "stake \(stake) vs pill \(page.like)")
        #expect(Self.same(composer.rail, page.sound), "rail \(composer.rail) vs sound \(page.sound)")
        // The rail slot is level with the input row.
        #expect(abs(composer.rail.maxY - composer.field.maxY) < 0.5)
    }

    /// ⚠️ EVEN GAPS (#680): top → heart, heart → count, count → bottom —
    /// measured on what the pill DRAWS, its image and its title (#692).
    @Test func theGapsInsideThePillAreEven() {
        let chrome = Self.chrome(Self.model())
        let pill = chrome.debugFrame(of: chrome.debugBoostButton)
        let count = chrome.debugLikeBadgeFrame
        let heart = chrome.debugLikeHeartFrame
        #expect(SnapActionColumn.pillGap > 4, "the pill has no room for its gaps")
        let top = heart.minY - pill.minY
        let middle = count.minY - heart.maxY
        let bottom = pill.maxY - count.maxY
        let gaps = [top, middle, bottom]
        // ⚠️ ON THE SCREEN'S PIXEL GRID (#1507): the pill's, the heart's and
        // the count's edges each snap to a device pixel, so the gaps agree to
        // within three of them — a point at 3x, as before, and a point and a
        // half at 2x, where the iPhone SE measured exactly 1.0.
        let scale = chrome.traitCollection.displayScale > 0 ? chrome.traitCollection.displayScale : 3
        #expect((gaps.max() ?? 0) - (gaps.min() ?? 0) < 3 / scale,
                "uneven gaps top \(top), middle \(middle), bottom \(bottom) at \(scale)x")
        #expect(pill.contains(count), "the count \(count) left the pill \(pill)")
    }

    /// No likes is "0", not an empty pill (#680).
    @Test func noLikesReadsZero() {
        #expect(Self.chrome(Self.model(likes: 0)).debugLikeBadgeText == "0")
        #expect(Self.chrome(Self.model(likes: 1_203)).debugLikeBadgeText == "1.2K")
    }

    /// ⚠️ THE LIKE PILL IS ALWAYS THERE (#1713, the owner): no post hides
    /// its likes — the heart and its count show on every text page.
    @Test func theLikePillIsAlwaysThere() {
        let chrome = Self.chrome(Self.model())
        #expect(!chrome.debugBoostButton.isHidden, "a post lost its like button")
        #expect(chrome.debugLikeBadgeText != nil, "a post lost its like count")
    }

    /// The composer with no stake — the Messages thread — rests its rail
    /// slot (the pin) on the input row's line.
    @Test func theThreadsPinRestsOnTheInputRow() {
        let bar = CommentsInputBar()
        bar.showsStake = false
        bar.railFace = .pin(isPinned: false)
        bar.onPageSwipe = { _, _, _ in }
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 360, height: 600))
        host.addSubview(bar)
        bar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        host.layoutIfNeeded()
        #expect(abs(bar.bounds.maxY - bar.debugRailButton.frame.maxY) < 0.5)
    }

    /// ⚠️ ONE ROW (#680): at rest the field, its avatar and the rail slot are
    /// all `bubbleSize` tall — the post's comments and the Messages thread
    /// alike (one composer).
    @Test func theFieldAndItsAvatarAreTheBubblesHeight() throws {
        let bar = CommentsInputBar()
        bar.railFace = .pin(isPinned: false)
        bar.onPageSwipe = { _, _, _ in }
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 360, height: 600))
        host.addSubview(bar)
        bar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        host.layoutIfNeeded()
        let side = SnapActionColumn.bubbleSize
        #expect(abs(bar.debugField.frame.height - side) < 0.5, "field \(bar.debugField.frame.height) vs \(side)")
        #expect(abs(bar.debugLeadingFrame.height - side) < 0.5, "leading bubble \(bar.debugLeadingFrame.height) vs \(side)")
        #expect(abs(bar.debugRailButton.frame.height - side) < 0.5)
    }
}
