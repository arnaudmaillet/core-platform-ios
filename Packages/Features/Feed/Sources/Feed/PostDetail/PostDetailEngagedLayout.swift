import DesignSystem
import ThreadKit
import UIKit

/// What the engaged layout asks of its panel (#2523): its view, which holds
/// the composer and the streams' surface and whose keyboard guide the
/// composer rides, the text size, the composer, the surface that moves and
/// hides the streams, the streams themselves and the one on screen, the
/// composer's soft edge, whether the post's actions are shown, and the
/// keyboard's cover (`PostDetailKeyboardWatch`).
@MainActor
protocol PostDetailEngagedLayoutHost: AnyObject {
    var view: UIView! { get }
    var traitCollection: UITraitCollection { get }
    var composeBar: CommentsInputBar { get }
    var streamSurface: UIView { get }
    var streams: [CommentStream] { get }
    var stream: CommentStream { get }
    var bottomEdge: SoftBottomEdge { get }
    var showsPostActions: Bool { get }
    var keyboardHeightFromBottom: CGFloat? { get }
    /// The feed around a text page (#2844): its toolbar stands where the
    /// composer would.
    var feedPage: PostDetailViewController.FeedPage? { get }
}

/// The engaged layout, out of `PostDetailViewController` (#2523): the
/// composer's rest line, lift and entrance, its soft edge, the engaged
/// insets and the keyboard's lift. The only writer of the composer's and the
/// streams' bottom constraints, of the edge's showing and of
/// `engagedStreamInsets`.
///
/// ⚠️ ITS CALLERS PICK THE TIME: the entrance runs inside the host's master
/// spring, the insets inside the Snap transitions, and the panel's
/// `viewDidLoad` installs the composer, then the streams. Every entry point
/// runs in the caller's turn: no `Task`, no hop.
@MainActor
final class PostDetailEngagedLayout {
    private unowned let host: any PostDetailEngagedLayoutHost

    init(host: any PostDetailEngagedLayoutHost) {
        self.host = host
    }

    private var composeBottomDefault: NSLayoutConstraint?
    private var composeBottomEngaged: [NSLayoutConstraint] = []
    /// **The action column (`SnapActionColumn`).** The engaged composer
    /// stands its stake and rail slot ON the media layout's like and repost
    /// bubbles — same size, same screen coordinates — so opening and closing
    /// the comments crossfades two bubbles that never move. The slot wears
    /// the post's sound (`publishedRailFace`); the composer's own bubble —
    /// the emote button, the send over a draft — stands beside it, on the
    /// row (#2308).
    ///
    /// - AT REST the bar's input row sits on the toolbar like every composer's
    ///   (`SnapActionColumn.inputRestingGap`) and the bar lifts its column to
    ///   the column's line; its trailing edge is the column's inset from the
    ///   screen's (not `lg`); the entrance is alpha only — no
    ///   micro-translation.
    /// - KEYBOARD UP the bar does NOT move: only its input row rides the
    ///   keyboard's top, `sm` above it, widening into the column's width as it
    ///   rises (`CommentsInputBar.riseWithKeyboard(of:)`). The column's bubbles
    ///   hold the media layout's coordinates under the keyboard (asked
    ///   2026-10-02).
    /// The stream's bottom when not engaged: the composer's top, or the risen
    /// input row's — whichever is higher (`configureViews`).
    private var scrollBottomDefault: [NSLayoutConstraint] = []
    private var scrollBottomEngaged: NSLayoutConstraint?
    /// Whether the composer is offstage (`setComposerEntranceState`): its
    /// soft edge waits for it.
    private var composerOffstage = false

    /// How far the keyboard holds the composer's input row above the bar's
    /// resting top: the room Recent gives up to ride it (#2007). Read off the
    /// solved layout, as a conversation reads it.
    var composerRise: CGFloat {
        guard composerTracksKeyboard, engagedStreamInsets != nil, !host.composeBar.isHidden else { return 0 }
        return max(0, host.composeBar.frame.minY - host.composeBar.occupiedMinY)
    }

