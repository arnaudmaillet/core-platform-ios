import CoreModels
import DesignSystem
import ThreadKit
import UIKit

/// What a text page's toolbar asks of its screen (#2844): the panel the
/// page shows, and the navigation controller whose toolbar it is.
@MainActor
protocol SnapTextPageToolbarHost: UIViewController {
    /// The resting panel showing `id`: the engagement's, or the preview's
    /// while the page scrolls in.
    func textPagePanel(for id: PostID) -> PostDetailViewController?
    /// The toolbar a page standing in shows: the panel's, as near as the
    /// stand-in knows it (#2855).
    func standInToolbarState(for id: PostID) -> TextPageToolbarState?
    /// The run of items changed — the jump came or went (#3020): the bar is
    /// handed the new run, animated, so UIKit morphs it (R3).
    func textPageToolbarRunChanged()
}

/// A text page's toolbar (#2844, the owner 2026-12-11), in place of its
/// composer bar — the sound sheet's and someone's profile's layout:
///
/// ```
///   [↑↓]  [═══ 41 more comments ═══]  [💬]      the list unlocked and scrolling
///   [══════ 41 more comments ══════]  [💬]      otherwise: an opening, a fit
/// ```
///
/// - **↑↓**, a native icon: to either end of what is loaded — in the bar
///   only when it can be used (#3020, the owner 2026-12-18, reversing
///   #2844's greyed jump): the list unlocked and taller than its room
///   (`TextPageToolbarState`). It comes and goes through UIKit's morph: the
///   same instances, the run handed over animated only when it changes
///   (R3), never while the centre's loader runs, and scrolling never moves
///   it.
/// - **The centre**, the bar's stretched item (`BarItems.stretched`), plain
///   — navigation, not a commitment: the next comments in the same list; the
///   bar's loader while a page it waits for is on its way (#1775).
/// - **💬**, a native icon, the comment glyph (`AppSymbol.comment`, the
///   post's action row's, `PostActionSymbol.comments`) — never the private
///   messages' `core.message`: a tap opens the quick composer, a hold
///   records a voice comment (`PostDetailTextPage`).
/// - **No soft edge of its own**: the list runs on under it into the page's
///   own edge, which slides with the page (`PostDetailEngagedLayout.pagePocket`).
///   An edge drawn by this screen-fixed bar stayed put while the pages slid.
///
/// ⚠️ THE BAR CONTRACT (`dev/BAR_CONTRACT.md`): each item in its own bubble,
/// kept by identifier and dressed in place (#2331, `BarItemStore`); the bar
/// draws every bubble, no glass of ours. The screen's toolbar composer hands
/// the run over (`SnapToolbarComposer.footerToolbarItems`), only when it
/// changed.
///
/// ⚠️ A NATIVE ITEM HAS NO HOLD OF ITS OWN: the 💬's hold is a long press on
/// the stack's toolbar that only begins over the 💬's bubble — found by the
/// item's identifier, which UIKit puts on the view it draws the item in, or
/// else by its place, the bar's trailing bubble. It recognises only while
/// this screen's text page owns the bar, and leaves the shared toolbar with
/// it (`attachHold`, `detachHold`).
@MainActor
final class SnapTextPageToolbar: NSObject {
    /// The items' identifiers, by function (R2).
    enum ID {
        static let jump = "feed.textPage.jump"
        static let more = "feed.textPage.more"
        static let comment = "feed.textPage.comment"
    }

    private unowned let host: any SnapTextPageToolbarHost
    private let store = BarItemStore()
    /// The text page the items act on.
    private(set) var postID: PostID?
    /// The arrow's glyph as last drawn.
    private var drawnArrow: TextPageToolbarState.Arrow?
    /// Whether the jump is in the run now (#3020).
    private(set) var showsJump = false

    init(host: any SnapTextPageToolbarHost) {
        self.host = host
        super.init()
    }

    // MARK: - The items

    /// The items for `id`'s page, dressed for its panel as it stands: the
    /// same instances on every call (R3).
    func items(for id: PostID) -> [UIBarButtonItem] {
        let arriving = postID != id
        postID = id
        let state = host.textPagePanel(for: id)?.stream.toolbarState ?? host.standInToolbarState(for: id) ?? .resting
        // The jump when it can be used (#3020); while the centre's loader
        // runs nothing moves yet — it comes once what the tap loads is in.
        if arriving || !state.moreBusy { showsJump = Self.showsJump(state) }
        let jump = store.item(ID.jump) {
            BarItems.icon(id: ID.jump, image: nil, label: "") { [weak self] in self?.panel?.textPage.jump() }
        } update: { [weak self] item in
            self?.dressJump(item, state)
        }
        let more = store.item(ID.more) {
            let made = BarItems.stretched(id: ID.more, title: state.moreTitle) { [weak self] in
                self?.panel?.textPage.loadMore()
            }
            made.label.accessibilityIdentifier = ID.more
            return made.item
        } update: { item in
            Self.dressMore(item, state)
        }
        let comment = store.item(ID.comment) {
            let glyph = AppSymbol.comment.image()
            let item = BarItems.icon(id: ID.comment, image: glyph, label: "Comment") { [weak self] in
                self?.panel?.textPage.openComposer()
            }
            item.accessibilityIdentifier = ID.comment
            item.accessibilityHint = "Hold to record a voice comment."
            return item
        }
        let run = [more, store.separator(before: ID.comment), comment]
        return showsJump ? [jump, store.separator(before: ID.more)] + run : run
    }

