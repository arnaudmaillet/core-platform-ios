import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import MediaUI
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// A NEW AUTHOR IS A NEW ITEM, UNDER THE AUTHOR'S IDENTIFIER (#1791).
///
/// The owner prefers UIKit's own item replacement to the hand-made blur
/// (#627's, deleted): a new author is a fresh pill in a fresh item whose
/// identifier is the author's, so iOS 26/27 transitions it. The same author
/// keeps the pill and the item; a relation mark never re-mints it.
@MainActor
struct SnapAuthorPillItemTests {
    private static func feed() -> (nav: UINavigationController, feed: SnapFeedViewController) {
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: PillFeedProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.pushViewController(feed, animated: false)
        // The classic screen: these hold its bars (#2651 made the new layout the default).
        feed.layout = .classic
        feed.loadViewIfNeeded()
        return (nav, feed)
    }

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

    private static func authorItem(_ feed: SnapFeedViewController) -> UIBarButtonItem? {
        feed.toolbarItems?.first { $0.customView is SnapAuthorIdentityView }
    }

    private static func labels(in view: UIView) -> [String] {
        view.subviews.flatMap { subview -> [String] in
            var found = labels(in: subview)
            if let label = subview as? UILabel, let text = label.text, !text.isEmpty { found.append(text) }
            return found
        }
    }

