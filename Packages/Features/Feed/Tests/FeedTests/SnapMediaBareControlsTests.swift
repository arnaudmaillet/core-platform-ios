import CoreModels
import DesignSystem
import PostGrid
@testable import PostSurfaces
import Testing
@testable import ThreadKit
import UIKit
@testable import Feed

/// ON A MEDIA PAGE GLASS MEANS A FIXED CONTROL (#3143): the post's own block,
/// its author line, its caption and its sound, wears none. The cover is a
/// still rounded tile (#3151), and nothing else moved.
@MainActor
struct SnapMediaBareControlsTests {
    private static let screenHeight: CGFloat = 852

    private static func model(name: String) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID("p1"), authorID: ProfileID("bruno"), authorName: name,
            metaText: "@bruno · 2h", avatarURL: nil, caption: "Tried the new ramen place. Worth the queue.",
            mediaURL: URL(string: "https://example.test/p1.mp4"), mediaKind: .video,
            thumbnailURL: nil, audioText: nil, likeCount: 309,
            cardMetrics: PostCardMetrics(reactions: 3, comments: 2), authorHandle: "bruno"
        )
    }

    /// A media page's chrome under the default layout, in a window, a sound
    /// on it and Follow on the author's face.
    private static func page(
        width: CGFloat = 393, name: String = "Bruno", cover: SoundRecordGlass.Bare? = nil
    ) -> (UIWindow, SnapChromeView) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: screenHeight))
        window.isHidden = false
        let chrome = SnapChromeView(frame: window.bounds)
        if let cover { chrome.actionColumn.bareCoverShape = { cover } }
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 83, right: 0))
        chrome.actionColumn.setLayout(.authorOnTop)
        let model = model(name: name)
        chrome.configure(with: model)
        chrome.actionColumn.authorLine.setAuthor(model, pipeline: nil)
        chrome.setActionsOnAuthorLine(true)
        chrome.actionColumn.setLineActions(SnapAuthorLineActions())
        chrome.actionColumn.authorLine.drawAuthorFollow(.follow, animated: false)
        chrome.setSoundFace(SnapSoundFace(coverURL: nil, isAvailable: true))
        window.addSubview(chrome)
        settleLayout(chrome)
        return (window, chrome)
    }

    /// The line's fold asks for one more pass.
    private static func settleLayout(_ chrome: SnapChromeView) {
        for _ in 0..<3 { chrome.layoutIfNeeded() }
    }

    private static func tree(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(tree) }

    private static func glasses(in root: UIView) -> [UIView] {
        tree(root).filter { ($0 as? UIVisualEffectView)?.effect is UIGlassEffect }
    }

    // MARK: - Glass

    /// No glass on the author line, on the caption or around the sound,
    /// whichever cover it wears; a page without the actions on its line (a
    /// text page, the classic layout) keeps the column's.
    @Test(arguments: [SoundRecordGlass.Bare.tile, .record])
    func thePostsOwnBlockWearsNoGlass(_ cover: SoundRecordGlass.Bare) {
        let (window, chrome) = Self.page(cover: cover)
        defer { window.isHidden = true }
        #expect(!chrome.debugSoundBubble.isHidden, "the premise: the sound is on the page")
        for root in [chrome.actionColumn.columnLayer, chrome.actionColumn.authorLine, chrome.debugCaptionLabel] {
            #expect(Self.glasses(in: root).isEmpty, "a glass in \(type(of: root))")
        }
        #expect(chrome.debugGlassColumn.debugGlassItems.isEmpty)

        chrome.setActionsOnAuthorLine(false)
        Self.settleLayout(chrome)
        #expect(chrome.debugSoundBubble.bareCover == nil)
        #expect(chrome.debugGlassColumn.debugGlassItems.contains { $0.contains("sound") }, "the column lost its glass")
        chrome.setActionsOnAuthorLine(true)
        Self.settleLayout(chrome)
        #expect(chrome.debugGlassColumn.debugGlassItems.isEmpty, "the glass came back with the reused chrome")
    }

    // MARK: - The cover

    /// With no flag, the map's rounded tile, 36 pt (#3151), that stands still
    /// while the sound plays; its right edge on the 16 pt margin, on the
    /// caption's line; its touch 44 pt.
    @Test(arguments: [375, 440] as [CGFloat])
    func theCoverIsAStillRoundedTileOnTheMargin(_ width: CGFloat) throws {
        #expect(SnapMediaCover.shape(spins: false) == .tile)
        let (window, chrome) = Self.page(width: width)
        defer { window.isHidden = true }
        let bubble = chrome.debugSoundBubble
        #expect(bubble.bareCover == .tile)
        let cover = bubble.debugRecord.cover
        #expect(cover.bounds.size == CGSize(width: 36, height: 36))
        let tile = AvatarShape.roundedTile.path(in: cover.bounds).cgPath
        #expect((cover.layer.mask as? CAShapeLayer)?.path == tile, "the cover is not the map's shape")
        let frame = chrome.debugFrame(of: cover)
        #expect(abs(frame.maxX - (width - 16)) < 0.5, "the cover ends at \(frame.maxX) of \(width)")
        #expect(abs(frame.midY - chrome.debugCaptionFrame.midY) <= 1, "the cover is off the caption's line")
        chrome.actionColumn.setSoundSpinning(true)
        #expect(!bubble.debugIsSpinning, "the tile turns")

        let target = chrome.debugFrame(of: bubble)
        #expect(target.width >= 44 && target.height >= 44, "the target is \(target.size)")
        let inside = target.insetBy(dx: 1, dy: 1)
        for point in [CGPoint(x: inside.minX, y: inside.minY), CGPoint(x: inside.maxX, y: inside.maxY)] {
            #expect(chrome.hitTest(point, with: nil) === bubble, "\(point) is not the sound's")
        }
        #expect(!target.intersects(chrome.debugCaptionFrame), "the target covers the caption")
    }

    /// `-media-cover-spin`: round, and turning with the sound as before.
    @Test func theFlagBringsTheTurningRecordBack() {
        guard !MotionPreference.reducesMotion else { return }
        #expect(SnapMediaCover.shape(spins: true) == .record)
        let (window, chrome) = Self.page(cover: .record)
        defer { window.isHidden = true }
        let bubble = chrome.debugSoundBubble
        let cover = bubble.debugRecord.cover
        #expect(cover.layer.cornerRadius == cover.bounds.width / 2, "the record is not round")
        chrome.actionColumn.setSoundSpinning(true)
        #expect(bubble.debugIsSpinning, "the record does not turn")
        chrome.actionColumn.setSoundSpinning(false)
        #expect(!bubble.debugIsSpinning)
    }

    /// The caption wraps where it did beside the 40 pt glass: 12 pt short of
    /// it, 12 pt off the screen's edge.
    @Test(arguments: [375, 393, 440] as [CGFloat])
    func theCaptionKeepsItsWidth(_ width: CGFloat) {
        let (window, chrome) = Self.page(width: width)
        defer { window.isHidden = true }
        #expect(abs(chrome.debugCaptionFrame.maxX - (width - 12 - 40 - 12)) < 0.5, "\(chrome.debugCaptionFrame)")
    }
}