    /// The streams' surface, ending at the composer's top: installed after
    /// the composer (`installComposer`), whose anchors it reads.
    func installStream() {
        // Scroll view fills above the compose bar. The default bottom stops
        // at the bar's top at rest, and at its input row's top while the
        // keyboard lifts the row above the bar (the bar itself never moves):
        // the higher of the two, pulled down to the bar by a low-priority
        // reach. The engaged context swaps all three for a full-bleed bottom
        // so the stream glides BEHIND the footer.
        let streamView = host.streamSurface
        let reach = streamView.bottomAnchor.constraint(equalTo: host.composeBar.topAnchor)
        reach.priority = .defaultLow
        scrollBottomDefault = [
            streamView.bottomAnchor.constraint(lessThanOrEqualTo: host.composeBar.topAnchor),
            streamView.bottomAnchor.constraint(lessThanOrEqualTo: host.composeBar.inputRowTopAnchor),
            reach,
        ]
        streamView.translatesAutoresizingMaskIntoConstraints = false
        host.view.addSubview(streamView)
        NSLayoutConstraint.activate([
            streamView.topAnchor.constraint(equalTo: host.view.topAnchor),
            streamView.leadingAnchor.constraint(equalTo: host.view.leadingAnchor),
            streamView.trailingAnchor.constraint(equalTo: host.view.trailingAnchor),
        ] + scrollBottomDefault)
    }

    /// The composer, with its resting bottom (`composeBottomDefault`).
    /// Before the streams (`installStream`).
    func installComposer() {
        host.view.addSubview(host.composeBar)
        host.composeBar.translatesAutoresizingMaskIntoConstraints = false
        // Sits at the safe-area bottom for good; only its input row rides the
        // keyboard (`riseWithKeyboard`). Stored: the engaged context replaces
        // it (`setEngagedInsets`) — there the composer must occupy the NATIVE
        // FOOTER'S band, which the safe area deliberately still contains.
        let bottom = host.composeBar.bottomAnchor.constraint(
            equalTo: host.view.safeAreaLayoutGuide.bottomAnchor, constant: -Spacing.sm
        )
        composeBottomDefault = bottom
        NSLayoutConstraint.activate([
            host.composeBar.leadingAnchor.constraint(equalTo: host.view.leadingAnchor, constant: Spacing.lg),
            // The column's inset from the screen's edge, so the column stands
            // on the media layout's bubbles.
            host.composeBar.trailingAnchor.constraint(
                equalTo: host.view.trailingAnchor, constant: -SnapActionColumn.trailingInset
            ),
            bottom,
        ])
        host.composeBar.riseWithKeyboard(of: host.view.keyboardLayoutGuide)
    }

    /// The STREAM's shrink for the engagement, 0 (engaged) → 1 (dismissed).
    ///
    /// It scales the list and nothing else. The composer is a sibling of the
    /// list, not a child, so it holds its size and position at the screen's
    /// edge while the content pulls away — which is the whole point: a bar
    /// that scales stops being chrome and starts being part of the moving
    /// layer.
    func setStreamTransitionProgress(_ progress: CGFloat) {
        let t = min(max(0, progress), 1)
        let scale = 1 + (SnapCommentsLayout.streamEntranceScale - 1) * t
        host.streamSurface.transform = CGAffineTransform(scaleX: scale, y: scale)
    }

    /// The composer's entrance state for the engaged footer handoff:
    /// offstage = invisible. ALPHA ONLY: the column's bubbles stand on the
    /// media layout's like and repost bubbles (`SnapActionColumn`), and a
    /// slide would move them — the two layouts crossfade in place.
    /// Set offstage BEFORE the spring; animate to onstage INSIDE it.
    func setComposerEntranceState(offstage: Bool) {
        host.composeBar.alpha = offstage ? 0 : 1
        // The soft edge rides the same seam, inside the master spring both
        // ways: it comes with the composer and goes with it.
        composerOffstage = offstage
        wearBottomEdge()
        updateBottomEdge()
    }

    /// The composer's bottom edge: UIKit's soft scroll edge, the composer the
    /// pocket over the stream on screen, as a conversation's and the inbox's
    /// (#2744) — no frost band, and no veil on any format (a text post's
    /// washed its comments grey-white). On a window only, once
    /// (`SoftBottomEdge`); the comments sheet wears the same (#2087). A text
    /// page in its feed wears it on its own pocket (`pagePocket`).
    func wearBottomEdge() {
        guard host.view.window != nil, !host.bottomEdge.isWorn else { return }
        updateBottomEdge()
        let pocket: UIView = host.feedPage == nil ? host.composeBar : installPagePocket()
        host.bottomEdge.wear(
            pocket: pocket, over: host.streams.map(\.collectionView), visible: host.stream.collectionView
        )
    }

