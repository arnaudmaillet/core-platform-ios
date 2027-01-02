import CoreModels
import DesignSystem
import Foundation
import PostGrid
@testable import PostSurfaces
import Testing
@testable import ThreadKit
import UIKit
@testable import Feed

/// What the block is laid out for: the captions, the screens, the text sizes.
nonisolated enum SnapMediaBlockCases {
    static let none = "", one = "Golden hour.", two = "Every clip from the trip, back to back, and the best one is at the very end"
    static let long = "Tried the new ramen place. Worth the queue. Spotted with @finn.oleary, who had never been, and then "
        + "we walked all the way home along the river talking about nothing at all until the lamps went out."
    static let captions = [none, one, two, long]
    static let widths: [CGFloat] = [402, 375, 320]
    static let sizes: [UIContentSizeCategory] = [.large, TextSizeCeiling.maximum]
}

/// THE MEDIA PAGE'S BLOCK (#3157): one row over the page strip that never
/// moves, the caption over it (none, one or two lines), 16 pt from ink to ink
/// between everything, and nothing cut or overlapping on a small screen.
@MainActor
struct SnapMediaBlockTests {
    typealias Actions = SnapAuthorLineActions
    typealias Cases = SnapMediaBlockCases
    static let gap: CGFloat = 16

    /// A media page as the screen lays it out, in a window, one comment on it.
    @MainActor struct Page {
        let window: UIWindow
        let chrome: SnapChromeView
        var line: SnapAuthorLineView { chrome.actionColumn.authorLine }

        func frame(_ view: UIView) -> CGRect { view.convert(view.bounds, to: chrome) }
        var strip: CGRect { frame(chrome.mediaPageBar) }
        var caption: CGRect { frame(chrome.captionLabel) }
        var face: CGRect { frame(line.face) }
        var cover: CGRect { frame(chrome.debugSoundBubble.debugRecord.cover) }
        /// The comment's face, the stream's.
        var comment: CGRect { frame(chrome.subtitleView.debugRow.avatarView) }
        func button(_ action: Actions.Action) -> CGRect { line.actions?.debugButton(action).map(frame) ?? .null }
        /// An action's icon as seen, and its digits, as wide as they are drawn.
        func icon(_ action: Actions.Action) -> CGRect {
            let button = button(action)
            return CGRect(x: button.midX, y: button.midY, width: 0, height: 0).insetBy(dx: -Actions.iconInk / 2, dy: -Actions.iconInk / 2)
        }
        func count(_ action: Actions.Action) -> CGRect {
            let labels = line.actions?.subviews.compactMap { $0 as? UILabel } ?? []
            guard labels.indices.contains(action.rawValue) else { return .null }
            let box = frame(labels[action.rawValue]), drawn = labels[action.rawValue].intrinsicContentSize.width
            return box.insetBy(dx: (box.width - drawn) / 2, dy: 0)
        }
        /// The row's highest and lowest ink: the face or the name's capitals,
        /// the badge's foot (on every post) or the second line's baseline.
        var rowInk: (top: CGFloat, bottom: CGFloat) {
            let name = frame(line.nameLabel), words = frame(line.contextLine)
            let nameFont = line.nameLabel.font!, wordsFont = line.contextLine.font!
            return (min(face.minY, name.midY - nameFont.lineHeight / 2 + nameFont.ascender - nameFont.capHeight),
                    max(face.maxY + 4, words.midY - wordsFont.lineHeight / 2 + wordsFont.ascender))
        }
        /// The caption's: its first line's capitals, its last baseline.
        var captionInk: (top: CGFloat, bottom: CGFloat) {
            let font = UIFont.appFont(forTextStyle: .subheadline)
            let under = font.lineHeight - font.ascender
            let line = max(font.lineHeight, UIFontMetrics(forTextStyle: .subheadline)
                .scaledValue(for: 20, compatibleWith: TextSizeCeiling.currentTraits))
            return (caption.minY + line - under - font.capHeight, caption.maxY - under)
        }
    }

