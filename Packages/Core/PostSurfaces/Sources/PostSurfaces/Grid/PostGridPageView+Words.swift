import CoreModels
import CoreNavigation
import DesignSystem
import PostGrid
import Transitions
import UIKit

/// A list row of words opening through the hero (#2985): the row's window,
/// and the live twin its flight carries (`PostGridWordsFlightCard`).
extension PostGridPageView {
    /// What a twin of `post`'s row wears beside the post: the row's controls,
    /// date and marks, read off the realized row or worked out as the row
    /// would draw them (`PostGridRowScenery`) — the reveal's stand-in and the
    /// hero's words alike.
    func rowScenery(for post: GalleryPost) -> PostGridRowScenery {
        let row = cell(for: post.id) as? PostGridListRowCell
        return PostGridRowScenery(
            showsAuthorMenu: showsAuthorMenu(for: post),
            // ⚠️ What the row wires — see `configure`: the bookmark always,
            // the repost only once something handles it (#801). The saved
            // state is read from the same store the row reads, so a post
            // saved a moment ago flies home filled in. The like stakes on
            // every row `staking` binds, and its heart is red once the viewer
            // has.
            actions: .init(
                repost: onRepostRequested != nil, bookmark: bookmarks != nil, share: true,
                saved: bookmarks?.isSaved(post.id.rawValue) ?? false,
                stake: staking?.viewerStake(on: post.id)
            ),
            // The row's own date (`PostGridListRowCell.renderedAgeText`).
            ageText: row?.renderedAgeText,
            // The row's relation mark (#2300) and its Follow (#2419).
            authorMark: row?.authorRelationMark ?? authorMarks?.mark(for: post.authorID) ?? .none,
            authorFollow: standInAuthorFollow(for: post)
        )
    }

    /// Whether `postID` opens as a list ROW of words through the hero
    /// (`PostListOpening`, #2985): its words fly, laid out as the page's.
    func opensWordsThroughHero(_ postID: PostID) -> Bool {
        guard drawsRows, style != .rows, let post = post(for: postID), post.kind == .text else { return false }
        let item: PostListOpening.Item = drawsAsTile(postID) ? .tile : .listRow
        return PostListOpening.opening(for: item, hasMedia: false) == .flight
    }

    /// Whether `postID` is words this page draws laid out apart from the
    /// page's (#2988): a tile of words, a Rows row's square of words. Its
    /// own twin flies (`makeWordsTwin`), through the same hero.
    func fliesWordsTwin(_ postID: PostID) -> Bool {
        guard let post = post(for: postID), post.kind == .text else { return false }
        return !opensWordsThroughHero(postID)
    }

    /// The rect a twin of words leaves from and lands on: the tile, or a
    /// Rows row's square (#2170). Nil while it is not realized.
    func wordsTwinFrame(for postID: PostID, in space: UICoordinateSpace) -> CGRect? {
        style == .rows ? rowSquareFrame(for: postID, in: space) : rowFrame(for: postID, in: space)
    }

    /// The hero's content for words laid out apart (#2988): the tile's own
    /// twin (`makeTileStandIn`), or a Rows row's square, at its own size and
    /// corner, its emotes playing with the tile it leaves (#2986). Built at
    /// every staging from the live post: today's count and stake.
    public func makeWordsTwin(for postID: PostID) -> (any ZoomFlightCard)? {
        guard let twin = wordsTwinView(for: postID) else { return nil }
        if let tile = cell(for: postID) { FlightActivity.letPlayThrough(tile) }
        let corner = style == .rows ? rowSquareCornerRadius(for: postID) ?? 0 : tileCornerRadius(for: postID)
        return ZoomTwinContent(twin: twin, cornerRadius: corner)
    }

    /// The view a twin of `postID` is: the tile as this page draws it (a
    /// paired slot's card included), or a Rows row's square — drawn fresh at
    /// the slot's size, with its live count. Nil for a list row, whose words
    /// fly laid out as the page's (`makeWordsFlightCard`).
    public func wordsTwinView(for postID: PostID) -> UIView? {
        guard let post = post(for: postID) else { return nil }
        if style == .rows { return makeRowSquareStandIn(for: post) }
        guard drawsAsTile(postID) || drawsAsPairedCard(postID) else { return nil }
        return makeTileStandIn(for: post)
    }