    /// ⚠️ A TEXT PAGE'S FADE IS THE PAGE'S OWN (#2844, the owner 2026-12-11):
    /// its composer bar is gone, and the screen's toolbar is fixed to the
    /// screen — a fade drawn under it stayed with the screen while the
    /// pages slid, and the leaving page's list ended sharp above the
    /// separator between posts. So the page carries its own pocket: an inert
    /// view over the toolbar's zone at the page's foot, which UIKit's soft
    /// scroll edge stands over (`SoftBottomEdge`), sliding with the page,
    /// arriving or leaving. The toolbar names no list for its own edge, so
    /// a settled page wears one fade, its own.
    ///
    /// ⚠️ THE POCKET MUST HOLD CONTENT for UIKit to draw the edge
    /// (`BottomEdgeBlurView`): a clear one-space label.
    private(set) lazy var pagePocket: UIView = {
        let pocket = UIView()
        pocket.isUserInteractionEnabled = false
        pocket.accessibilityElementsHidden = true
        let element = UILabel()
        element.text = " "
        element.textColor = .clear
        element.isAccessibilityElement = false
        pocket.addSubview(element)
        return pocket
    }()
    private var pagePocketHeight: NSLayoutConstraint?

    /// The page's pocket at its foot, as tall as the toolbar's zone; handed
    /// the edge when it was worn on the composer before the page joined its
    /// feed. Returns the pocket.
    @discardableResult
    func installPagePocket() -> UIView {
        let pocket = pagePocket
        if pocket.superview !== host.view {
            pocket.translatesAutoresizingMaskIntoConstraints = false
            host.view.addSubview(pocket)
            let height = pocket.heightAnchor.constraint(equalToConstant: pagePocketZone)
            pagePocketHeight = height
            NSLayoutConstraint.activate([
                pocket.leadingAnchor.constraint(equalTo: host.view.leadingAnchor),
                pocket.trailingAnchor.constraint(equalTo: host.view.trailingAnchor),
                pocket.bottomAnchor.constraint(equalTo: host.view.bottomAnchor),
                height,
            ])
        }
        host.bottomEdge.move(to: pocket)
        return pocket
    }

    /// The toolbar's zone at the page's foot: the engaged bottom inset less
    /// the rows' breath over it.
    private var pagePocketZone: CGFloat {
        guard let engaged = engagedStreamInsets else { return SnapToolbarZone.height }
        return max(0, engaged.bottom - engagedFooterClearance)
    }

    /// Extra bottom room so resting content clears the composer: the bar's
    /// resting top above the footer line (its rest gap and its height, the
    /// lifted column and the stake on it included), plus the breath a resting
    /// row keeps above it — the column's two bubbles sit at the trailing
    /// edge, where a resting row's ♥ would be.
    ///
    /// ⚠️ LESS THE SECTION'S OWN BOTTOM INSET (#1923). The last row already
    /// ends `Spacing.lg` above the content's end; counted on top of the
    /// breath, the comments rested ~24 pt higher over the composer than a
    /// conversation's messages over theirs (the owner, 2026-10-30). The two
    /// streams now keep the same `Spacing.sm` there.
    ///
    /// A text page in its feed has no composer (#2844): its rows clear the
    /// screen's toolbar, held in its zone (`SnapToolbarZone`), by the breath
    /// alone.
    var engagedFooterClearance: CGFloat {
        guard host.feedPage == nil else { return Self.composerTopBreath - streamSectionVerticalInsets }
        return composerRestingGap + restingComposerHeight(for: .large) + Self.composerTopBreath
            - streamSectionVerticalInsets
    }

    /// The resting composer's height: its column as it stands — the slot
    /// alone once a media page folds its column (#1923).
    func restingComposerHeight(for category: UIContentSizeCategory) -> CGFloat {
        CommentsInputBar.restingHeight(for: category, showsStake: host.composeBar.showsStake)
    }

