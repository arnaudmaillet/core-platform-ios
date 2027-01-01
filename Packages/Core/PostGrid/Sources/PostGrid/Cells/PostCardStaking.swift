import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import EntityStore
import UIKit

/// A surface drawing its own copies of posts, told when an author edits one's
/// caption (#3109), or when the server refused the edit, with the old words.
@MainActor
public protocol PostCaptionEditShowing: AnyObject {
    /// `edits`: what each post says now. A surface drawing none of them, or
    /// already saying so, does nothing.
    func captionsWereEdited(_ edits: [PostID: String])
}

/// What a card's like chip does with a wallet — one object per SURFACE (a For
/// You page, a profile gallery), shared by every row it draws.
///
/// The STAKE is the surface's `StakeSession` (#2532), the one every stake
/// control spends through — the feed's rail, the comments bar, a card: wallet
/// first, the clamp, the haptics, the receipts on the chip, the undo toast and
/// its burst, the menu's Undo while that toast is up. This wires the chips to
/// it and keeps the two jobs that are not staking:
///
/// The COUNT, from the app's `EntityStore` (#896): every bound card draws
/// its post's live count — a stake from any surface (`WalletStakeLikes`), a
/// realtime tick or a fresher read the feed made — and tells the store the
/// count its own post carried, for a post no feed has loaded yet. A bare
/// tile, which draws a count but no heart, binds its count alone
/// (`bindCount`).
///
/// Where a post takes up to three reactions (#3216, `reactions`), that count is
/// everyone's reactions, and the viewer's stand in the ♥'s place on the row.
///
/// And the SAVE glyph of every bound row: the store's saved fact is written
/// by the app's one `PostBookmarkStore`, so a save made in the feed, on
/// another surface's card or on the post page re-draws the row's glyph here.
///
/// And the CAPTION an author just edited (#3109): a grid draws its own copy of
/// each post, so the surface is told (`showCaptionEdits(on:)`) and reads every
/// delivery through `withCaptionEdit`.
///
/// And what moderation imposes on the VIEWER'S OWN post (#3112): the store
/// holds it for no one else's, so a card has nothing to hide.
@MainActor
public final class PostCardStaking {
    /// The surface's stakes: every bound chip spends through it.
    private let stakes: StakeSession
    /// The posts' live counts, through the store's post seams (#2377).
    private let entities: (any PostEntityReading & PostEntityWriting)?
    /// Where a bound row's save glyph reads its answer back.
    private let saves: PostBookmarkStore
    private var entityObservation: EntityObservation?
    private var reactionsObservation: StoreObservation?
    /// Which post each bound card shows, for its count and save glyph — keyed
    /// by the CELL, weakly: a row is recycled onto another post, and keyed by
    /// post it would stay listed under the one it no longer draws.
    private let cells = NSMapTable<UIView, NSString>.weakToStrongObjects()
    /// The readouts bound for their count alone (`bindCount`): a bare tile,
    /// whose heart never shows the viewer's stake.
    private let countCells = NSMapTable<UIView, NSString>.weakToStrongObjects()

    /// Each card keeps the count its post was configured with.
    public convenience init(wallet: any WalletStaking, saves: PostBookmarkStore) {
        self.init(wallet: wallet, entities: nil, saves: saves)
    }

    /// - Parameter reactions: the viewer's reactions (#3216), the app's one
    ///   copy. Nil: a like is a like.
    /// - Parameter entities: where the cards' counts come from. Nil: each
    ///   card keeps the count its post was configured with.
    /// - Parameter saves: the pile whose answers a bound row's save glyph
    ///   draws again when the store says a save changed: the app's one
    ///   (#2376).
    public init(
        wallet: any WalletStaking,
        reactions: PostReactions? = nil,
        entities: (any PostEntityReading & PostEntityWriting)?,
        saves: PostBookmarkStore
    ) {
        stakes = StakeSession(wallet: wallet, reactions: reactions)
        self.entities = entities
        self.saves = saves
        entityObservation = entities?.observePosts { [weak self] change in
            self?.refreshCounts(change)
            self?.announceCaptionEdits(change)
        }
        // A stake control draws its number with its ♥ (`showReactions`).
        reactionsObservation = reactions?.changes.observeOnMain { [weak self] post in
            self?.refreshCounts(.some([post]), readoutsOnly: true)
        }
    }

