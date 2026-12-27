import CoreModels
import DesignSystem
import MediaCore
import MediaCoreFixtures
import MediaUI
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// THE PERSON PILL OF A BAR, alone (`SnapAuthorIdentityView`: a
/// conversation's header, the text post composer): the face, the name and
/// one line under it, at a width its bar caps.
@MainActor
struct SnapAuthorPillItemTests {
    private static func model(
        id: String, author: String, authorID: String, meta: String
    ) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID(authorID),
            authorName: author, metaText: meta, avatarURL: nil,
            caption: "c", mediaURL: URL(string: "mock://media/1"),
            mediaKind: .image, thumbnailURL: nil, audioText: nil
        )
    }

    private static func labels(in view: UIView) -> [String] {
        view.subviews.flatMap { subview -> [String] in
            var found = labels(in: subview)
            if let label = subview as? UILabel, let text = label.text, !text.isEmpty { found.append(text) }
            return found
        }
    }

    private static func pill(_ model: FeedItemDisplayModel) -> SnapAuthorIdentityView {
        let pill = SnapAuthorIdentityView()
        pill.setAuthor(model, pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), animated: false)
        return pill
    }

    /// ⚠️ NO DATE ON THE PILL (asked 2026-10-01): its second line is the
    /// author's handle alone — the post's age is the post's, not the
    /// author's. So two posts by one person say the same words on it.
    @Test func thePillShowsTheHandleWithoutThePostsAge() {
        let pill = Self.pill(Self.model(id: "p1", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada · 2h"))
        #expect(Self.labels(in: pill).contains("@ada"))
        #expect(!Self.labels(in: pill).contains { $0.contains("2h") || $0.contains("·") },
                "the pill dates the post: \(Self.labels(in: pill))")

        pill.setAuthor(Self.model(id: "p2", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada · 3d"),
                       pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), animated: false)
        let after = Self.labels(in: pill)
        #expect(after.contains("@ada") && after.contains("Ada Lovelace"))
        #expect(!after.contains { $0.contains("3d") || $0.contains("·") }, "the pill dates the post: \(after)")
    }

    /// The meta line's rule, alone: the handle, or nothing when a model has
    /// no handle (an age alone is still not the pill's to say).
    @Test func thePillsMetaLineIsTheHandleAlone() {
        #expect(Self.model(id: "a", author: "Sam", authorID: "s", meta: "@sam.whitfield · 28/05").handleText == "@sam.whitfield")
        #expect(Self.model(id: "b", author: "Ana", authorID: "a", meta: "@ana").handleText == "@ana")
        #expect(Self.model(id: "c", author: "Ana", authorID: "a", meta: "3m").handleText == "")
        #expect(Self.model(id: "d", author: "Ana", authorID: "a", meta: "").handleText == "")
    }

    /// ⚠️ THE PILL TAKES ITS OWN WIDTH, CAPPED BY ITS BAR (#925): as wide as
    /// its face and its two lines. A short name gets a short pill, and a long
    /// one stops at the room the bar leaves it (`setWidthBudget`), truncating
    /// inside it.
    @Test func thePillHugsItsAuthorUnderItsBarsCap() throws {
        let cap: CGFloat = 180
        var widths: [String: CGFloat] = [:]
        for (id, name, meta) in [
            ("prof-1", "Al", "@al · 2h"),
            ("prof-2", "Grace Hopper With A Very Long Name Indeed", "@grace.hopper.the.admiral · 1d"),
            ("prof-3", "Ada Byron", "@ada · 3w"),
        ] {
            let pill = Self.pill(Self.model(id: "p-\(id)", author: name, authorID: id, meta: meta))
            pill.setWidthBudget(cap)
            #expect(abs(pill.widthCap - cap) < 0.5, "\(id)'s cap is \(pill.widthCap), the bar leaves \(cap)")
            pill.setNeedsLayout()
            pill.layoutIfNeeded()
            widths[id] = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
        }
        let short = try #require(widths["prof-1"])
        let long = try #require(widths["prof-2"])
        let medium = try #require(widths["prof-3"])
        #expect(abs(long - cap) < 0.5, "a long name's pill is \(long), not the cap \(cap)")
        #expect(short < medium && medium < long, "the pill did not take its author's width: \(widths)")
        #expect(short < 100, "a two-letter name kept a wide pill: \(short)")
    }

    /// ⚠️ THE RELATION IS THE LINE UNDER THE NAME, NEVER ON THE FACE (#2603,
    /// #3041): the face neither moves nor wears anything, the pill keeps its
    /// height, the name wears no mark, and a friend's line carries the two
    /// people before "Friends", inside the pill.
    @Test func theRelationIsTheLineAndTheFaceStays() throws {
        let pill = SnapAuthorIdentityView()
        pill.setAuthor(Self.model(id: "p1", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada · 2h"),
                       pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), animated: false)
        pill.frame.size = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        pill.layoutIfNeeded()
        #expect(pill.debugShownLines == ["Ada Lovelace", "@ada"])
        let avatar = try #require(Self.firstView(of: MonogramAvatarView.self, in: pill))
        let face = avatar.convert(avatar.bounds, to: pill)
        let height = pill.bounds.height

        pill.setContextLine(.friends)
        pill.frame.size = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        pill.layoutIfNeeded()
        #expect(pill.debugShownLines == ["Ada Lovelace", "Friends"])
        #expect(avatar.convert(avatar.bounds, to: pill) == face, "the face moved for the line")
        #expect(abs(pill.bounds.height - height) < 0.5, "the line made the pill taller")
        #expect(!pill.debugNameLabel.debugShowsGlyph, "the name wears a mark")
        let line = pill.debugContextLine
        #expect(line.debugShowsGlyph)
        let frame = line.convert(line.bounds, to: pill)
        #expect(frame.minX >= face.maxX, "the line is on the face")
        #expect(frame.maxX <= pill.bounds.maxX + 0.5, "the line runs past the pill")
    }

    /// The sound on the second line (#2409) stands where the person's line
    /// would: words, no relation drawn over them.
    @Test func theSoundLineIsNoPersonsLine() {
        let pill = SnapAuthorIdentityView()
        pill.setContextLine(.followsYou)
        pill.setAuthor(Self.model(id: "p1", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada · 2h"),
                       pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), secondLine: "♪ Song", animated: false)
        #expect(pill.debugShownLines == ["Ada Lovelace", "♪ Song"])
        pill.setAuthor(Self.model(id: "p1", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada · 2h"),
                       pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), animated: false)
        #expect(pill.debugShownLines == ["Ada Lovelace", "Follows you"])
    }

    private static func firstView<T: UIView>(of type: T.Type, in view: UIView) -> T? {
        for sub in view.subviews {
            if let found = sub as? T ?? firstView(of: type, in: sub) { return found }
        }
        return nil
    }

    /// The bars' one identity look (`BarIdentityStyle`, the owner
    /// 2026-10-15): the name at a bar item's title size over the handle.
    @Test func thePillWearsTheBarsIdentityStyle() {
        let pill = SnapAuthorIdentityView()
        pill.setAuthor(Self.model(id: "p1", author: "Ursula Quinn", authorID: "prof-1", meta: "@uq"),
                       pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), animated: false)
        #expect(pill.debugShownLines == ["Ursula Quinn", "@uq"])
        #expect(pill.debugNameFont.pointSize == BarIdentityStyle.nameFont.pointSize)
        #expect(pill.debugHandleFont.pointSize == BarIdentityStyle.handleFont.pointSize)
    }

    /// A pill (re)installed in the bar is a disc at its FIRST layout: the
    /// plate is its 32pt diameter, round by corner and by mask, before any
    /// later pass has had a chance to fix anything.
    @Test func theMonogramIsRoundAtTheFirstLayout() throws {
        let pill = SnapAuthorIdentityView()
        pill.setAuthor(Self.model(id: "p1", author: "Ursula Quinn", authorID: "prof-1", meta: "@uq · 2h"),
                       pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), animated: false)
        // The bar's wrapper: 36pt tall, the pill's fitted width.
        let size = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let wrapper = UIView(frame: CGRect(x: 0, y: 0, width: size.width, height: 36))
        pill.frame = wrapper.bounds
        wrapper.addSubview(pill)
        wrapper.layoutIfNeeded()

        func monogram(in view: UIView) -> MonogramAvatarView? {
            for sub in view.subviews {
                if let found = sub as? MonogramAvatarView ?? monogram(in: sub) { return found }
            }
            return nil
        }
        let disc = try #require(monogram(in: pill))
        #expect(disc.bounds.size == CGSize(width: AvatarImageView.bubbleDiameter, height: AvatarImageView.bubbleDiameter))
        #expect(disc.layer.cornerRadius == AvatarImageView.bubbleDiameter / 2)
        let mask = try #require(disc.layer.mask as? CAShapeLayer)
        #expect(mask.path == UIBezierPath(ovalIn: disc.bounds).cgPath)
        #expect(disc.debugMonogramText == "UQ")
    }
}