    /// Between the resting composer's top and the last row resting above it:
    /// a conversation's (`ConversationThreadViewController.syncBottomClearance`).
    private static let composerTopBreath: CGFloat = Spacing.sm

    /// The composer's resting gap above the footer line: its input row
    /// `glassGap` above the toolbar's glass — the bar lifts its own column
    /// (`SnapActionColumn`).
    var composerRestingGap: CGFloat { SnapActionColumn.inputRestingGap + composerLift }

    /// (#1716, #1722): the composer rises with the page's bottom block — one
    /// breath over the bar — so the action column keeps its place.
    private var composerLift: CGFloat = SnapActionColumn.bottomBreath

    func setComposerLift(_ lift: CGFloat) {
        guard lift != composerLift else { return }
        // A rest line already drawn moves by the difference.
        composeBottomEngaged.first?.constant -= lift - composerLift
        composerLift = lift
    }

    func setEngagedInsets(top: CGFloat, bottomInset: CGFloat) {
        // The strip inset is the ONLY top authority in the engaged context:
        // the full-cell scroll view would otherwise also inherit the safe
        // area's automatic adjustment and double-inset the resting position.
        // TOTAL immersion: the stream spans the full height and glides
        // BEHIND the footer too — the scroll's bottom swaps from the
        // compose bar's top to the view's bottom, with a bottom inset so
        // resting content still clears the composer. Its soft edge keeps
        // the bar legible over the moving rows.
        NSLayoutConstraint.deactivate(scrollBottomDefault)
        if scrollBottomEngaged == nil {
            scrollBottomEngaged = host.streamSurface.bottomAnchor.constraint(equalTo: host.view.bottomAnchor)
        }
        scrollBottomEngaged?.isActive = true
        // Recorded so the empty page can be sized against the SETTLED
        // geometry on frame 0 — the stream is still growing into these
        // numbers while the transition runs.
        let bottom = toolbarFloor(max(0, bottomInset)) + engagedFooterClearance
        engagedStreamInsets = (top: max(0, top), bottom: bottom)
        pagePocketHeight?.constant = pagePocketZone
        host.streams.forEach { $0.applyEngagedInsets(top: max(0, top), bottom: bottom) }
        updateBottomEdge()
        // Z-ORDER, load-bearing: the scroll view is added AFTER the compose
        // bar at build time (harmless while it ended at the bar's top), so
        // at full height it would sit ABOVE the composer and swallow every
        // touch on it — taps, the ✕, the swipe pan (found via hit logging:
        // bar frame contained the point, a CommentRowView won). The composer
        // must cap the stack in the engaged context.
        host.view.bringSubviewToFront(host.composeBar)

        // The composer OCCUPIES THE NATIVE FOOTER'S BAND: the feed keeps
        // its toolbar structurally present for the whole engagement (the
        // safe area must never move — that's the zero-churn contract), so
        // the resting position anchors to the WINDOW's home-indicator
        // inset (`bottomInset`, toolbar-independent) instead of the safe
        // area. The keyboard never moves the BAR: its input row rides the
        // guide on its own (`riseWithKeyboard`), measured from the screen's
        // edge too.
        host.view.keyboardLayoutGuide.usesBottomSafeArea = false
        composeBottomDefault?.isActive = false
        NSLayoutConstraint.deactivate(composeBottomEngaged)
        // The rest line: the input row `glassGap` above the toolbar's glass. The bar
        // lifts its own column off that line, onto the media layout's like
        // and repost bubbles (`SnapActionColumn`).
        let rest = host.composeBar.bottomAnchor.constraint(
            equalTo: host.view.bottomAnchor, constant: -(max(0, bottomInset) + composerRestingGap)
        )
        composeBottomEngaged = [rest]
        rest.isActive = true
    }

    /// ⚠️ A TEXT PAGE'S ROWS END OVER THE TOOLBAR'S ZONE FROM THE FIRST
    /// FRAME (#2844): the page mounts before the stack's toolbar is up over
    /// it, and the safe area grows only once it is. Without that floor, the
    /// first room was the home indicator's and Popular was cut to it.
    ///
    /// ⚠️ THE FEED'S HOME INDICATOR WHILE THE PAGE IS OFF ANY WINDOW (#2855):
    /// a page staged ahead is laid out before it is mounted, and its rows
    /// must end where they will once it is.
    private func toolbarFloor(_ bottomInset: CGFloat) -> CGFloat {
        guard let page = host.feedPage else { return bottomInset }
        let indicator = host.view.window?.safeAreaInsets.bottom ?? page.homeIndicator()
        return Self.textPageFloor(bottomInset: bottomInset, indicator: indicator)
    }