    /// Wires `cell`'s like chip to stake on `postID`. Call after
    /// `configure(with:)`.
    public func bind(_ cell: PostGridListRowCell, to postID: PostID) {
        countCells.removeObject(forKey: cell)
        cells.setObject(postID.rawValue as NSString, forKey: cell)
        cell.stakeTapAmount = WalletStore.Policy.defaultStakeAmount
        cell.onStake = { [weak self, weak cell] amount in
            guard let self, let cell else { return }
            stakes.stake(.likes(amount), on: postID, from: cell)
        }
        // The empty pack's row opens the Shop, found up the card's responder
        // chain (`StakeShopOpening`) — For You, a profile, a place page alike.
        // None while a like is free (#3095): the chip's long press is quiet.
        cell.stakeMenu = !stakes.chargesLikes ? nil : { [weak self, weak cell] in
            guard let self, let cell else { return nil }
            return stakes.menu(for: postID, from: cell)
        }
        stakes.bind(cell, to: postID)
        showLiveCount(on: cell, for: postID)
    }

    /// Keeps `readout`'s heart on what the viewer has staked on `postID` —
    /// now, and whenever the wallet moves (a stake placed in the feed shows
    /// on the card that opened it) — WITHOUT making it a control: nothing on
    /// it spends. For You's compact cards (`PostLikeReadoutView`, a mosaic
    /// tile's count). Call after `configure(with:)`.
    public func bindReadout(_ readout: any PostCardLikeReadout, to postID: PostID) {
        countCells.removeObject(forKey: readout)
        cells.setObject(postID.rawValue as NSString, forKey: readout)
        stakes.bindReadout(readout, to: postID)
        showLiveCount(on: readout, for: postID)
    }

    /// Keeps `readout`'s COUNT on its post's live one, and nothing else: a
    /// bare tile (a profile's media mosaic) draws a count without wearing the
    /// viewer's stake, so its heart stays as `configure` drew it. Call after
    /// `configure(with:)`.
    public func bindCount(_ readout: any PostCardLikeReadout, to postID: PostID) {
        cells.removeObject(forKey: readout)
        stakes.unbind(readout)
        countCells.setObject(postID.rawValue as NSString, forKey: readout)
        showLiveCount(on: readout, for: postID)
    }

    /// The post's live count, on a card just configured with its post's:
    /// the store learns the card's count if it knew none, and the card
    /// draws the store's.
    private func showLiveCount(on readout: any PostCardLikeReadout, for postID: PostID) {
        guard let entities else {
            if let carried = readout.postLikeCount {
                showLikes(carried, on: readout, for: postID)
            }
            return
        }
        (readout as? any PostStandingShowing)?.showStanding(entities.post(postID)?.standing, of: postID)
        if let carried = readout.postLikeCount {
            entities.mergeCounts([postID: PostCounts(likes: carried)], tier: .recent, freshness: .ifUnknown)
        }
        if let live = entities.post(postID)?.likeCount {
            showLikes(live, on: readout, for: postID)
        }
        guard let row = readout as? PostGridListRowCell else { return }
        let carried = PostCounts(comments: row.closingLine.comments, shares: row.closingLine.shares)
        if carried != PostCounts() { entities.mergeCounts([postID: carried], tier: .recent, freshness: .ifUnknown) }
        if let live = entities.post(postID) { row.showCounts(of: live) }
    }

    private func showLikes(_ count: Int64, on readout: any PostCardLikeReadout, for postID: PostID) {
        readout.showLikeCount(count, besideLikes: stakes.besideLikes(on: postID))
        (readout as? PostGridListRowCell)?.showOthersLikes(stakes.othersLikes(on: postID, likes: count))
    }

    // MARK: - Caption edits (#3109)

    /// The surfaces told when a post's caption is edited, weakly.
    private let captionSurfaces = NSHashTable<AnyObject>.weakObjects()

    /// Tells `surface`, for as long as it lives, of every caption edited.
    public func showCaptionEdits(on surface: any PostCaptionEditShowing) {
        captionSurfaces.add(surface)
    }

    /// `post` with the caption its author gave it here, when they did: what a
    /// surface reads every post it is handed through, since a gallery's own
    /// copy and a page on its way still say the old words.
    public func withCaptionEdit(_ post: GalleryPost) -> GalleryPost {
        guard let edit = entities?.post(post.id)?.captionEdit, edit.holds, edit.text != post.caption
        else { return post }
        var copy = post
        copy.caption = edit.text
        return copy
    }

    private func announceCaptionEdits(_ change: EntityChange<PostID>) {
        guard let entities, case .some(let ids) = change, captionSurfaces.count > 0 else { return }
        var edits: [PostID: String] = [:]
        for id in ids {
            if let edit = entities.post(id)?.captionEdit { edits[id] = edit.text }
        }
        guard !edits.isEmpty else { return }
        for case let surface as any PostCaptionEditShowing in captionSurfaces.allObjects {
            surface.captionsWereEdited(edits)
        }
    }

