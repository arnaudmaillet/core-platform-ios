import CoreModels
import CoreNavigation
import DesignSystem
import PostGrid
import PostSurfaces
import ThreadKit
import UIKit

/// A text page's resting panel, built ahead and mounted (#2855, the owner
/// 2026-12-11: a tap or a swipe never waits on layout).
///
/// - **Built off the gesture**: the warm planner names the pages either side
///   at each settle (`stageRestingPanels`); `SnapRestingPanelStaging` builds
///   them over the quiet turns after it — made, loaded, joined to the feed,
///   laid out at the size they mount at and arrived.
/// - **Mounted as a re-parent**: what depends only on the post and the
///   page's size is done; the mount moves the view into its cell, and
///   applies the insets again only when the screen's geometry changed.
/// - **Stood in for**: a page reached before its panel was built shows its
///   stand-in (`RestingCommentsPlaceholderView`), and the panel replaces it
///   on the next quiet turns. The swipe never waits.
///
/// ⚠️ THE OPENING TOO (#2855, part 6): the first page a feed shows is laid
/// out by the push or the flight that brings it — inside the tap's turn —
/// and stands in like any other page. Its panel is built once the push or
/// the flight has landed (the staging waits for both), on the stand-in's
/// pixels.
extension SnapCommentsCoordinator {
    // MARK: - Staging

    /// The panels of `ids` staged over the quiet turns after this one — the
    /// settle's ±1 — and what left `window` let go. Builds nothing here.
    func stageRestingPanels(_ ids: [PostID], window: Set<PostID>) {
        restingStaging.keep(only: window)
        sweepParking()
        restingStaging.want(ids.filter { wantsRestingPanel($0) || restingPanelNeedsArrival($0) })
    }

    /// The loading page (`presentLoadingPage`), built on the first quiet
    /// turn after this one — a plain push's has landed by then.
    func presentLoadingPageWhenQuiet() {
        restingStaging.whenQuiet { [weak self] in self?.presentLoadingPage() }
    }

    /// The push or the flight that brought the feed has landed: the pages
    /// standing in are built first, from the next quiet turn.
    func landRestingStandIns() {
        restingStaging.want(Array(restingStaging.standIns.keys), urgent: true)
    }

    /// Whether `id`'s panel is anywhere: built ahead, a preview, or engaged.
    func hasRestingPanel(_ id: PostID) -> Bool {
        restingWarm.contains(id) || previewRestingID == id || commentsEngagedID == id
    }

    /// Whether `id`'s page shows its stand-in, and no panel.
    func isStoodIn(_ id: PostID?) -> Bool {
        guard let id else { return false }
        return restingStaging.standIns[id] != nil
    }

    // MARK: - Stand-ins

    /// The stand-in on `cell` for page `id`, and its panel staged first.
    func standIn(for id: PostID, on cell: SnapFeedCell) {
        defer { restingStaging.want([id], urgent: true) }
        // Already standing on this cell — unless a reuse cleared it.
        if let shown = restingStaging.standIns[id], shown.cell === cell,
           shown.placeholder.isDescendant(of: cell) { return }
        if let previous = restingStaging.takeStandIn(for: id), let previousCell = previous.cell {
            previousCell.commentsEngagement.removeRestingPlaceholder(previous.placeholder, animated: false)
        }
        takeStandIn(on: cell)
        guard let model = host.modelsByID[id] else { return }
        let placeholder = restingPlaceholder(for: id, model: model)
        cell.commentsEngagement.installRestingPlaceholder(placeholder)
        restingStaging.setStandIn(.init(cell: cell, placeholder: placeholder), for: id)
    }

    /// Takes down the stand-in `cell` shows, at once: the comments it drew
    /// as rows, nil when it had none.
    @discardableResult
    func takeStandIn(on cell: SnapFeedCell) -> Set<String>? {
        guard let shown = restingStaging.standIn(on: cell) else { return nil }
        restingStaging.takeStandIn(for: shown.id)
        cell.commentsEngagement.removeRestingPlaceholder(shown.standIn.placeholder, animated: false)
        return shown.standIn.placeholder.drawnCommentIDs
    }

