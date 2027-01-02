import CoreModels
import CoreNavigation
import DesignSystem
import ThreadKit
import UIKit

/// What the page's toolbar asks of its screen (#2844, #3090): a text page's
/// panel, and a media page's count and doors.
@MainActor
protocol SnapPageToolbarHost: UIViewController {
    /// The resting panel showing `id`: the engagement's, or the preview's
    /// while the page scrolls in.
    func textPagePanel(for id: PostID) -> PostDetailViewController?
    /// The toolbar a page standing in shows: the panel's, as near as the
    /// stand-in knows it (#2855).
    func standInToolbarState(for id: PostID) -> TextPageToolbarState?
    /// The post's comments, as the page knows them.
    func commentCount(for id: PostID) -> Int
    /// Whether the source takes a voice comment.
    var takesVoiceComments: Bool { get }
    /// Posts no one may act on (#1409).
    var unavailablePostIDs: Set<PostID> { get }
    /// A media page's quick composer, out of the bar's `field`.
    func composeComment(on id: PostID, from field: UIView)
    /// The bar's `field` held over a media page.
    func holdVoiceComment(_ event: CommentsInputBar.VoiceHoldEvent, on id: PostID, field: UIView)
    /// A media page's comments sheet.
    func openCommentsSheet(for id: PostID)
    /// The run of items changed — the jump or the read item came or went
    /// (#3020): the bar is handed the new run, animated, so UIKit morphs it
    /// (R3).
    func pageToolbarRunChanged()
}

/// The full-screen page's toolbar, for a text page and a media page alike
/// (#3090, the owner 2026-12-22): one item per function, in the same place
/// on both.
///
/// ```
///   text page    [↑↓]  [ Add a comment…            ]  [💬→ 12]
///   media page         [ Add a comment…            ]  [💬→ 27]
/// ```
///
/// - **WRITE**, the bar's stretched item, a field (`BarItems.field`): a tap
///   opens the quick composer out of it, a hold records a voice comment.
/// - **READ**, trailing: the open-comments glyph and how many comments a tap
///   shows. On a media page all of them, in the sheet (the glyph alone at 0);
///   on a text page those not shown yet, loaded into the list, the bar's
///   loader in the glyph's place meanwhile (#1775). With none left there, it
///   leaves the bar and the field takes its width.
/// - **MOVE**, ↑↓, a text page's alone, leading: to either end of what is
///   loaded, in the bar only when it can be used (#3020).
///
/// ⚠️ THE SAME INSTANCES ON EVERY PAGE (`dev/BAR_CONTRACT.md`, #2331): each
/// item in its own bubble, kept by identifier and dressed in place; between
/// two pages only the count, the targets and the bar's look change. One
/// exception, the count of another post that reads differently (#3263, the
/// owner 2027-01-01): the read item is made again under its identifier, and
/// UIKit blurs the old count into the new one while the field follows. The
/// screen's toolbar composer hands the run over (`SnapToolbarComposer`), only
/// when it changed. Nothing comes or goes while the read item's loader runs,
/// and scrolling never moves the bar.
///
/// - **No soft edge of its own**: a text page's list runs on under it into
///   the page's own edge, which slides with the page
///   (`PostDetailEngagedLayout.pagePocket`); a media page's picture into its
///   blurred mirror (`SnapBarGround`).
@MainActor
final class SnapPageToolbar: NSObject {
    /// The items' identifiers, by function (R2).
    enum ID {
        static let jump = "feed.bar.jump"
        static let write = "feed.bar.write"
        static let read = "feed.bar.read"
    }

    /// The page the bar stands under. No `id` before the screen knows its
    /// post: the bar is up from the first frame, its items without a target.
    struct Page: Equatable {
        var id: PostID?
        var isText: Bool
    }

    static let placeholder = "Add a comment…"
    /// What a guest reads there instead (the owner, 2026-12-26): their tap
    /// opens the sign-up sheet.
    static let guestPlaceholder = "Sign up to comment"

    private unowned let host: any SnapPageToolbarHost
    private let store = BarItemStore()
    /// The page the items act on.
    private(set) var page: Page?
    /// The arrow's glyph as last drawn.
    private var drawnArrow: TextPageToolbarState.Arrow?
    /// Whether the jump is in the run now (#3020).
    private(set) var showsJump = false
    /// Whether the read item is in the run now.
    private(set) var showsRead = false
    /// The read item as last dressed, and which one it is (#3263).
    private var drawnRead: (face: ReadFace, variant: Int)?

    init(host: any SnapPageToolbarHost) {
        self.host = host
        super.init()
    }

    // MARK: - The items