    private static func model(
        caption: String, name: String = "Tom Okafor", handle: String = "tom.okafor", age: TimeInterval = 5 * 3600
    ) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID("p1"), authorID: ProfileID("tom"), authorName: name, metaText: "@\(handle) · 5h", avatarURL: nil,
            caption: caption.isEmpty ? nil : caption, mediaURL: URL(string: "https://example.test/p1.mp4"), mediaKind: .video,
            thumbnailURL: nil, audioText: nil, likeCount: 197, timestampText: "5 hours ago",
            cardMetrics: PostCardMetrics(reactions: 3, comments: 2), authorHandle: handle,
            publishedAt: Date(timeIntervalSinceNow: -age - 30)
        )
    }

    /// Runs `body` on a page at `size`, its fonts and its views' alike.
    static func page(
        _ caption: String, width: CGFloat = 402, size: UIContentSizeCategory = .large, name: String = "Tom Okafor",
        handle: String = "tom.okafor", relation: AuthorContextLine = .handle, counts: [Int] = [197, 981, 87],
        _ body: (Page) throws -> Void
    ) rethrows {
        try TextSizeCeiling.$testing.withValue(size) {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: width > 380 ? 874 : 667))
            window.traitOverrides.preferredContentSizeCategory = size
            window.isHidden = false
            defer { window.isHidden = true }
            let chrome = SnapChromeView(frame: window.bounds)
            window.addSubview(chrome)
            chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 83, right: 0))
            chrome.actionColumn.standColumn(forMedia: true)
            let model = model(caption: caption, name: name, handle: handle)
            chrome.configure(with: model)
            chrome.setActionsOnAuthorLine(true)
            SnapPageFooter.apply(to: chrome, shows: true, model: model, likeCount: 197, othersLikes: 197)
            let line = chrome.actionColumn.authorLine
            for (action, count) in zip(Actions.Action.allCases, counts) { line.actions?.setCount(count, for: action) }
            line.setAuthor(model, pipeline: nil)
            line.drawAuthorFollow(.follow, animated: false)
            line.drawAuthorContext(relation, animated: false)
            chrome.setSoundFace(SnapSoundFace(coverURL: nil, isAvailable: true))
            chrome.setMediaPageCount(4, current: 0)
            chrome.updateCommentStreams(FeedViewModel.CommentStreams(
                reactions: [], subtitles: [], commentCount: 1, isLoaded: true,
                everyCue: [SubtitleCue(id: "c", text: "Stunning")]
            ))
            for _ in 0..<4 { chrome.setNeedsLayout(); chrome.layoutIfNeeded() }
            try body(Page(window: window, chrome: chrome))
        }
    }

    // MARK: - What never moves

    /// The row, the strip and the picture stand at the same place, to the
    /// pixel, with no caption, one line, two lines and a longer one: the face
    /// 20 pt over the strip, which is where it was before #3157.
    @Test(arguments: SnapMediaBlockCases.widths, SnapMediaBlockCases.sizes)
    func nothingUnderTheCaptionMovesWithIt(_ width: CGFloat, _ size: UIContentSizeCategory) {
        var places: [[CGRect]] = []
        for caption in Cases.captions {
            Self.page(caption, width: width, size: size) { page in
                places.append(
                    [page.strip, page.face, page.cover, page.frame(page.line.nameLabel), page.frame(page.line.contextLine)]
                        + Actions.Action.allCases.flatMap { [page.button($0), page.count($0)] }
                )
                let margins = page.chrome.layoutMarginsGuide.layoutFrame.maxY
                #expect(page.strip.midY == margins + 2, "the strip left its line")
                #expect(size != .large || abs(page.strip.minY - page.face.maxY - 20) < 0.01, "\(page.face) over \(page.strip)")
                // What the picture's card stops under, whatever the caption.
                let picture = SnapMediaArea.bottomInset(
                    safeAreaBottom: 83, scale: page.chrome.traitCollection.displayScale
                )
                #expect(abs(page.chrome.bounds.maxY - picture - 1 - page.strip.maxY) < 0.01, "the picture left the strip")
            }
        }
        for (caption, frames) in zip(Cases.captions, places) {
            #expect(frames == places[0], "\(width) pt, \"\(caption)\": \(frames) instead of \(places[0])")
        }
    }

    // MARK: - The four gaps

    /// 16 pt between what is seen, within a point: comment, caption, row,
    /// strip; with no caption, the comment stands over the row.
    @Test(arguments: SnapMediaBlockCases.captions, SnapMediaBlockCases.sizes)
    func theGapsAreSixteenFromInkToInk(_ caption: String, _ size: UIContentSizeCategory) {
        Self.page(caption, size: size) { page in
            let row = page.rowInk
            #expect(abs(page.strip.minY - row.bottom - Self.gap) <= 1, "row → strip: \(page.strip.minY - row.bottom)")
            // The same, whether the comments stream or the danmaku stands there.
            let lane = CommentBandMetrics.laneBubbleHeight
            let bubble = page.chrome.debugTickerFrame.maxY - (lane - CommentBandMetrics.bubbleAvatarDiameter) / 2
            let top: CGFloat
            if caption.isEmpty {
                #expect(page.chrome.captionLabel.isHidden && page.caption.height == 0, "an empty line is left: \(page.caption)")
                top = row.top
            } else {
                let ink = page.captionInk
                #expect(abs(row.top - ink.bottom - Self.gap) <= 1, "caption → row: \(row.top - ink.bottom)")
                #expect(abs(page.face.minY - ink.bottom - Self.gap) <= 1.5, "caption → face: \(page.face.minY - ink.bottom)")
                top = ink.top
            }
            #expect(abs(top - page.comment.maxY - Self.gap) <= 1, "comment → block: \(top - page.comment.maxY)")
            #expect(abs(top - bubble - Self.gap) <= 1, "danmaku → block: \(top - bubble)")
        }
    }

    /// The arithmetic above is what is drawn: the first line's capitals and
    /// the last baseline, read off the caption's pixels.
    @Test(arguments: SnapMediaBlockCases.sizes)
    func theCaptionIsDrawnWhereItsFontSays(_ size: UIContentSizeCategory) throws {
        try Self.page("HHH\nHHH", size: size) { page in
            let label = page.chrome.captionLabel
            let format = UIGraphicsImageRendererFormat()
            format.scale = 3
            let image = UIGraphicsImageRenderer(bounds: label.bounds, format: format).image { label.layer.render(in: $0.cgContext) }
            let rows = try #require(Self.brightRows(of: image))
            let ink = page.captionInk
            #expect(abs(page.caption.minY + rows.first - ink.top) <= 0.7, "capitals at \(page.caption.minY + rows.first), not \(ink.top)")
            #expect(abs(page.caption.minY + rows.last - ink.bottom) <= 0.7, "baseline at \(page.caption.minY + rows.last), not \(ink.bottom)")
        }
    }

    /// The first and last rows holding white, in points.
    private static func brightRows(of image: UIImage) -> (first: CGFloat, last: CGFloat)? {
        guard let picture = image.cgImage else { return nil }
        let width = picture.width, height = picture.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        let lit = (0..<height).filter { row in (0..<width).contains { pixels[(row * width + $0) * 4] > 160 } }
        guard let first = lit.first, let last = lit.last else { return nil }
        return (CGFloat(first) / image.scale, CGFloat(last + 1) / image.scale)
    }

    // MARK: - The caption

    /// The words alone, over the whole width, on two lines at most: no date,
    /// and an ellipsis at the end of a longer one.
    @Test(arguments: SnapMediaBlockCases.widths)
    func theCaptionIsTheWordsAloneOnTwoLinesAtMost(_ width: CGFloat) {
        for caption in [Cases.one, Cases.two] {
            Self.page(caption, width: width) { page in
                #expect(page.chrome.captionLabel.attributedText?.string == caption)
                #expect(abs(page.caption.minX - 16) < 0.5 && abs(page.caption.maxX - (width - 16)) < 0.5, "\(page.caption)")
            }
        }
        Self.page(Cases.long, width: width) { page in
            let drawn = page.chrome.captionLabel.attributedText
            #expect(drawn?.string.hasSuffix("…") == true && Cases.long.hasPrefix(drawn?.string.dropLast() ?? "?"))
            #expect(abs(page.caption.height - 40) < 1, "not two lines: \(page.caption.height)")
        }
    }

    // MARK: - The words of the row

    /// The age after who they are, short; VoiceOver hears it whole.
    @Test func theAgeEndsTheSecondLine() {
        for (relation, drawn, spoken) in [
            (AuthorContextLine.handle, "@tom.okafor · 5h", "Tom Okafor, @tom.okafor, 5 hours ago"),
            (.followsYou, "Follows you · 5h", "Tom Okafor, follows you, 5 hours ago"),
            (.friends, "Friends · 5h", "Tom Okafor, friend, 5 hours ago"),
        ] {
            Self.page(Cases.two, relation: relation) { page in
                #expect(page.line.contextLine.drawnText == drawn)
                #expect(page.line.contextLine.superview?.accessibilityLabel == spoken)
                #expect(page.line.contextLine.debugShowsGlyph == (relation == .friends))
            }
        }
    }

    /// Whole or absent: what does not fit before the age leaves the age alone,
    /// never "@tom.… · 5h"; VoiceOver still says it.
    @Test(arguments: SnapMediaBlockCases.widths, SnapMediaBlockCases.sizes)
    func theSecondLineIsNeverCut(_ width: CGFloat, _ size: UIContentSizeCategory) {
        for (handle, relation) in [
            ("tom", AuthorContextLine.handle), ("tom.okafor", .handle), ("maximilian.schwarzenegger", .handle),
            ("tom", .followsYou), ("tom", .friends),
        ] {
            Self.page(Cases.none, width: width, size: size, handle: handle, relation: relation) { page in
                let words = page.line.contextLine
                #expect(!words.debugWordsAreTruncated && !words.debugAgeIsTruncated, "cut at \(width): \(words.drawnText ?? "")")
                #expect(words.drawnText == words.text || words.drawnText == "5h", "\(words.drawnText ?? "nothing")")
                let expected = relation.spoken(handle: handle) ?? "?"
                #expect(words.superview?.accessibilityLabel == "Tom Okafor, \(expected), 5 hours ago")
            }
        }
        // Both answers are met: the premise.
        Self.page(Cases.none, handle: "tom") { #expect($0.line.contextLine.drawnText == "@tom · 5h") }
        Self.page(Cases.none, width: 320, handle: "tom.okafor") { #expect($0.line.contextLine.drawnText == "5h") }
    }

    /// The name shrinks, by 15 % at most, only when it then stands whole;
    /// longer, it keeps its size and is cut at its end.
    @Test func theNameShrinksOnlyToStandWhole() {
        func natural(_ name: String, _ line: SnapAuthorLineView) -> CGFloat {
            (name as NSString).size(withAttributes: [.font: line.nameLabel.font!]).width
        }
        var met = Set<String>()
        for length in 6...30 {
            let name = String("Maximilian Schwarzenegger von Hohenzollern".prefix(length)).trimmingCharacters(in: .whitespaces)
            Self.page(Cases.none, width: 375, name: name) { page in
                let line = page.line
                let room = page.frame(line.actions!).minX - 4 - page.face.maxX - 12
                let share = room / natural(name, line)
                let shrinks = line.nameLabel.adjustsFontSizeToFitWidth
                switch share {
                case 1.01...: #expect(!shrinks, "\(name) shrank with room to spare"); met.insert("whole")
                case 0.87..<0.99: #expect(shrinks && abs(line.nameLabel.minimumScaleFactor - 0.85) < 0.001, "\(name) was cut"); met.insert("shrunk")
                case ..<0.84: #expect(!shrinks, "\(name) shrank and was cut as well"); met.insert("cut")
                default: break
                }
            }
        }
        #expect(met == ["whole", "shrunk", "cut"], "the premise: \(met)")
    }

    // MARK: - Small screens

    /// With the longest counts and names, on every width and at the largest
    /// text: the name, the icons, the counts and the cover never meet, all of
    /// it on the screen; the row's four things read as one height.
    @Test(arguments: SnapMediaBlockCases.widths, SnapMediaBlockCases.sizes)
    func nothingOverlapsOnASmallScreen(_ width: CGFloat, _ size: UIContentSizeCategory) {
        Self.page(
            Cases.long, width: width, size: size, name: "Maximilian Schwarzenegger", handle: "maximilian.schwarzenegger",
            relation: .followsYou, counts: [999_000, 9_900_000, 9_300]
        ) { page in
            let name = page.frame(page.line.nameLabel)
            var edge = max(name.maxX, page.frame(page.line.contextLine).maxX)
            #expect(edge >= page.face.maxX + 12, "no room for the words")
            for action in Actions.Action.allCases {
                let drawn = page.icon(action).union(page.count(action))
                #expect(drawn.minX > edge, "\(action) at \(drawn.minX) meets \(edge)")
                edge = drawn.maxX
                #expect(abs(page.icon(action).minY - page.face.minY) <= 1, "\(action) is not as high as the face")
            }
            #expect(page.cover.minX > edge, "the cover at \(page.cover.minX) meets \(edge)")
            #expect(abs(page.cover.maxX - (width - 16)) < 0.5)
            #expect(page.cover.size == CGSize(width: 36, height: 36) && abs(page.cover.midY - page.face.midY) < 0.5)
            #expect(page.caption.maxY <= name.minY + 1, "the name meets the caption: \(page.caption), \(name)")
            #expect(page.frame(page.line.contextLine).maxY < page.strip.minY, "the words meet the strip")
        }
    }

    /// The cover and the actions share the screen's right half, with one gap
    /// between ♥, ☆, ↗ and the cover, as seen (the owner, 2026-12-24: the
    /// cover stood 20 pt from ↗, the icons 29 pt from each other).
    @Test(arguments: [440, 402, 375, 320] as [CGFloat])
    func theRightHalfHoldsTheActionsAndTheCoverEvenly(_ width: CGFloat) {
        Self.page(Cases.none, width: width) { page in
            let icons = Actions.Action.allCases.map { page.button($0).midX }
            let half = Actions.iconInkWidth / 2
            let gaps = zip(icons, icons.dropFirst()).map { $1 - $0 - 2 * half } + [page.cover.minX - icons[2] - half]
            #expect(gaps.max()! - gaps.min()! <= 1, "uneven: \(gaps)")
            #expect(gaps.min()! >= 12, "too close: \(gaps)")
            // Nothing starts before the middle, but on the narrowest screen.
            #expect(width == 320 || abs(page.frame(page.line.actions!).minX - width / 2) < 0.5)
        }
    }

    // MARK: - Touches

    /// Over the strip, whose touch area reaches up under the row, the "+" and
    /// the counts keep theirs; and nothing near the strip's line follows.
    @Test(arguments: SnapMediaBlockCases.widths)
    func theStripTakesNeitherTheBadgeNorTheCounts(_ width: CGFloat) {
        Self.page(Cases.two, width: width) { page in
            let chrome = page.chrome
            func hit(_ x: CGFloat, _ y: CGFloat) -> UIView? { chrome.hitTest(CGPoint(x: x, y: y), with: nil) }
            #expect(!chrome.mediaPageBar.isHidden, "the premise: a strip")
            let badge = page.frame(page.line.followBadge)
            #expect(hit(badge.midX, badge.midY) === page.line.followBadge)
            #expect(hit(badge.midX, badge.maxY + 2) === page.line.followBadge)
            #expect(hit(page.face.midX, page.face.midY)?.isDescendant(of: page.line.avatarView) == true, "the face's centre is the profile's")
            for action in Actions.Action.allCases {
                let count = page.count(action)
                #expect(hit(count.midX, count.maxY - 3) === page.line.actions?.debugButton(action), "the strip takes \(action)'s count")
            }
            for y in stride(from: page.strip.minY - 11, through: page.strip.maxY + 8, by: 1) {
                for x in stride(from: CGFloat(16), through: 80, by: 4) {
                    let reached = hit(x, y)
                    #expect(reached !== page.line.followBadge, "\(x), \(page.strip.minY - y) pt over the strip follows")
                }
            }
        }
    }

    /// One zone drives the strip (#3276): the face, the name, the icons, their
    /// counts, the cover, every gap between them, down to the strip.
    @Test(arguments: SnapMediaBlockCases.widths, SnapMediaBlockCases.sizes)
    func aSlideOnTheFootDrivesTheStrip(_ width: CGFloat, _ size: UIContentSizeCategory) throws {
        try Self.page(Cases.two, width: width, size: size) { page in
            let slide = page.chrome.footSlide
            let zone = try #require(slide.zone)
            #expect(zone.minX == 0 && zone.width == width)
            #expect(zone.minY <= page.face.minY && zone.maxY >= page.strip.maxY, "\(zone) leaves the row or the strip out")
            for x in stride(from: CGFloat(30), to: width, by: 6) {
                for y in stride(from: page.face.minY + 1, through: page.strip.maxY, by: 4) {
                    #expect(slide.takes(CGPoint(x: x, y: y)), "a hole at \(x), \(y)")
                }
            }
            // The scrub fades the row and keeps the slide.
            #expect(slide.receives(at: CGPoint(x: page.cover.midX, y: page.cover.midY)))
            page.chrome.mediaStrip.setScrubFocus(true, animated: false)
            #expect(page.line.alpha == 0 && page.chrome.captionLabel.alpha == 0)
            #expect(slide.isInZone && slide.zone == zone, "the fading row lost the slide")
            page.chrome.mediaStrip.setScrubFocus(false, animated: false)
            #expect(page.line.alpha == 1)
        }
    }

    /// The caption, the picture and the leading edge go back, whichever side
    /// the screen reads from.
    @Test func elsewhereASlideGoesBack() {
        Self.page(Cases.two) { page in
            let slide = page.chrome.footSlide, row = page.face.midY
            for x in stride(from: page.caption.minX, to: page.caption.maxX, by: 20) {
                for y in [page.caption.minY + 1, page.caption.midY, page.caption.maxY - 1] {
                    #expect(!slide.takes(CGPoint(x: x, y: y)), "the caption at \(x), \(y)")
                }
            }
            #expect(!slide.takes(CGPoint(x: 200, y: 400)), "the picture")
            #expect(!slide.takes(CGPoint(x: 10, y: row)) && slide.takes(CGPoint(x: 392, y: row)))
            page.window.traitOverrides.layoutDirection = .rightToLeft
            page.chrome.layoutIfNeeded()
            #expect(!slide.takes(CGPoint(x: 392, y: row)) && slide.takes(CGPoint(x: 10, y: row)))
        }
    }

    /// Only a clearly horizontal travel, and only where there is a strip: a
    /// vertical swipe pages, a single photo goes back.
    @Test func theSlideIsHorizontalAndNeedsAStrip() {
        Self.page(Cases.two) { page in
            let slide = page.chrome.footSlide, name = CGPoint(x: page.face.maxX + 20, y: page.face.midY)
            #expect(slide.receives(at: name))
            for (vector, begins) in [
                (CGPoint(x: 300, y: 0), true), (CGPoint(x: -160, y: -60), true),
                (CGPoint(x: 0, y: -400), false), (CGPoint(x: 100, y: -120), false), (.zero, false),
            ] {
                #expect(slide.mayBegin(vector) == begins, "\(vector)")
            }
            #expect(!slide.receives(at: CGPoint(x: 200, y: 400)) && !slide.mayBegin(CGPoint(x: 300, y: 0)))
            page.chrome.setMediaPageCount(1, current: 0)
            page.chrome.layoutIfNeeded()
            #expect(slide.zone == nil && !slide.receives(at: name) && !slide.mayBegin(CGPoint(x: 300, y: 0)))
        }
    }

    /// The page's one recognizer stands over the chrome and the sound's column,
    /// and a pager above asks the page whose the drag is.
    @Test func thePageHoldsTheSlide() {
        let cell = SnapFeedCell(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        #expect(cell.chrome.footSlide.pan.view === cell.contentView)
        #expect(cell.columnStage.isDescendant(of: cell.contentView) && cell.chrome.isDescendant(of: cell.contentView))
        #expect(!cell.claimsHorizontalDrag(velocity: CGPoint(x: 300, y: 0)), "a page with no strip claims nothing")
    }

    // MARK: - Reused

    /// A chrome reused by a page with no actions on its author line keeps the
    /// caption off the sound's place, and the block returns after it.
    @Test func theBlockReturnsAfterAPageWithoutTheActions() {
        Self.page(Cases.one) { page in
            let chrome = page.chrome, row = page.face, caption = page.caption
            chrome.setActionsOnAuthorLine(false)
            chrome.layoutIfNeeded()
            #expect(chrome.captionLabel.attributedText?.string == "Golden hour.")
            #expect(page.caption.maxX <= chrome.debugSoundStationFrame.minX - 11.5)
            chrome.setActionsOnAuthorLine(true)
            for _ in 0..<2 { chrome.setNeedsLayout(); chrome.layoutIfNeeded() }
            #expect(page.face == row && page.caption == caption)
        }
    }
}