    /// The stand-in `cell` shows, out of the staging's books but left on
    /// screen (`linger`): the comments it drew as rows.
    func takeStandInBooks(on cell: SnapFeedCell) -> Set<String>? {
        guard let shown = restingStaging.standIn(on: cell) else { return nil }
        restingStaging.takeStandIn(for: shown.id)
        return shown.standIn.placeholder.drawnCommentIDs
    }

    /// Whether `content`'s stream has drawn its comments (or its empty or
    /// failed row): anything but its own bones.
    static func panelHasRows(_ content: UIViewController) -> Bool {
        guard let detail = content as? PostDetailViewController, detail.isViewLoaded else { return true }
        return detail.stream.commentsLoaded
    }

    /// ⚠️ BONES NEVER REPLACE BONES (#2855, the owner's device check
    /// 2026-12-12): a panel mounted before its comments land shows its own
    /// bones, which fade in — the map open's stand-in blinked. The stand-in
    /// stays over the panel until the panel's first rows land, then fades
    /// out as every skeleton leaves (`fadeOutSkeleton`) while the rows rise:
    /// the panel's arrival over bones, once. Gone at once, it left the page
    /// blank for the rows' lead (measured: 3 frames).
    func linger(_ placeholder: UIView, over content: UIViewController) {
        guard let detail = content as? PostDetailViewController else { return placeholder.removeFromSuperview() }
        placeholder.superview?.bringSubviewToFront(placeholder)
        detail.textPage.onStreamApplied = { [weak detail, weak placeholder] in
            guard let detail, Self.panelHasRows(detail) else { return }
            detail.textPage.onStreamApplied = nil
            placeholder?.fadeOutSkeleton(removing: true)
        }
        // Rows that landed during the mount itself told no one.
        detail.textPage.onStreamApplied?()
    }

    /// A page change committed to `index` before its settle (a text page's
    /// drive): the pager's lock is that page's already, as the settle will
    /// make it (`followSettledPage`).
    func lockFollowsPage(at index: Int) {
        guard host.orderedIDs.indices.contains(index) else { return }
        let id = host.orderedIDs[index]
        host.pagerScrollLock.followSettledPage(isText: host.isTextPage(id) && !isStoodIn(id))
    }

    /// `cell` left the screen: its stand-in goes with it, and the cell is
    /// bare again for the next post it shows.
    func dropStandIn(on cell: SnapFeedCell) {
        guard takeStandIn(on: cell) != nil, !cell.commentsEngagement.isCommentsEngaged else { return }
        cell.commentsEngagement.clearComments()
    }

    /// ⚠️ THE BAR IS THE PAGE'S FROM ITS SETTLE, STAND-IN OR NOT (the owner's
    /// device, 2026-12-12): the Popular | Recent sort and the bell came in at
    /// the swap, on the bar's fade, over a page that had not changed. A
    /// settled page that stands in wears the engaged chrome a panel would —
    /// the sort UNBOUND, on Popular, offered when the panel will offer it —
    /// so the panel's lock finds the same items and changes nothing. The
    /// chrome is the bar's own (native chrome is UIKit's): drawing a copy in
    /// the stand-in would sit under the bar's glass, not in it.
    func followStandInChrome(activeID: PostID?) {
        if let activeID, isStoodIn(activeID), commentsEngagedID == nil {
            guard restingStaging.chromeWornFor != activeID else { return }
            restingStaging.chromeWornFor = activeID
            let count = host.modelsByID[activeID].flatMap { standInCommentCount(for: activeID, model: $0) } ?? 0
            host.wearStandInChrome(sortAvailable: CommentSortPolicy.isAvailable(commentCount: Int(count)))
            // …and its toolbar's read item the panel's (`standInToolbarState`).
            host.followTextPageToolbar(of: nil, for: activeID)
        } else if restingStaging.chromeWornFor != nil {
            restingStaging.chromeWornFor = nil
            // Left for a page that is not a text page's engagement: rest.
            if commentsEngagedID == nil { host.setEngagedChrome(false, hasMedia: true, animated: true) }
        }
    }