    /// The window a row of words opens from and closes onto, in this page's
    /// space: the row as the list draws it — the screen's width, square, from
    /// hairline to hairline — and only the part the viewer can see, never
    /// under the bars (a long row running past the top bar or the dock).
    /// Nil for a row that is not realized or not on screen.
    func wordsRowWindow(for postID: PostID) -> CGRect? {
        guard let row = cell(for: postID) as? PostGridListRowCell, row.mediaHeroRect == nil else { return nil }
        let cell = row.convert(row.bounds, to: self)
        let gap = PostGridListRowCell.separatorOffset
        let drawn = CGRect(x: bounds.minX, y: cell.minY - gap, width: bounds.width, height: cell.height + 2 * gap)
        var seen = collectionView.convert(collectionView.bounds, to: self)
        if let window {
            seen = seen.intersection(window.convert(window.bounds.inset(by: window.safeAreaInsets), to: self))
        }
        let shown = drawn.intersection(seen)
        return shown.isNull || shown.height < 1 ? nil : shown
    }

    /// The flight's live twin of `postID`'s row, landing on the page's card
    /// as `pageEnd` describes it; nil for a post this page does not hold.
    ///
    /// Its tile end is the row's window (`wordsRowWindow`), the twin standing
    /// where the row stands in it; a row scrolled away (a close) has none, and
    /// the flight shrinks and fades to the middle (`centeredFallback`) with
    /// the twin standing at its corner.
    func makeWordsFlightCard(for postID: PostID, pageEnd: WordsPageEnd?) -> (any ZoomFlightCard)? {
        guard let post = post(for: postID) else { return nil }
        let row = cell(for: postID) as? PostGridListRowCell
        let width = row?.bounds.width ?? (bounds.width - 2 * PostGridListLayout.rowInset)
        guard width > 0 else { return nil }
        let rowRect = row.map { $0.convert($0.bounds, to: self) }
        let window = wordsRowWindow(for: postID)
        let tile = PostGridWordsFlightCard.End(
            origin: both(rowRect, window).map { CGPoint(x: $0.minX - $1.minX, y: $0.minY - $1.minY) } ?? .zero,
            windowSize: window?.size ?? CGSize(width: 96, height: 96),
            captionLines: captionExpansion.isExpanded(postID) ? nil : PostGridListRowCell.captionLineLimit,
            revealTitle: PostGridListRowCell.showMoreTitle
        )
        let twin = PostGridWordsFlightCard(
            post: post, width: width, imagePipeline: bandImagePipeline, scenery: rowScenery(for: post),
            tile: tile, page: wordsPageEnd(pageEnd, tile: tile),
            pageCardIsOnScreen: pageEnd?.cardIsOnScreen ?? true,
            // Their emotes take over from the twin's on the same frame (#2986).
            playsAlongside: [row, pageEnd?.cardView].compactMap { $0 }
        )
        twin.ground = listGround
        return twin
    }

    /// What this list's rows stand on (#2987): the first opaque ground under
    /// it — the screen's — as drawn now. A close whose page is another kind
    /// lands on it (`PostGridWordsFlightCard.ground`).
    var listGround: UIColor? {
        let grounds = sequence(first: self as UIView, next: { $0.superview }).compactMap { view in
            view.backgroundColor.map { $0.resolvedColor(with: view.traitCollection) }
        }
        return grounds.first { $0.cgColor.alpha > 0.99 }
    }

    /// The page end the twin lands on: the page's card, or — a page that
    /// cannot say yet — where a page at rest draws it, under the bars, whole.
    private func wordsPageEnd(
        _ pageEnd: WordsPageEnd?, tile: PostGridWordsFlightCard.End
    ) -> PostGridWordsFlightCard.End {
        guard let pageEnd else {
            let screen = window?.bounds ?? bounds
            return PostGridWordsFlightCard.End(
                origin: CGPoint(x: PostGridListLayout.rowInset, y: window?.safeAreaInsets.top ?? 0),
                windowSize: screen.size, captionLines: nil, revealTitle: tile.revealTitle
            )
        }
        return PostGridWordsFlightCard.End(
            origin: pageEnd.cardFrame.origin, windowSize: pageEnd.pageSize,
            captionLines: pageEnd.captionLines, revealTitle: pageEnd.revealTitle
        )
    }
}

/// Both, or neither.
private func both<A, B>(_ first: A?, _ second: B?) -> (A, B)? {
    guard let first, let second else { return nil }
    return (first, second)
}