    /// The items for `page`, dressed for it as it stands: the same instances
    /// on every call (R3).
    func items(for page: Page) -> [UIBarButtonItem] {
        let arriving = self.page != page
        // The bar's first page, once known, is no other post.
        let isAnotherPost = self.page?.id != nil && self.page?.id != page.id
        let hadRead = showsRead
        if arriving { awaitedWrite = nil }
        let state = page.isText ? textState(of: page) : .resting
        self.page = page
        // While the read item's loader runs nothing moves yet: the jump comes,
        // and the item may go, once what the tap loads is in.
        if arriving || !state.moreBusy { showsJump = page.isText && Self.showsJump(state) }
        showsRead = !page.isText || state.showsMore
        let available = page.id.map { !host.unavailablePostIDs.contains($0) } ?? true
        let write = store.item(ID.write, make: makeWrite) { [fieldInk] item in
            let field = item.customView as? StretchedBarLabel
            field?.isEnabled = available
            field?.ink = fieldInk
            field.map(dressWords)
        }
        var run = [write]
        if showsJump {
            let jump = store.item(ID.jump) {
                BarItems.icon(id: ID.jump, image: nil, label: "") { [weak self] in self?.panel?.textPage.jump() }
            } update: { [weak self] item in
                self?.dressJump(item, state)
            }
            run = [jump, store.separator(before: ID.write)] + run
        }
        let count = page.isText ? state.moreCount : page.id.map { Int64(host.commentCount(for: $0)) }
        let face = ReadFace(
            count: count, name: page.isText ? "More comments" : "Comments", isBusy: page.isText && state.moreBusy,
            isEnabled: available && (!page.isText || state.showsMore)
        )
        // Another post whose count reads differently: another item, so the bar
        // turns one into the other. The one that leaves keeps its words.
        let morphs = isAnotherPost && hadRead && showsRead && drawnRead.map { $0.face.words != face.words } == true
        let variant = (drawnRead?.variant ?? 0) + (morphs ? 1 : 0)
        drawnRead = (face, variant)
        let read = store.item(ID.read, variant: variant, make: makeRead) { item in
            (item.customView as? StretchedBarLabel).map(face.dress)
        }
        // A voice take borrows its place too (#3170).
        (write.customView as? StretchedBarLabel)?.neighbour = showsRead ? read.customView as? StretchedBarLabel : nil
        return showsRead ? run + [store.separator(before: ID.read), read] : run
    }

    /// Whether the jump is in the bar for `state` (#3020): exactly when it
    /// can be used — the list unlocked and taller than its room. Pure, for
    /// tests.
    static func showsJump(_ state: TextPageToolbarState) -> Bool { state.arrowEnabled }

    /// A text page's stream as its panel says it; until the panel has its
    /// comments, as its stand-in does, or as the bar last showed the page.
    private func textState(of page: Page) -> TextPageToolbarState {
        guard let id = page.id else { return .resting }
        if let told = host.textPagePanel(for: id)?.stream.toolbarState, told != .resting {
            drawnState = (id, told)
            return told
        }
        if let standIn = host.standInToolbarState(for: id) {
            drawnState = (id, standIn)
            return standIn
        }
        guard let drawnState, drawnState.id == id else { return .resting }
        return drawnState.state
    }

    /// The last text page's stream the bar was dressed for.
    private var drawnState: (id: PostID, state: TextPageToolbarState)?

    /// `id`'s comments changed: the items dressed in place, when they are
    /// its; the run handed over again when an item came or went (#3020).
    func refresh(for id: PostID) {
        guard let page, page.id == id else { return }
        let shown = (showsJump, showsRead)
        _ = items(for: page)
        if (showsJump, showsRead) != shown { host.pageToolbarRunChanged() }
        if awaitedWrite == id, panel != nil { write() }
    }

    private var panel: PostDetailViewController? {
        guard let page, page.isText else { return nil }
        return page.id.flatMap { host.textPagePanel(for: $0) }
    }

    // MARK: - Write

    private func makeWrite() -> UIBarButtonItem {
        let made = BarItems.field(id: ID.write, placeholder: Self.placeholder, on: ground) { [weak self] in
            self?.write()
        }
        made.label.accessibilityIdentifier = ID.write
        made.label.drawnScale = SnapReaderBar.fit
        made.label.onJoinedWindow = { [weak self] in self?.viewerDidChange() }
        made.label.addGestureRecognizer(hold)
        return made.item
    }

    /// The field's words, and VoiceOver's, for whoever reads the page.
    private func dressWords(_ field: StretchedBarLabel) {
        let isGuest = MemberGates.isGuest(host)
        let title = isGuest ? Self.guestPlaceholder : Self.placeholder
        if field.title != title { field.title = title }
        field.accessibilityLabel = isGuest ? Self.guestPlaceholder : "Add a comment"
        field.accessibilityHint = !isGuest && host.takesVoiceComments ? "Hold to record a voice comment." : nil
    }

    /// Someone signed in or out, or the bar is on screen and the shell's
    /// member gate can be asked: the field's words, in place.
    func viewerDidChange() { (field as? StretchedBarLabel).map(dressWords) }

    /// The bar's field, once made: what the composer grows out of.
    private var field: UIView? { hold.view }

    /// What the bar's look was last lent for; nil before the first.
    private var lentGround: PlaceholderInk.Ground?
    /// What the field's placeholder stands on.
    private var ground: PlaceholderInk.Ground { lentGround ?? (page?.isText == false ? .media : .page) }
    private var fieldInk: UIColor { PlaceholderInk.color(on: ground) }