    /// The toolbar's read item for a page standing in: the rule the panel's
    /// stream follows (`TextPageToolbarRule.more`), on the comments the panel
    /// will show of the stand-in's (`shownCommentCount`: counted another way,
    /// 9 to read became 12 at the swap, on the owner's iPhone, 2026-12-26) and
    /// a comment per bone, each the panel's to come; and the count the panel
    /// will know.
    func standInToolbarState(for id: PostID) -> TextPageToolbarState? {
        guard let standIn = restingStaging.standIns[id], let model = host.modelsByID[id] else { return nil }
        let shown = standIn.placeholder.shownCommentCount + standIn.placeholder.boneRowCount
        let held = Int64(host.viewModel.heldTopComments(for: id).count)
        let total = max(standInCommentCount(for: id, model: model) ?? 0, held)
        let more = TextPageToolbarRule.more(total: total, shown: shown, hasMore: Int64(shown) < total)
        var state = TextPageToolbarState.resting
        state.moreCount = more.count
        state.moreEnabled = more.enabled
        return state
    }

    /// The page whose stand-in wears the bar's chrome now.
    var standInChromeID: PostID? { restingStaging.chromeWornFor }

    /// What stands in for page `id`'s panel: its card and its comments as
    /// the panel will open on them — Popular's held screenful (#2855), or
    /// the first page held when the page opens on Recent; bones otherwise.
    func restingPlaceholder(for id: PostID, model: FeedItemDisplayModel) -> RestingCommentsPlaceholderView {
        let safeArea = host.view.safeAreaInsets
        let indicator = host.view.window?.safeAreaInsets.bottom ?? 0
        let card = RestingCommentsPlaceholderView.TextCard(
            voice: VoicePosts.areDrawn ? model.voice : nil,
            embed: PostEmbeds.shown(model.embed),
            // Dressed by the page's own binding: the same name, Follow and
            // actions as the panel's card.
            bind: host.captionCard(for: id).bind,
            streamBottom: PostDetailEngagedLayout.textPageStreamBottom(
                bottomInset: safeArea.bottom, indicator: indicator
            ),
            edgeZone: PostDetailEngagedLayout.textPageFloor(bottomInset: safeArea.bottom, indicator: indicator),
            // The card the panel draws once its post is in: its handle, its
            // date, and the post's count (the owner's device, 2026-12-12: the
            // swap changed them).
            post: host.viewModel.peekPost(id).map { GalleryPost(entry: $0) },
            commentCount: standInCommentCount(for: id, model: model),
            shareCount: host.viewModel.visibleShareCount(for: id)
        )
        return RestingCommentsPlaceholderView(
            model: model, imagePipeline: host.imagePipeline, safeAreaTop: safeArea.top,
            heldComments: heldOpening(for: id, model: model), textCard: card
        )
    }

    /// The count the panel's card shows: the post's counter (#3253).
    private func standInCommentCount(for id: PostID, model: FeedItemDisplayModel) -> Int64? {
        host.viewModel.visibleCommentCount(for: id, opener: model.cardMetrics?.comments)
    }

    private func heldOpening(for id: PostID, model: FeedItemDisplayModel) -> [CommentEntry] {
        if let limit = TextPageOpening.screenfulLimit(),
           let page = host.viewModel.commentsProvider?.cachedOpening(for: id, order: .popular, limit: limit) {
            return page.entries
        }
        // Recent's held page only when the page surely opens on Recent: a
        // count under Popular's threshold. Unknown, bones — never rows the
        // panel then replaces with others.
        guard let known = model.cardMetrics?.comments,
              !CommentSortPolicy.isAvailable(commentCount: Int(known)) else { return [] }
        return host.viewModel.heldTopComments(for: id)
    }

    // MARK: - Preparing

    /// The screen's geometry now, which a panel's insets are set against.
    private var mountGeometry: SnapRestingPanelStaging.Geometry {
        SnapRestingPanelStaging.Geometry(
            safeAreaTop: host.view.safeAreaInsets.top, safeAreaBottom: host.view.safeAreaInsets.bottom,
            homeIndicator: host.view.window?.safeAreaInsets.bottom ?? 0
        )
    }

    private func applyInsets(_ geometry: SnapRestingPanelStaging.Geometry, to detail: PostDetailViewController?) {
        detail?.setEngagedInsets(
            top: SnapCommentsLayout.commentsTopInset(topInset: geometry.safeAreaTop),
            bottomInset: geometry.safeAreaBottom
        )
    }

