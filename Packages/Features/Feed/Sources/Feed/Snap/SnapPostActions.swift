import CoreModels
import CoreNavigation
import DesignSystem
import MediaCore
import PostGrid
import PostSurfaces
import ShareSheet
import ThreadKit
import UIKit

/// What the full-screen feed's post actions ask of their screen (#2514): the
/// posts it holds, the picture pipeline, the send to someone, the people a
/// post can be sent to, the toolbar's like and the posts no longer available.
///
/// A view controller: the toasts are shown from it; the sheets and the report
/// reasons open from its `postActionsScreen`.
@MainActor
protocol SnapPostActionsHost: UIViewController {
    var modelsByID: [PostID: FeedItemDisplayModel] { get }
    var imagePipeline: ImagePipeline { get }
    var viewModel: FeedViewModel { get }
    /// The share sheet's quick-send row: the people the viewer can send a
    /// post to.
    var shareTargeting: (any ShareTargeting)? { get }
    var toolbarComposer: SnapToolbarComposer { get }
    var unavailablePostIDs: Set<PostID> { get }
    /// The relation the badge and the page's Follow read (#2409's Unfollow).
    var followStore: SnapAuthorFollowStore { get }
    /// The post's new comments' state (#2715): its store, shared with the
    /// text page's bell.
    var commentBell: SnapCommentBell { get }
    /// The reader's theme: a dark reader's sheets are dark (#2879).
    var readerTheme: SnapReaderTheme { get }
    /// The screen the actions open over (#3174): the comments sheet while it
    /// is up, else the feed's.
    var postActionsScreen: UIViewController { get }
    /// The post's page on screen, if it has one: the picture in front (#3111).
    func snapCell(for id: PostID) -> SnapFeedCell?
}

/// The full-screen feed's actions on a post (#2514): its share sheet — the
/// app's one share surface (`ShareSheet`), tuned by its configuration — and
/// the sheet's own chips: Repost, Not interested and Report, with the report
/// reasons (`ReportReasonSheet`) and the session's hidden posts.
///
/// ⚠️ SYNCHRONOUS WITH ITS SCREEN: every entry point runs in the caller's
/// turn, where the screen called it before; only the report's filing waits.
@MainActor
final class SnapPostActions {
    private unowned let host: any SnapPostActionsHost
    /// Files a post's Report. Nil withholds the row entirely.
    private let reporting: (any ContentReporting)?

    #if DEBUG
    /// The posts whose sheet was raised, in order. Tests.
    private(set) var debugSharedPostIDs: [PostID] = []
    /// The last send's toast and its words. Tests.
    private(set) var debugLastToast: (message: String, toast: ToastView)?
    #endif

    init(host: any SnapPostActionsHost, reporting: (any ContentReporting)?) {
        self.host = host
        self.reporting = reporting
    }

    /// The post's share sheet (#1710) — the app's ONE share surface
    /// (`ShareSheet`, the profile's and the place's), tuned rather than
    /// cloned (`ShareSheetConfiguration`): the post's author on the QR card,
    /// the post's own link (`AppRoute.postLink`), Repost after Copy Link. Its escape hatches come back here once it is
    /// gone: the system sheet, and a send to someone (the link, in a DM) —
    /// or, when Messages sends posts (`PostSharing`, #2719), the people and
    /// groups selected, sent in place.
    func presentShareSheet(for id: PostID) {
        let screen = host.postActionsScreen
        guard screen.presentedViewController == nil, let model = host.modelsByID[id],
              let link = AppRoute.postLink(id) else { return }
        #if DEBUG
        debugSharedPostIDs.append(id)
        #endif
        let card = ShareCard(
            displayName: model.authorName,
            handle: model.handleText,
            avatarURL: model.avatarURL,
            url: link,
            // A showcase says its channel (#2216), a voice post its voice
            // (#2208), where no card or player is drawn.
            detail: PostEmbeds.shareText(caption: model.caption, embed: model.embed)
                ?? VoicePosts.shareText(caption: model.caption, voice: model.voice)
        )
        let sheet = ShareSheetViewController(
            card: card,
            imagePipeline: host.imagePipeline,
            targeting: host.shareTargeting,
            // Read HERE, where there is a window (the sheet has none yet).
            deviceCornerRadius: ScreenGeometry.cornerRadius(behind: host.view),
            fallbackWidth: host.view.bounds.width,
            // The app's appearance (#1718, the owner: no forced dark).
            configuration: ShareSheetConfiguration(
                extraActions: shareSheetActions(for: id),
                sendsSelection: sendsInPlace(model)
            )
        )
        sheet.onSystemShare = { [weak self] card, image in
            guard let self else { return }
            let screen = host.postActionsScreen
            let activity = UIActivityViewController(
                activityItems: [ShareItemSource(card: card, icon: image), image], applicationActivities: nil
            )
            activity.popoverPresentationController?.sourceView = screen.view
            activity.onCompletion { [weak self] in self?.host.viewModel.countShares(1, of: id) }
            host.readerTheme.dress(activity)
            screen.present(activity, animated: true)
        }
        sheet.onSendToTarget = { [weak self] target, card in
            self?.host.viewModel.sendLink(card.url.absoluteString, to: target.id, stub: ProfileIdentityStub(
                handle: target.handle, displayName: target.displayName
            ))
        }
        host.readerTheme.dress(sheet)
        screen.present(sheet, animated: true)
    }