    @Test func aNewAuthorIsANewItemUnderTheirIdentifier() throws {
        let (_, feed) = Self.feed()
        feed.authorBar.showAuthor(Self.model(id: "p1", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada · 2h"))
        let first = try #require(Self.authorItem(feed))
        let firstPill = try #require(first.customView as? SnapAuthorIdentityView)

        feed.authorBar.showAuthor(Self.model(id: "p2", author: "Grace Hopper", authorID: "prof-2", meta: "@grace · 1d"))
        let second = try #require(Self.authorItem(feed))
        let secondPill = try #require(second.customView as? SnapAuthorIdentityView)

        #expect(second !== first, "one item for two authors: UIKit has nothing to transition")
        #expect(secondPill !== firstPill)
        #expect(second.identifier == SnapToolbarComposer.authorItemIdentifier(for: ProfileID("prof-2")))
        #expect(second.identifier != first.identifier)
        #expect(Self.labels(in: secondPill).contains("Grace Hopper"))
        #expect(Self.labels(in: firstPill).contains("Ada Lovelace"), "the leaving pill still shows who it was")
        // Exactly one author item in the run, however many authors went by.
        let pills = (feed.toolbarItems ?? []).filter { $0.customView is SnapAuthorIdentityView }
        #expect(pills.count == 1)

        // The same author again: no new item, no transition.
        feed.authorBar.showAuthor(Self.model(id: "p3", author: "Grace Hopper", authorID: "prof-2", meta: "@grace · 5m"))
        #expect(Self.authorItem(feed) === second)
    }

    /// A fresh pill is the same pill to the bar: wired, at the width the bar
    /// leaves it, and its taps reach the screen.
    @Test func aFreshPillIsWiredLikeTheFirst() throws {
        let (_, feed) = Self.feed()
        feed.authorBar.showAuthor(Self.model(id: "p1", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada"))
        let first = try #require(Self.authorItem(feed)?.customView as? SnapAuthorIdentityView)
        feed.authorBar.showAuthor(Self.model(id: "p2", author: "Grace Hopper", authorID: "prof-2", meta: "@grace"))
        let fresh = try #require(Self.authorItem(feed)?.customView as? SnapAuthorIdentityView)

        #expect(fresh.onAuthorTapped != nil)
        #expect(first.onAuthorTapped != nil)
        #expect(fresh.widthCap == first.widthCap)
    }

    /// ⚠️ NO DATE ON THE PILL (asked 2026-10-01): its second line is the
    /// author's handle alone — the post's age is the post's, not the
    /// author's. So paging between two posts by one person changes nothing on
    /// it: same item, same words.
    @Test func thePillShowsTheHandleWithoutThePostsAge() throws {
        let (_, feed) = Self.feed()
        feed.authorBar.showAuthor(Self.model(id: "p1", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada · 2h"))
        let first = try #require(Self.authorItem(feed))
        let pill = try #require(first.customView)
        #expect(Self.labels(in: pill).contains("@ada"))
        #expect(!Self.labels(in: pill).contains { $0.contains("2h") || $0.contains("·") },
                "the pill still dates the post: \(Self.labels(in: pill))")

        feed.authorBar.showAuthor(Self.model(id: "p2", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada · 3d"))
        let second = try #require(Self.authorItem(feed))

        #expect(second === first)
        let after = Self.labels(in: try #require(second.customView))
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

    /// ⚠️ THE PILL TAKES ITS OWN WIDTH, CAPPED BY THE TOOLBAR (#925). Every
    /// author's pill (a fresh one per author, #1791) keeps what the host
    /// configured — its taps still route — and it is as wide as its face and
    /// its two lines: a short name gets a short pill, and a long one stops at
    /// the room the toolbar's trailing run leaves
    /// (`SnapBarPillWidths.toolbarAuthor`), truncating inside it.
    @Test func thePillHugsItsAuthorUnderTheToolbarsCap() throws {
        let (nav, feed) = Self.feed()
        // A real width to share out, as the screen's first layout pass has.
        nav.view.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        nav.view.layoutIfNeeded()
        let cap = SnapBarPillWidths.resolve(
            toolbarWidth: 402
        ).toolbarAuthor
        func fitted(_ pill: SnapAuthorIdentityView) -> CGFloat {
            pill.setNeedsLayout()
            pill.layoutIfNeeded()
            return pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
        }

        var widths: [String: CGFloat] = [:]
        for (id, name, meta) in [
            ("prof-1", "Al", "@al · 2h"),
            ("prof-2", "Grace Hopper With A Very Long Name Indeed", "@grace.hopper.the.admiral · 1d"),
            ("prof-3", "Ada Byron", "@ada · 3w"),
        ] {
            feed.authorBar.showAuthor(Self.model(id: "p-\(id)", author: name, authorID: id, meta: meta))
            let pill = try #require(Self.authorItem(feed)?.customView as? SnapAuthorIdentityView)
            #expect(abs(pill.widthCap - cap) < 0.5, "\(id)'s cap is \(pill.widthCap), the toolbar leaves \(cap)")
            #expect(pill.onAuthorTapped != nil)
            widths[id] = fitted(pill)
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

    private static func shownLabels(in view: UIView) -> [UILabel] {
        view.subviews.flatMap { sub -> [UILabel] in
            if let label = sub as? UILabel { return label.isHidden ? [] : [label] }
            // The face's own initials are not the pill's lines.
            return sub.isHidden || sub is MonogramAvatarView ? [] : shownLabels(in: sub)
        }
    }

    /// The pill is the toolbar's (#671): with a media post's thread open the
    /// ✕ takes the nav bar's slot, and the pill stays where it is — a new
    /// author is still its own item there.
    @Test func anAuthorChangeWithTheThreadOpenIsDrawnInTheToolbar() throws {
        let (_, feed) = Self.feed()
        feed.authorBar.showAuthor(Self.model(id: "p1", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada · 2h"))
        let before = try #require(Self.authorItem(feed))
        feed.setEngagedChrome(true, hasMedia: true, animated: false)
        #expect(!(feed.navigationItem.rightBarButtonItems ?? []).contains { $0.customView is SnapAuthorIdentityView })

        feed.authorBar.showAuthor(Self.model(id: "p2", author: "Grace Hopper", authorID: "prof-2", meta: "@grace · 1d"))
        let open = try #require(Self.authorItem(feed))
        #expect(open !== before)
        #expect(open.identifier == SnapToolbarComposer.authorItemIdentifier(for: ProfileID("prof-2")))
        #expect(Self.labels(in: try #require(open.customView)).contains("Grace Hopper"))
    }

    /// The landing install: once the screen has appeared, the item that rode
    /// the presentation in is replaced by a fresh one showing the same author
    /// — what re-installing the item (the comments round trip) did on a device
    /// where the first one was drawn as a square.
    @Test func theItemIsReinstalledOnceTheScreenHasLanded() async throws {
        let (nav, feed) = Self.feed()
        feed.authorBar.showAuthor(Self.model(id: "p1", author: "Ada Lovelace", authorID: "prof-1", meta: "@ada · 2h"))
        let rode = try #require(Self.authorItem(feed))

        // Showing the window is the appearance: willAppear arms the install,
        // didAppear (no flight) spends it.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = nav
        window.isHidden = false
        defer { window.isHidden = true }
        // The install is one turn after the landing, out of its completion.
        for _ in 0..<100 where Self.authorItem(feed) === rode {
            try await Task.sleep(for: .milliseconds(10))
        }

        let landed = try #require(Self.authorItem(feed))
        #expect(landed !== rode)
        // Same pill, under its author's identifier now; not animated, so the
        // swap is one item to the bar, unseen.
        #expect(landed.customView === rode.customView)
        #expect(landed.identifier == SnapToolbarComposer.authorItemIdentifier(for: ProfileID("prof-1")))
        #expect(Self.labels(in: try #require(landed.customView)).contains("Ada Lovelace"))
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

/// No pages, ever: the tests drive the pill directly.
private final class PillFeedProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        throw URLError(.fileDoesNotExist)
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