    /// Everything a panel built in its turn still needs before it mounts:
    /// the stages a staged one took on its own turns, in one.
    private func prepareRestingPanel(_ content: UIViewController, for id: PostID) {
        // Dressed before its first layout (#2704).
        host.applyCaptionCard(to: content, for: id)
        seedCount(of: content, for: id)
        loadRestingPanel(content, for: id)
        joinRestingPanel(content, for: id)
        layOutAndArrive(content)
    }

    private func layOutAndArrive(_ content: UIViewController) {
        content.view.layoutIfNeeded()
        // ⚠️ EVERY ARRIVAL LOCKS THE PAGE AT ITS TOP (#2844): a panel built
        // ahead arrives here, once, so its mount has nothing left to redo.
        (content as? PostDetailViewController)?.textPage.arrive()
        restingStaging.update(content) { $0.isAtArrival = true }
    }

    /// ⚠️ A PANEL BUILT AHEAD WAITS IN THE WINDOW, HIDDEN (#2855): moving a
    /// view tree into a window walks all of it — measured as most of a
    /// prebuilt panel's mount, 90–270 ms (Debug, simulator) — so that walk is
    /// paid here, on a quiet turn, and the mount moves it within the window.
    /// Hidden: nothing of it draws, is hit or is read by VoiceOver.
    private func park(_ panel: UIViewController) {
        guard host.view.window != nil else { return }
        let lot = restingStaging.parking ?? makeParking()
        guard panel.view.superview !== lot else { return }
        panel.view.translatesAutoresizingMaskIntoConstraints = true
        panel.view.frame = lot.bounds
        lot.addSubview(panel.view)
    }

    private func makeParking() -> UIView {
        let lot = UIView(frame: host.view.bounds)
        lot.isHidden = true
        lot.isUserInteractionEnabled = false
        lot.accessibilityElementsHidden = true
        lot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.insertSubview(lot, at: 0)
        restingStaging.parking = lot
        return lot
    }

    /// The parked views whose panels left the warm go: the warm holds the
    /// panels, never the lot.
    func sweepParking() {
        guard let lot = restingStaging.parking else { return }
        let kept = restingWarm.values.map(\.view)
        for view in lot.subviews where !kept.contains(where: { $0 === view }) { view.removeFromSuperview() }
    }

    // MARK: - The mount

    /// The panel goes into its cell. A panel built ahead is only re-parented:
    /// its feed, insets, caption, count, layout and arrival are done, and
    /// the insets are applied again only when the screen's geometry moved
    /// since. A panel built in its turn is prepared here first.
    func mountRestingPanel(
        _ content: UIViewController, for id: PostID, on cell: SnapFeedCell, replacingStandIn drawn: Set<String>?
    ) {
        #if DEBUG
        let started = CACurrentMediaTime()
        #endif
        let wasPrepared = restingStaging.prepared(content)?.id == id
        if !wasPrepared { prepareRestingPanel(content, for: id) }
        // Inherited, exactly like the media panel — the cell decides.
        content.overrideUserInterfaceStyle = .unspecified
        host.addChild(content)
        cell.installComments(content.view)
        content.didMove(toParent: host)
        let detail = content as? PostDetailViewController
        let geometry = mountGeometry
        if let prepared = restingStaging.prepared(content), prepared.geometry != geometry {
            applyInsets(geometry, to: detail)
            restingStaging.update(content) { $0.geometry = geometry }
        }
        // The page the reader left is locked again at its top, if no quiet
        // turn did it since (#2844).
        if restingStaging.prepared(content)?.isAtArrival == false { detail?.textPage.arrive() }
        restingStaging.update(content) { $0.isAtArrival = false }
        host.followTextPageToolbar(of: detail, for: id)
        // A followed post's notification lands on its first unseen comment (#2715).
        if let people = (host as? SnapFeedViewController)?.openingRequests.takeUnseenLanding(for: id) {
            detail?.landOnUnseenComments(newCommenters: people)
        }
        host.observeCommentCount(of: detail)
        host.observeCommentsDay(of: detail)
        // ⚠️ AT THE MOUNT TOO, not only at the next settle: the ceiling
        // belongs to the page being read, and a page mounting while another
        // is settled is not it.
        detail?.setComposerTracksKeyboard(id == host.activePostID)
        // INSTANT: the interface simply IS, frame one, so scrolling it into
        // view reveals it already formed.
        cell.setCommentsEngaged(true)
        cell.contentView.layoutIfNeeded()
        // The stand-in went at once: the rows it drew stay as they were, and
        // only what took the place of its bones rises in (#2855).
        if let drawn { detail?.revealRowsPastStandIn(drawn: drawn) }
        #if DEBUG
        traceMount(id, prepared: wasPrepared, since: started)
        #endif
    }