/// ONE FACE SIZE IN EVERY GLASS BUBBLE (the owner, 2026-10-15): the
/// composer's avatar, the sound record's cover and the author pill's face
/// were 34, 38 and 32 pt.
@MainActor
struct BubbleFaceSizeTests {
    @Test func theRecordsCoverIsTheBubbleFaceSize() {
        let record = SoundRecordGlass()
        record.frame = CGRect(x: 0, y: 0, width: SnapActionColumn.bubbleSize, height: SnapActionColumn.bubbleSize)
        record.layoutIfNeeded()
        let side = AvatarImageView.bubbleDiameter
        #expect(record.cover.bounds.size == CGSize(width: side, height: side))
        #expect(abs(record.cover.center.x - record.bounds.midX) < 0.01)
        #expect(abs(record.cover.center.y - record.bounds.midY) < 0.01)
    }

    @Test func theComposersAvatarIsTheBubbleFaceSize() {
        #expect(CommentsInputBar.Metrics.avatarDiameter == AvatarImageView.bubbleDiameter)
    }

    /// The sound sheet's large record keeps the glass less its rim.
    @Test func aRecordWithoutACoverSideFillsItsRim() {
        let record = SoundRecordGlass()
        record.coverSide = nil
        record.frame = CGRect(x: 0, y: 0, width: 96, height: 96)
        record.layoutIfNeeded()
        #expect(record.cover.bounds.width == 96 - 2 * SoundRecordGlass.rim)
    }
}
