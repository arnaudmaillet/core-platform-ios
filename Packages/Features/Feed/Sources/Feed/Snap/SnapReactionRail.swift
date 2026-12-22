import CoreModels
import CoreNavigation
import DesignSystem
import EmoteKit
import PostGrid
import UIKit

/// What the reaction rail asks of its screen (#3077): the page's reaction,
/// the page's like as its ♥ draws it, and the pager to hold while the rail
/// is up.
@MainActor
protocol SnapReactionRailHost: UIViewController {
    /// The emote given to the post, as the quick composer's rail gives it
    /// (`FeedViewModel.react`: posted as a comment).
    func react(_ text: String, to id: PostID)
    /// The post's like as the page's ♥ draws it: its live count and whether
    /// the viewer likes it (a stake on it).
    func likeState(for id: PostID) -> SnapReactionRail.LikeState
    var pagerScrollLock: SnapPagerScrollLock { get }
}

/// The post pages' reaction rail (#3077, epic #3075): a long press on ♥ — the
/// media page's author line (`SnapAuthorLineActions`), the text page's card
/// chip — raises Telegram's rail over the page (`ReactionRailOverlay`,
/// EmoteKit): the post's emotes with a count under each
/// (`PostReactionSource`).
///
/// - **The post lifts** (#3086): its media — or its card, on a text page —
///   flies into a preview centred over the rail, a copy kept in step with the
///   page under the blur (`SnapReactionPreview`); the rail under it is the
///   screen's width, one row that scrolls sideways: ❤️, every emote counted
///   at least once, then the fillers.
/// - **A tap reacts**: the count one more with the pop and a tick, then the
///   rail closes; the reaction goes the page's way (the emote posted as a
///   comment), behind the member gate.
/// - **❤️ is the page's like** (the owner, 2026-12-21: « le cœur doit être
///   partout, c'est une emote dans la liste des emotes et à la fois l'icône de
///   like sur la page »): in the slot over the pressed ♥, its count the
///   post's like count and its tint the viewer's like (`likeState`); its tap
///   is the pressed ♥'s own (`open`'s `liking`: the page's like path and
///   feedback, no comment), then both counts read the page's again and the
///   rail closes, as after any reaction.
/// - **The page holds still** while it is up: the overlay covers the window,
///   and the pager is held (`SnapPagerScrollLock`).
/// - **The full panel** (#3078): the chevron, or a pull down — the hold's
///   finger carrying on, or a new touch — grows the rail into the emote
///   keyboard's panel, the post's reactions with their counts as its first
///   section (`PostReactionSource`, a row of the panel: the rail's slots, ❤️
///   among them, then the next); a tap there reacts the same way, once, and
///   lands in the viewer's recents — ❤️, anywhere in it, likes.
/// - **One per viewer** under `-reaction-toggle` (#3084, `togglesReactions`):
///   a tap on an emote the viewer gave takes it back (one fewer, the tint
///   gone), a reaction is no comment any more (`PostReactionSource
///   .toggleReaction` alone, still simulated), and ❤️ is the page's like,
///   which the stake session toggles the same way.
@MainActor
final class SnapReactionRail {
    /// The page's like, as its ♥ draws it: the post's like count, and
    /// whether the viewer likes it.
    struct LikeState: Equatable {
        var count: Int?
        var liked: Bool
    }

