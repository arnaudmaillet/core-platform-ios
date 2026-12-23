import CoreModels
import DesignSystem
import PostGrid
@testable import PostSurfaces
import Testing
@testable import ThreadKit
import UIKit
@testable import Feed

/// ON A MEDIA PAGE GLASS MEANS A FIXED CONTROL (#3143): the post's own block,
/// its author line, its caption and its sound, wears none. Follow stands
/// bare, the cover is a still rounded square, and nothing else moved.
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
    /// on it and Follow offered.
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
    @Test(arguments: [SoundRecordGlass.Bare.square, .record])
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

    /// With no flag, a rounded square of 36 pt that stands still while the
    /// sound plays; its right edge on the 16 pt margin, on the caption's
    /// line; its touch 44 pt.
    @Test(arguments: [375, 440] as [CGFloat])
    func theCoverIsAStillRoundedSquareOnTheMargin(_ width: CGFloat) throws {
        #expect(SnapMediaCover.shape(spins: false) == .square)
        let (window, chrome) = Self.page(width: width)
        defer { window.isHidden = true }
        let bubble = chrome.debugSoundBubble
        #expect(bubble.bareCover == .square)
        let cover = bubble.debugRecord.cover
        #expect(cover.bounds.size == CGSize(width: 36, height: 36) && cover.layer.cornerRadius == 8)
        let frame = chrome.debugFrame(of: cover)
        #expect(abs(frame.maxX - (width - 16)) < 0.5, "the cover ends at \(frame.maxX) of \(width)")
        #expect(abs(frame.midY - chrome.debugCaptionFrame.midY) <= 1, "the cover is off the caption's line")
        chrome.actionColumn.setSoundSpinning(true)
        #expect(!bubble.debugIsSpinning, "the square turns")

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

    // MARK: - Follow

    /// Where everything but Follow stands on the line. A name cut short is
    /// given Follow's room once it goes (#3044), so its width is not read.
    private static func places(on line: SnapAuthorLineView) -> [CGPoint] {
        let buttons = SnapAuthorLineActions.Action.allCases.compactMap { line.actions?.debugButton($0) }
        return ([line.avatarView, line.nameLabel, line.contextLine] + buttons).map { view in
            view.convert(view.bounds.origin, to: line)
        }
    }

    /// Follow leaves and comes back, as the word and as the glyph, and
    /// nothing else on the line moves, during the fade or after it.
    @Test(arguments: [("Bruno", CGFloat(440)), ("Maximiliana Rosalind Featherstonehaugh", 375)])
    func nothingMovesAsFollowComesAndGoes(_ name: String, _ width: CGFloat) {
        let (window, chrome) = Self.page(width: width, name: name)
        defer { window.isHidden = true }
        let line = chrome.actionColumn.authorLine
        let button = line.followButton
        #expect(button.showsGlyph == (width == 375), "the premise: a word on a wide screen, a glyph on a narrow one")
        let before = Self.places(on: line)
        let stood = button.convert(button.bounds, to: line)
        let nameWidth = line.nameLabel.bounds.width

        line.drawAuthorFollow(.following, animated: true)
        Self.settleLayout(chrome)
        #expect(button.isLeaving && button.alpha == 0, "Follow did not go at once")
        #expect(Self.places(on: line) == before, "the line moved during the fade")
        #expect(line.nameLabel.bounds.width == nameWidth, "the name was cut again during the fade")
        button.debugFinishLeaving()
        Self.settleLayout(chrome)
        #expect(button.isHidden && Self.places(on: line) == before, "the line moved once Follow had gone")

        line.drawAuthorFollow(.follow, animated: true)
        Self.settleLayout(chrome)
        #expect(Self.places(on: line) == before, "the line moved as Follow came back")
        #expect(line.nameLabel.bounds.width == nameWidth, "the name was cut elsewhere")
        #expect(button.convert(button.bounds, to: line) == stood, "Follow came back elsewhere")
    }

    /// The touch is 44 pt through the line, whose own height is 36.
    @Test(arguments: [375, 440] as [CGFloat])
    func followsTouchReaches44PointsThroughTheLine(_ width: CGFloat) {
        let (window, chrome) = Self.page(width: width)
        defer { window.isHidden = true }
        let line = chrome.actionColumn.authorLine
        let button = line.followButton
        let frame = chrome.debugFrame(of: button)
        for y in [frame.midY - 21.5, frame.midY, frame.midY + 21.5] {
            let hit = chrome.hitTest(CGPoint(x: frame.midX, y: y), with: nil)
            #expect(hit === button, "\(y - frame.midY) pt off the centre")
        }
        line.drawAuthorFollow(.following, animated: false)
        Self.settleLayout(chrome)
        let hit = chrome.hitTest(CGPoint(x: frame.midX, y: frame.midY - 21.5), with: nil)
        #expect(hit !== button, "a hidden Follow takes a tap")
    }

    /// The glyph is drawn at the ♥'s size, centred on the face, and it wears
    /// the shadow of the words beside it.
    @Test func theGlyphIsTheHeartsSizeAndCentredOnTheFace() throws {
        let (window, chrome) = Self.page(width: 375, name: "Maximiliana Rosalind Featherstonehaugh")
        defer { window.isHidden = true }
        let line = chrome.actionColumn.authorLine
        try #require(line.followButton.showsGlyph)
        let heart = try #require(line.actions?.debugButton(.like))
        let heartInk = try #require(Self.ink(of: heart))
        let glyphInk = try #require(Self.ink(of: line.followButton))
        let gap = abs(glyphInk.height - heartInk.height)
        #expect(gap <= 1.5, "the glyph is \(glyphInk.size), the heart \(heartInk.size)")
        let centre = line.followButton.convert(CGPoint(x: glyphInk.midX, y: glyphInk.midY), to: line)
        #expect(abs(centre.y - line.avatarView.frame.midY) <= 1.5, "the glyph is off the face's centre: \(centre.y)")
        #expect(line.followButton.layer.shadowOpacity == line.nameLabel.layer.shadowOpacity)
        #expect(line.followButton.layer.shadowOpacity > 0)
    }

    /// The box of what a button's image view draws, in the button.
    private static func ink(of button: UIButton) -> CGRect? {
        button.layoutIfNeeded()
        let pictures = tree(button).compactMap { $0 as? UIImageView }
        guard let picture = pictures.first(where: { $0.image != nil }) else { return nil }
        let size = picture.bounds.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let drawn = UIGraphicsImageRenderer(size: size, format: format).image { picture.layer.render(in: $0.cgContext) }
        guard let image = drawn.cgImage else { return nil }
        let width = image.width, height = image.height
        var alpha = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(
            data: &alpha, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let inked = alpha.indices.filter { alpha[$0] > 100 }
        guard let top = inked.first, let bottom = inked.last else { return nil }
        let columns = inked.map { $0 % width }
        guard let left = columns.min(), let right = columns.max() else { return nil }
        let box = CGRect(x: left, y: top / width, width: right - left + 1, height: bottom / width - top / width + 1)
        return picture.convert(box.applying(CGAffineTransform(scaleX: 0.5, y: 0.5)), to: button)
    }
}