    /// Whether the jump is in the bar for `state` (#3020): exactly when it
    /// can be used — the list unlocked and taller than its room. Pure, for
    /// tests.
    static func showsJump(_ state: TextPageToolbarState) -> Bool { state.arrowEnabled }

    /// `id`'s panel said its toolbar changed: the items dressed in place,
    /// when they are its; the run handed over again when the jump came or
    /// went (#3020).
    func refresh(for id: PostID) {
        guard id == postID else { return }
        let shown = showsJump
        _ = items(for: id)
        if showsJump != shown { host.textPageToolbarRunChanged() }
    }

    /// The bar left the text page.
    func leave() {
        postID = nil
    }

    private var panel: PostDetailViewController? {
        postID.flatMap { host.textPagePanel(for: $0) }
    }

    private func dressJump(_ item: UIBarButtonItem, _ state: TextPageToolbarState) {
        if drawnArrow != state.arrow || item.image == nil {
            drawnArrow = state.arrow
            item.image = (state.arrow == .down ? AppSymbol.chevronDown : AppSymbol.chevronUp).image()
        }
        item.accessibilityLabel = state.arrow == .down ? "Go to the end" : "Back to the top"
        if item.isEnabled != state.arrowEnabled { item.isEnabled = state.arrowEnabled }
    }

    private static func dressMore(_ item: UIBarButtonItem, _ state: TextPageToolbarState) {
        BarItems.update(stretched: item, title: state.moreTitle, busy: state.moreBusy)
        (item.customView as? StretchedBarLabel)?.isEnabled = state.moreEnabled
    }

    // MARK: - 💬 held

    /// The hold over the 💬's bubble, on the stack's toolbar while a text
    /// page owns it.
    private lazy var hold: ToolbarHold = {
        let hold = ToolbarHold(target: nil, action: nil)
        hold.minimumPressDuration = 0.3
        hold.delegate = self
        hold.onChange = { [weak self] recognizer in self?.held(recognizer) }
        return hold
    }()
    private var holdStart: CGPoint = .zero

    /// On the stack's toolbar, while the text page owns it.
    func attachHold() {
        guard let toolbar = host.navigationController?.toolbar, hold.view !== toolbar else { return }
        hold.view?.removeGestureRecognizer(hold)
        toolbar.addGestureRecognizer(hold)
    }

    /// Off the shared toolbar: the text page left it, or the screen did.
    func detachHold() {
        hold.view?.removeGestureRecognizer(hold)
    }

    private func held(_ recognizer: UILongPressGestureRecognizer) {
        guard let textPage = panel?.textPage else { return }
        let point = recognizer.location(in: nil)
        let rightToLeft = recognizer.view?.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let leading = rightToLeft ? point.x - holdStart.x : holdStart.x - point.x
        switch recognizer.state {
        case .began:
            holdStart = point
            textPage.holdVoice(.began)
        case .changed:
            textPage.holdVoice(.moved(leading: leading, up: holdStart.y - point.y))
        case .ended:
            textPage.holdVoice(.ended(leading: leading))
        default:
            textPage.holdVoice(.cancelled)
        }
    }

    /// Whether `x`, across a bar `width` wide, lands on its trailing bubble:
    /// the bubble's side and the bar's margin from the trailing edge. Pure,
    /// for tests.
    static func isOnTrailingBubble(x: CGFloat, width: CGFloat, margin: CGFloat, rightToLeft: Bool) -> Bool {
        let reach = BarItems.bubbleHeight + margin
        return rightToLeft ? x <= reach : x >= width - reach
    }
}

extension SnapTextPageToolbar: UIGestureRecognizerDelegate {
    /// Only a touch on the 💬, while this screen's text page owns the bar.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard postID != nil, let toolbar = recognizer.view,
              host.navigationController?.topViewController === host else { return false }
        let onItem = touch.view.map { hit in
            sequence(first: hit, next: { $0.superview }).contains { $0.accessibilityIdentifier == ID.comment }
        } ?? false
        if onItem { return true }
        return Self.isOnTrailingBubble(
            x: touch.location(in: toolbar).x, width: toolbar.bounds.width,
            margin: toolbar.directionalLayoutMargins.trailing,
            rightToLeft: toolbar.effectiveUserInterfaceLayoutDirection == .rightToLeft
        )
    }

    /// The bar's own press on the item runs beside the hold, which cancels
    /// it once it begins.
    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

/// A long press that is its own target: left on a shared toolbar after its
/// owner has gone, it calls no one.
private final class ToolbarHold: UILongPressGestureRecognizer {
    var onChange: ((UILongPressGestureRecognizer) -> Void)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        addTarget(self, action: #selector(changed))
    }

    @objc private func changed() {
        onChange?(self)
    }
}