    private unowned let host: any SnapReactionRailHost
    let source: any PostReactionSource
    private let engine: EmoteEngine
    private let recents: EmoteRecents
    private var overlay: ReactionRailOverlay?
    /// The post the rail is up for.
    private(set) var postID: PostID?
    /// The copy lifted for it (#3086), given back at the close.
    private(set) var preview: SnapReactionPreview?
    /// The pressed ♥'s own tap, the page's like.
    private var liking: (() -> Void)?
    var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }
    /// One reaction per emote per viewer, given and taken back by the same
    /// tap, and posted as no comment (#3084, `ReactionToggle`).
    let togglesReactions: Bool

    init(
        host: any SnapReactionRailHost, source: any PostReactionSource, engine: EmoteEngine, recents: EmoteRecents,
        togglesReactions: Bool = ReactionToggle.isOn
    ) {
        self.host = host
        self.source = source
        self.engine = engine
        self.recents = recents
        self.togglesReactions = togglesReactions
    }

    /// The rail on today's simulated data (`SimulatedPostReactions`), the
    /// app's emotes and the viewer's recents.
    static func simulated(host: any SnapReactionRailHost) -> SnapReactionRail {
        SnapReactionRail(
            host: host, source: SimulatedPostReactions(catalog: .shared, recents: .shared), engine: .shared,
            recents: .shared
        )
    }

    var isOpen: Bool { overlay?.isPresented == true }

    /// The emotes' art, asked for ahead (Telegram's rail opens on drawn
    /// emotes, never on placeholders).
    private lazy var prefetch = EmotePrefetch(engine: engine)

    /// Warms the art of `post`'s rail: the settled page's, so a long press
    /// on its ♥ finds every emote drawn (filmed without it: half the slots
    /// still a skeleton 0.5 s after the press, on a first opening).
    func warm(for post: PostID) {
        let items = items(for: post, columns: columns(in: host.view.window ?? host.view))
        prefetch.warm(items.map(\.emote.insertionText), pixelSide: ReactionRailView.artPixelSide)
    }

    /// The rail for `post` under `preview`, the page's post lifted (#3086),
    /// raised by `pressed`, the long-pressed ♥ — its look, its finger — whose
    /// own tap is `liking`.
    func open(
        for post: PostID, from pressed: UIView, finger: UIGestureRecognizer? = nil,
        preview: SnapReactionPreview? = nil, liking: @escaping () -> Void
    ) {
        guard !isOpen, let window = pressed.window ?? host.view.window else { return }
        let overlay = self.overlay ?? makeOverlay()
        self.overlay = overlay
        // A copy still flying home from a close cut short goes now.
        self.preview?.release()
        self.preview = preview
        postID = post
        self.liking = liking
        overlay.reducesMotion = reducesMotion
        host.pagerScrollLock.hold(.reactionRail)
        let source = ReactionRailOverlay.Source(view: pressed, finger: finger, preview: preview?.content)
        overlay.present(items(for: post, columns: columns(in: window)), from: source, in: window)
        #if DEBUG
        debugOpenings.append(post)
        #endif
    }

    /// Closes it, as a tap outside does.
    func close(animated: Bool = true) {
        overlay?.dismiss(animated: animated)
    }

    /// The rail's row (#3086): ❤️, the page's like, first; then every emote
    /// the post was given, most counted first; then, short of `columns` in
    /// all — the panel's row on show at once — the fillers.
    func items(for post: PostID, columns: Int) -> [ReactionRailItem] {
        guard let like = likeItem(for: post) else { return source.reactions(for: post, filling: columns) }
        return [like] + source.reactions(for: post, filling: columns - 1)
    }

    /// The columns a row has on `view`'s width (`ReactionRailLayout`).
    private func columns(in view: UIView) -> Int {
        ReactionRailLayout.columns(availableWidth: view.bounds.width - 2 * ReactionRailLayout.screenMargin)
    }

    /// ❤️ as the page's ♥ stands for `post`.
    private func likeItem(for post: PostID) -> ReactionRailItem? {
        guard let heart = engine.catalog.emote(id: SnapQuickComment.heartID) else { return nil }
        let state = host.likeState(for: post)
        return ReactionRailItem(emote: heart, count: state.count, isMine: state.liked, isLike: true)
    }

    /// `post`'s like moved (the store's live count, a stake): ❤️ follows it
    /// while the rail is up for it.
    func likeChanged(on post: PostID) {
        guard isOpen, post == postID else { return }
        let state = host.likeState(for: post)
        overlay?.setLike(count: state.count, isMine: state.liked)
        // The text page's card drew its like again: so does its copy.
        preview?.refresh()
    }

    private func makeOverlay() -> ReactionRailOverlay {
        let overlay = ReactionRailOverlay(engine: engine, recents: recents)
        overlay.showsExpandButton = true
        overlay.togglesReactions = togglesReactions
        overlay.onSelect = { [weak self] item in self?.reacted(with: item) }
        overlay.onDismiss = { [weak self] in
            guard let self else { return }
            postID = nil
            liking = nil
            preview?.release()
            preview = nil
            host.pagerScrollLock.release(.reactionRail)
        }
        return overlay
    }

    /// A tap on the rail: the reaction, the page's way — a guest meets the
    /// gate, as on the composer's rail. On ❤️, the page's like: the pressed
    /// ♥'s own tap (its gate, its path, its feedback), then ❤️ and the ♥'s
    /// still read the page's like again. One per viewer (#3084): the emote
    /// given or taken back, and no comment posted.
    private func reacted(with item: ReactionRailItem) {
        guard let post = postID else { return }
        if item.isLike {
            liking?()
            likeChanged(on: post)
            return
        }
        let emote = item.emote
        MemberGates.perform(.comment, from: host) { [weak self] in
            guard let self else { return }
            guard !togglesReactions else {
                source.toggleReaction(emote, on: post)
                return
            }
            source.didReact(emote, on: post)
            host.react(emote.insertionText, to: post)
        }
    }

    #if DEBUG
    /// Every opening, in order. Tests.
    private(set) var debugOpenings: [PostID] = []
    /// The rail on show. Tests, the demo.
    var debugOverlay: ReactionRailOverlay? { overlay }
    #endif
}