    /// The bar's look turned for a page on `ground`: the field's placeholder
    /// takes that ground's ink (#3136).
    ///
    /// ⚠️ WITH THE GLASS, NEVER WITH THE PAGE. The items are handed the next
    /// page as it passes the middle of the screen, the bar's look at the
    /// settle (`SnapChromeThemeLender`): an ink read from the page would turn
    /// under the finger, then again as the glass does.
    func stand(on ground: PlaceholderInk.Ground) {
        guard ground != lentGround else { return }
        lentGround = ground
        (field as? StretchedBarLabel)?.ink = fieldInk
    }

    /// ⚠️ A TAP ON A PAGE STILL STANDING IN IS NOT LOST: the stand-in looks
    /// like the page, whose composer is its panel's; the tap is kept, and
    /// opens it as the panel mounts (`refresh`) — unless the page is left.
    private(set) var awaitedWrite: PostID?

    private func write() {
        guard let page, let id = page.id, let field else { return }
        if page.isText {
            awaitedWrite = panel == nil ? id : nil
            panel?.textPage.openComposer(from: field)
        } else {
            host.composeComment(on: id, from: field)
        }
    }

    // MARK: - Read

    private func makeRead() -> UIBarButtonItem {
        let made = BarItems.labeled(id: ID.read, title: "", image: AppSymbol.commentOpen.image()) { [weak self] in
            self?.read()
        }
        made.label.accessibilityIdentifier = ID.read
        made.label.drawnScale = SnapReaderBar.fit
        made.label.animate(.openComments)
        return made.item
    }

    private func read() {
        guard let page, let id = page.id else { return }
        if page.isText {
            panel?.textPage.loadMore()
        } else {
            host.openCommentsSheet(for: id)
        }
    }

    /// What the read item says.
    private struct ReadFace {
        let count: Int64?
        let name: String
        let isBusy: Bool
        let isEnabled: Bool

        /// The compact count, none at 0 or while unknown.
        var words: String? { count.flatMap { $0 > 0 ? CountFormatter.compactString(for: $0) : nil } }

        /// The item's words, VoiceOver reading the count as `name`'s value.
        @MainActor func dress(_ label: StretchedBarLabel) {
            label.title = words ?? ""
            label.isBusy = isBusy
            label.isEnabled = isEnabled
            label.accessibilityLabel = name
            label.accessibilityValue = words.map { count == 1 ? "\($0) comment" : "\($0) comments" }
        }
    }

    // MARK: - Move

    private func dressJump(_ item: UIBarButtonItem, _ state: TextPageToolbarState) {
        if drawnArrow != state.arrow || item.image == nil {
            drawnArrow = state.arrow
            item.image = BarItems.glyph((state.arrow == .down ? AppSymbol.chevronDown : AppSymbol.chevronUp).image())
        }
        item.accessibilityLabel = state.arrow == .down ? "Go to the end" : "Back to the top"
        if item.isEnabled != state.arrowEnabled { item.isEnabled = state.arrowEnabled }
    }

    // MARK: - The field held

    /// The field's hold (#2844's, on the field since #3090): a voice comment
    /// on the page in front, the finger's travel the composer's hold.
    private lazy var hold: UILongPressGestureRecognizer = {
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.3
        return hold
    }()
    private var holdStart: CGPoint = .zero
    /// The page the hold began on.
    private var heldPage: Page?

    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        let point = recognizer.location(in: nil)
        let rightToLeft = recognizer.view?.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let leading = rightToLeft ? point.x - holdStart.x : holdStart.x - point.x
        switch recognizer.state {
        case .began:
            holdStart = point
            heldPage = page
            relay(.began)
        case .changed:
            relay(.moved(leading: leading, up: holdStart.y - point.y))
        case .ended:
            relay(.ended(leading: leading))
        default:
            relay(.cancelled)
        }
    }

    private func relay(_ event: CommentsInputBar.VoiceHoldEvent) {
        guard let field, let page = heldPage, let id = page.id,
              !host.unavailablePostIDs.contains(id) else { return }
        if page.isText {
            host.textPagePanel(for: id)?.textPage.holdVoice(event, on: field)
        } else {
            host.holdVoiceComment(event, on: id, field: field)
        }
    }

    #if DEBUG
    /// The hold's events, as the recogniser sends them. Tests, the QA hooks.
    func debugHold(_ event: CommentsInputBar.VoiceHoldEvent) {
        if event == .began { heldPage = page }
        relay(event)
    }
    /// The field's tap, as the recogniser delivers it. Tests, the QA hooks.
    func debugWrite() { write() }
    /// The read item's tap. Tests.
    func debugRead() { read() }
    /// The field and its hold. Tests.
    var debugField: StretchedBarLabel? { field as? StretchedBarLabel }
    var debugHoldGesture: UILongPressGestureRecognizer { hold }
    #endif
}