    /// The store moved: every bound card of a changed post draws its count,
    /// and every bound row its save glyph (a viewer change, `.everything`,
    /// re-reads them all).
    private func refreshCounts(_ change: EntityChange<PostID>, readoutsOnly: Bool = false) {
        guard let entities else { return }
        for table in [cells, countCells] {
            let enumerator = table.keyEnumerator()
            while let cell = enumerator.nextObject() as? any PostCardLikeReadout {
                guard let key = table.object(forKey: cell) as String? else { continue }
                let postID = PostID(key)
                guard change.contains(postID), !readoutsOnly || !(cell is any StakeControl) else { continue }
                if let live = entities.post(postID)?.likeCount {
                    showLikes(live, on: cell, for: postID)
                }
                (cell as? any PostStandingShowing)?.showStanding(entities.post(postID)?.standing, of: postID)
                guard let row = cell as? PostGridListRowCell else { continue }
                row.isBookmarked = saves.isSaved(key)
                if let live = entities.post(postID) { row.showCounts(of: live) }
            }
        }
    }

    /// `post` with the number a bound card draws, for a COPY of one (a
    /// flight's card, a close's stand-in, a lifted preview), or the count
    /// changes in the landing frame. To draw, never to hand on: its count is
    /// every reaction (#3216), not the likes.
    public func drawnCopy(of post: GalleryPost) -> GalleryPost {
        var copy = liveCopy(of: post)
        copy.reactionCount = stakes.displayedCount(on: post.id, likes: copy.reactionCount)
        return copy
    }

    /// `post` with its live counts. Each stays the post's own where the store
    /// knows none; a card that draws no like count draws none here.
    public func liveCopy(of post: GalleryPost) -> GalleryPost {
        guard let live = entities?.post(post.id) else { return post }
        var copy = post
        if post.reactionCount != nil { copy.reactionCount = live.likeCount ?? post.reactionCount }
        copy.commentCount = live.commentCount ?? post.commentCount
        copy.shareCount = live.shareCount ?? post.shareCount
        return copy
    }

    /// The viewer shared `postID` from a card: its count moves at once, on
    /// every screen (#3253).
    public func countShare(of postID: PostID) { entities?.addShares(1, to: postID) }

    /// What the viewer has staked on `postID` — the answer a bound row draws,
    /// for a copy that has no binding (a flight's card, a menu's row).
    public func viewerStake(on postID: PostID) -> Int {
        stakes.total(on: postID)
    }

    /// The surface left the screen (`StakeSession.end`). A burst whose toast
    /// is still up stays undoable — the toast follows the screen on top and
    /// commits the burst when it ends (#1375, the owner 2026-10-18); a burst
    /// with no toast is committed now (#676).
    public func endSession() {
        stakes.end()
    }

    // MARK: - Spending

    /// Internal for tests: the menu's state is the testable seam (a raised
    /// menu cannot be read back from a cell).
    func menuState(for key: String) -> StakeMenu.State {
        stakes.menuState(for: PostID(key))
    }

    /// The ♥ of `postID`'s "…" menu, raised from `source`: its amounts, or —
    /// a like being free (#3095) — the like itself, given or taken back.
    /// Nil for a guest, who has no ♥ there (#1146).
    public func menuRow(for postID: PostID, from source: UIView) -> PostCardMenuAction? {
        let isOn = viewerStake(on: postID) > 0
        guard !stakes.chargesLikes else {
            return stakeMenu(for: postID, from: source).map { .like(isOn: isOn, amounts: $0) }
        }
        guard !MemberGates.isGuest(source) else { return nil }
        return .toggleLike(isOn: isOn) { [weak self, weak source] in
            guard let self, let source else { return }
            stakes.stake(.likes(WalletStore.Policy.defaultStakeAmount), on: postID, from: source)
        }
    }

    /// The stake menu for `postID` raised from anywhere — a post's long-press
    /// or "..." menu (#1498: the palette's ♥ opens the amounts, the owner's
    /// choice). The card that shows the post, if one is bound, plays the
    /// receipt; the toast rises from `source`'s screen. Nil for a guest
    /// (#1146), as on the card.
    public func stakeMenu(for postID: PostID, from source: UIView) -> UIMenu? {
        stakes.menu(for: postID, from: source)
    }

    /// Internal for tests: one stake, as the chip (`cell`) or a menu raised
    /// from `source` asks it.
    func stake(_ spend: WalletStakeSpend, on key: String, cell: PostGridListRowCell?, source: UIView) {
        stakes.stake(spend, on: PostID(key), from: cell ?? source)
    }

    #if DEBUG
    /// Internal for tests: what this surface can still take back on a post.
    public func debugUndoable(on postID: PostID) -> Int { stakes.menuState(for: postID).undoable }
    #endif
}