    /// The sheet's send in place (#2719), when Messages sends posts: the
    /// profile sheet's people alone (`ShareTargeting`) keep the old tap.
    private func sendsInPlace(_ model: FeedItemDisplayModel) -> (@MainActor ([ShareTarget], String?) -> Void)? {
        guard let sharing = host.shareTargeting as? any PostSharing else { return nil }
        let post = SharedPost(sharing: model)
        return { [weak self] targets, note in self?.send(post, note: note, to: targets, via: sharing) }
    }

    /// A post sent in place (#2719): in the background, while the viewer
    /// stays on the post. A toast says who got it — or who didn't, with a
    /// Retry that sends to them alone.
    func send(_ post: SharedPost, note: String?, to targets: [ShareTarget], via sharing: any PostSharing) {
        // One share a person, counted as it leaves (#3253); the ones it
        // missed come off, and a Retry that reaches them counts them again.
        let id = PostID(post.postID), counting = host.viewModel
        var counted = targets.count
        counting.countShares(counted, of: id)
        sharing.send(post, note: note, to: targets, from: host) { [weak self, weak counting] message, toast, failed in
            counting?.countShares(targets.count - failed.count - counted, of: id)
            counted = targets.count - failed.count
            #if DEBUG
            self?.debugLastToast = (message, toast)
            #endif
        }
    }

    /// The post sheet's own chips, after Share and Copy Link: Repost (#1710,
    /// Shots only since #1728), Save to Photos where its author allows it
    /// (#3111, `SnapPostSaving`), then Not interested and Report (#1712) — the
    /// old ⋯ menu's two, which live only here now: neither on a post no one
    /// may read (#1409), Report only with somewhere to file it. Both leave
    /// the sheet first.
    func shareSheetActions(for id: PostID) -> [ShareSheetAction] {
        // No bar carries Repost (#2651, #2704): it is this sheet's.
        var actions: [ShareSheetAction] = []
        if host.toolbarComposer.textPageID == id || host.modelsByID[id]?.mediaURL != nil {
            actions.append(ShareSheetAction(title: "Repost", symbol: PostActionSymbol.repost, dismissesSheet: false) {
                [weak self] in self?.repostRequested()
            })
        }
        guard !host.unavailablePostIDs.contains(id) else { return actions }
        if let edit = editAction(for: id) { actions.append(edit) }
        if let model = host.modelsByID[id] {
            let page = host.snapCell(for: id)?.currentMediaPage ?? 0
            actions += SnapPostSaving.actions(for: model, page: page, on: host.postActionsScreen)
        }
        // The author line's Follow never undoes itself (#2651) — Unfollow is
        // here, and on the profile.
        if let unfollow = unfollowAction(for: id) { actions.append(unfollow) }
        if let notifications = commentNotificationsAction(for: id) { actions.append(notifications) }
        actions.append(ShareSheetAction(title: "Not interested", symbol: AppSymbol.thumbsDown.rawValue) { [weak self] in
            self?.markNotInterested(id)
        })
        if reporting != nil {
            actions.append(ShareSheetAction(title: "Report", symbol: AppSymbol.reportFlag.rawValue) { [weak self] in
                self?.presentReportReasons(for: id)
            })
        }
        return actions
    }

    /// "Edit post" on the viewer's own media post (#3109): this sheet is the
    /// media page's menu. A text page's is its card's (`+TextPage`).
    private func editAction(for id: PostID) -> ShareSheetAction? {
        guard let model = host.modelsByID[id], model.mediaURL != nil,
              host.followStore.relation(for: model.authorID) == .viewer else { return nil }
        let title = PostCardMenuAction.edit {}.title
        return ShareSheetAction(title: title, symbol: AppSymbol.edit.rawValue) { [weak self] in
            self?.host.viewModel.editPost(id)
        }
    }