    #if DEBUG
    /// `-panel-stage-log`: each mount's cost, and whether it only re-parented.
    private func traceMount(_ id: PostID, prepared: Bool, since started: CFTimeInterval) {
        let elapsed = (CACurrentMediaTime() - started) * 1000
        restingStaging.debugMounts.append((id, prepared))
        guard SnapRestingPanelStaging.traces else { return }
        print(String(format: "[stage] mount %@ prebuilt=%@ ms=%.1f", id.rawValue, prepared ? "yes" : "no", elapsed))
    }
    #endif
}

// MARK: - The staging's host

extension SnapCommentsCoordinator: SnapRestingPanelStagingHost {
    var isQuietForPanelBuilds: Bool { isQuietForCommentsWarm }

    /// ⚠️ NOT GATED ON THE ENGAGEMENT SLOT: building constructs into the
    /// staging and the warm, and touches neither `commentsEngagedID` nor
    /// `commentsContentVC`. Their commonest values — a text page holding the
    /// slot with its own panel, a media page's sheet warm parked in it — are
    /// exactly when the next page needs building; a guard on them once made
    /// the warm never run. And the built panel is held in its OWN field
    /// (`restingWarm`), never the slot: a warm parked there made the mount
    /// decline, and the page arrived blank for good.
    func wantsRestingPanel(_ id: PostID) -> Bool {
        guard host.isTextPage(id), host.makeCommentsPanelContent != nil, !hasRestingPanel(id),
              let index = host.orderedIDs.firstIndex(of: id) else { return false }
        return abs(index - host.settledPageIndex) <= 1 || restingStaging.standIns[id] != nil
    }

    func restingPanelNeedsArrival(_ id: PostID) -> Bool {
        guard let panel = restingWarm.value(for: id), let prepared = restingStaging.prepared(panel) else { return false }
        return !prepared.isAtArrival
    }

    func makeRestingPanel(for id: PostID) -> UIViewController? {
        guard let make = host.makeRestingCommentsPanelContent ?? host.makeCommentsPanelContent else { return nil }
        let content = make(id)
        host.applyRailSlot(to: content, hostedByPage: true)
        // Dressed before its first layout: a page built ahead wears its card
        // from its first frame (#2704).
        host.applyCaptionCard(to: content, for: id)
        // ⚠️ IN THE TEXT PAGE'S THEME (the device's, or the dark reader's,
        // #2879), not `.unspecified`: with no parent yet, `.unspecified`
        // resolves against nothing, and the page would change theme in front
        // of the viewer at its mount.
        content.overrideUserInterfaceStyle = host.textPageInterfaceStyle
        seedCount(of: content, for: id)
        return content
    }

    /// The count the feed knows, before the view loads: a page that has a
    /// Popular tab opens its view on it, and Recent beside it holds its
    /// comments until shown (`CommentStream+Hidden`).
    private func seedCount(of content: UIViewController, for id: PostID) {
        (content as? PostDetailViewController)?.seedCommentCount(host.modelsByID[id]?.cardMetrics?.comments)
    }

    func loadRestingPanel(_ panel: UIViewController, for id: PostID) {
        // Loading renders its first comments (`viewDidLoad`): the held
        // opening at once (#2855, PR 1), or its bones.
        panel.view.backgroundColor = .clear
        // At the size it is mounted at: the mount then lays nothing out again.
        panel.view.frame = host.view.bounds
    }