    /// A text page's floor in its feed: over the toolbar's zone.
    static func textPageFloor(bottomInset: CGFloat, indicator: CGFloat) -> CGFloat {
        max(bottomInset, indicator + SnapToolbarZone.height)
    }

    /// A text page's stream bottom inset in its feed: its floor and the
    /// breath above the toolbar (`engagedFooterClearance`) — what its
    /// stand-in caps the post against (#2855).
    static func textPageStreamBottom(bottomInset: CGFloat, indicator: CGFloat) -> CGFloat {
        textPageFloor(bottomInset: max(0, bottomInset), indicator: indicator) + composerTopBreath - Spacing.lg
    }

    /// How far the keyboard lifts the composer's input row above where it
    /// rests: the room a short stream gives up, so it rises with the row
    /// rather than going behind the keys (#1799). The keyboard never touches
    /// the stream's insets (`currentEmptyPageFit`). None on a text page: its
    /// quick composer covers the page (#2844).
    var keyboardLift: CGFloat {
        guard composerTracksKeyboard, !host.composeBar.isHidden, let covered = host.keyboardHeightFromBottom,
              let engaged = engagedStreamInsets else { return 0 }
        let category = host.traitCollection.preferredContentSizeCategory
        let restingBottomInset = engaged.bottom - engagedFooterClearance
        let restingTop = host.view.bounds.height - restingBottomInset - composerRestingGap
            - restingComposerHeight(for: category)
        let risenTop = host.view.bounds.height - covered - Spacing.sm - CommentsInputBar.restingInputRowHeight(for: category)
        return max(0, restingTop - risenTop)
    }

    /// Whether the composer's input row is allowed to be lifted by the
    /// KEYBOARD (`CommentsInputBar.tracksKeyboard`).
    ///
    /// ⚠️ THE CEILING IS ANCHORED TO THE SCREEN, and a page that is only
    /// partly on it hangs below. `keyboardLayoutGuide` is a window-space guide:
    /// with no keyboard up its top sits at the bottom of the SCREEN, and the
    /// constraint is required — so a panel whose own view extends past the
    /// bottom (a page scrolling in, whose cell is still half below) has its
    /// composer pinned to the screen's edge instead of travelling with the
    /// page. Two composers are then visible at once: the page's, moving, and
    /// this one, stuck. Reported exactly that way.
    ///
    /// Only the page a viewer can actually type on needs it, so it is granted
    /// rather than assumed — off while a panel is standing in for a page that
    /// is arriving, on when that page becomes the one being read.
    func setComposerTracksKeyboard(_ tracks: Bool) {
        composerTracksKeyboard = tracks
        host.composeBar.tracksKeyboard = tracks
    }

    private(set) var composerTracksKeyboard = true

    /// The soft edge shows in the engaged context (`setEngagedInsets`) under
    /// a composer that is on stage — never under one an unavailable post took
    /// away (#1404) — and at a text page's foot (`pagePocket`).
    func updateBottomEdge() {
        let onStage = host.feedPage != nil || !composerOffstage
        host.bottomEdge.setShown(host.showsPostActions && engagedStreamInsets != nil && onStage)
    }

    /// The engaged context's own insets, kept so the settled geometry can be
    /// computed before the transition has produced it. Nil until engaged.
    private(set) var engagedStreamInsets: (top: CGFloat, bottom: CGFloat)?

    /// The empty stream's section insets, mirroring the layout
    /// (`collectionView`): no top inset — the stream leads with its caption
    /// row, even while a draft has none yet — and `Spacing.lg` at the bottom.
    var streamSectionVerticalInsets: CGFloat { Spacing.lg }
}

extension PostDetailViewController: PostDetailEngagedLayoutHost {}

extension PostDetailViewController {
    /// The composer's height at rest for `category` (`PostDetailEngagedLayout`).
    func restingComposerHeight(for category: UIContentSizeCategory) -> CGFloat {
        engagedLayout.restingComposerHeight(for: category)
    }
}