    /// "Turn on / off notifications" for a media post's new comments
    /// (#2715): the media page's ⋯ menu is this sheet since #2407. A text
    /// page has its bell, and its card's ⋯.
    private func commentNotificationsAction(for id: PostID) -> ShareSheetAction? {
        guard let model = host.modelsByID[id], model.mediaURL != nil,
              let row = PostCommentNotifications.menuRow(
                  postID: id.rawValue, authorID: model.authorID.rawValue, store: host.commentBell.store,
                  from: host.postActionsScreen.view
              ),
              case .commentNotifications(let isOn, let perform) = row else { return nil }
        return ShareSheetAction(title: row.title, symbol: (isOn ? AppSymbol.bellSlash : .bell).rawValue) {
            perform()
        }
    }

    /// Unfollow, for a media post whose author the viewer follows (#2651): the
    /// shared store's, optimistic, a refusal put back and said.
    private func unfollowAction(for id: PostID) -> ShareSheetAction? {
        guard let model = host.modelsByID[id], model.mediaURL != nil,
              host.followStore.relation(for: model.authorID)?.isFollowing == true else { return nil }
        let author = model.authorID
        let handle = model.authorHandle
        return ShareSheetAction(title: "Unfollow", symbol: "core.unfollow") { [weak self] in
            guard let self else { return }
            host.followStore.unfollow(author, handle: handle, from: host)
        }
    }

    /// Repost, from the share sheet (#1710). ⚠️ No client path publishes a
    /// repost yet (`PostComposer` takes no parent — the action column's old
    /// repost button had no action either), so the sheet says so instead of
    /// pretending.
    private func repostRequested() {
        // Over the sheet, which is still up.
        let screen = host.postActionsScreen
        Feedback.info(
            "Reposting is coming soon", symbol: PostActionSymbol.repost, from: screen.presentedViewController ?? screen
        )
    }

    /// The posts the viewer has asked not to see again, for as long as this
    /// screen lives.
    ///
    /// ⚠️ THE SESSION, AND NOTHING MORE — and the toast says exactly that.
    /// There is no "not interested" signal anywhere in the contracts: no
    /// ranking feedback in `timeline.v1`, no hide in `post.v1`. What this can
    /// honestly do is stop the post coming back on THIS surface, so that is
    /// what it does and what the confirmation claims. A toast promising a
    /// better feed tomorrow would be the lie.
    private(set) var notInterestedIDs: Set<PostID> = []

    private func markNotInterested(_ id: PostID) {
        notInterestedIDs.insert(id)
        // ⚠️ NOT REMOVED FROM UNDER THE VIEWER. The post is on screen, and
        // pulling the page they are reading out from under their thumb to
        // acknowledge a menu tap is a worse answer than the one they asked for.
        // The next render drops it — see `render(_:)` — so it goes when they
        // move on, which is when "not interested" means anything.
        //
        // With Undo (#957): nothing is sent either way (the hiding is this
        // screen's), so the commit is empty and Undo forgets the id. Not
        // rendered back at once: a post already dropped is one the viewer
        // moved past, and inserting it behind them would shift the page they
        // are on — the next render brings it back.
        Feedback.undoable(
            "Hidden from this feed", symbol: AppSymbol.thumbsDown.name(role: .mark), from: host,
            commit: {},
            undo: { [weak self] in self?.notInterestedIDs.remove(id) }
        )
    }

    private func presentReportReasons(for id: PostID) {
        let screen = host.postActionsScreen
        ReportReasonSheet.present(
            from: screen, subject: "this post", sourceView: screen.view, style: host.readerTheme.presentedStyle
        ) { [weak self] reason in
            self?.report(id, reason: reason)
        }
    }

    /// Files the report and says which way it went — a report the viewer
    /// believes was filed but wasn't is the worst outcome here.
    private func report(_ id: PostID, reason: ReportReason) {
        guard let reporting else { return }
        // Under way (#1775): said past the loader's grace, the answer in its place.
        let pending = PendingFeedback("Sending report…", from: host)
        Task {
            do {
                // The surface is a triage signal in its own right: the same post
                // reported from the feed and from a profile are different
                // reports.
                try await reporting.report(.post(id), reason: reason, surface: "ios.feed")
                pending.succeed("Report sent", symbol: AppSymbol.reportFlag.name(role: .mark))
            } catch {
                pending.fail("Couldn't send this report")
            }
        }
    }
}