    func joinRestingPanel(_ panel: UIViewController, for id: PostID) {
        let detail = panel as? PostDetailViewController
        // The feed around it, before its insets: no composer, the screen's
        // toolbar in its place (#2844). A drag starting at its stream's end
        // turns the page; VoiceOver's Next / Previous post are the feed's own
        // page change. No close handler — a resting page is undismissable.
        detail?.joinFeed(PostDetailViewController.FeedPage(
            drive: { [weak self] phase, translation, velocity in
                self?.host.pagerDrive.drivePageSwipe(phase, translation: translation, velocity: velocity)
            },
            pagesBack: { [weak self] in self?.host.downwardDragOwner == .pager },
            turn: { [weak self] turn in self?.host.pagerDrive.turnPage(turn, from: id) ?? false },
            homeIndicator: { [weak self] in self?.host.view.window?.safeAreaInsets.bottom ?? 0 },
            presentedStyle: host.readerTheme.presentedStyle
        ))
        let geometry = mountGeometry
        applyInsets(geometry, to: detail)
        seedCaption(of: detail, for: id)
        // The count the feed knows: no comment bones for a post with none.
        detail?.seedCommentCount(host.modelsByID[id]?.cardMetrics?.comments)
        detail?.setComposerEntranceState(offstage: false)
        detail?.setComposerTracksKeyboard(false)
        restingStaging.markPrepared(panel, for: id, geometry: geometry)
    }

    func finishRestingPanel(_ panel: UIViewController, for id: PostID) {
        layOutAndArrive(panel)
        restingWarm.insert(panel, for: id)
        park(panel)
        sweepParking()
        #if DEBUG
        debugPrewarmedRestingID = id
        #endif
        // A page standing in for it gets it now, on the same pixels.
        guard let standIn = restingStaging.standIns[id] else { return }
        guard let cell = standIn.cell, let path = host.pageIndexPath(for: id),
              host.collectionView.cellForItem(at: path) === cell else {
            restingStaging.takeStandIn(for: id)
            return
        }
        presentRestingComments(for: id, host: cell)
        // The settled page: the settle's own steps, now that it has a panel —
        // the pager held, the engaged toolbar.
        guard host.activePostID == id else { return }
        reconcileRestingInterface(activeIndex: path.item)
        if commentsEngagedID == id, commentsEngagementIsResting { lockRestingEngagement() }
    }

    func arriveRestingPanel(for id: PostID) {
        guard let panel = restingWarm.value(for: id) else { return }
        layOutAndArrive(panel)
        park(panel)
        sweepParking()
    }

    /// The comments sheet's panel, dressed for its post (#3174): its card
    /// wired to the page and drawn from what the feed knows, so the sheet
    /// rises on it at its final height.
    func dressCommentsSheetPanel(_ content: UIViewController, for id: PostID) {
        host.applyCaptionCard(to: content, for: id)
        seedCount(of: content, for: id)
        seedCaption(of: content as? PostDetailViewController, for: id)
    }

    /// The post the FEED already has, so its card exists before the post
    /// fetch: its words, none included, its author and its counts.
    private func seedCaption(of detail: PostDetailViewController?, for id: PostID) {
        guard let detail, let model = host.modelsByID[id] else { return }
        detail.seedCaption(
            model.caption ?? "",
            timestamp: model.timestampText,
            publishedAt: model.publishedAt,
            authorID: model.authorID,
            authorName: model.authorName,
            authorHandle: model.authorHandle,
            avatarURL: model.avatarURL,
            metrics: model.cardMetrics ?? PostCardMetrics(reactions: model.likeCount, comments: nil),
            voice: VoicePosts.areDrawn ? model.voice : nil,
            // A showcase's card travels too (#2216): its page opens on it.
            embed: PostEmbeds.shown(model.embed)
        )
    }
}

/// A profile opened from the comments (#3174): the sheet leaves, then the
/// profile is pushed on the reader.
extension SnapCommentsSheetViewController: RouteYieldingScreen {
    func yield(to route: @escaping @MainActor () -> Void) {
        routeOnceClosed = route
        onClose?()
    }
}

extension SnapCommentsSheetViewController {
    /// ⚠️ A SCREEN STANDS OVER THIS ONE — the share sheet from the post's card
    /// (#3174) — AND ITS KEYBOARD IS ITS OWN. Read as this sheet's, it laid the
    /// touch shield over the window: the share sheet's ✕ was dead. One on its
    /// way out covers nothing: the keyboard coming back is this sheet's.
    var isCovered: Bool { presentedViewController.map { !$0.isBeingDismissed } ?? false }
}
