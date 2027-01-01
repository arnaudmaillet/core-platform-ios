import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import PostGrid
import UIKit

/// A post menu's own rows (#1498 §3), for every host that shows a post: Copy
/// Text and Copy Link at the top (#2441), Save, Repost, Comment and Like in
/// the palette — each in its state, each doing what the card's control does —
/// then Share, unless the card draws its own, "Save to Photos" where the
/// author allows it (#3111, `PostSaveOffer`), "Turn on / off notifications"
/// where the host has the store (#2715), and, where the card draws its
/// caption, Select Text.
///
/// One builder, so the grid's pages, the shelf and the sound sheet cannot
/// word or wire the same row two ways. Each seam is optional and gates its
/// row: a host with no staking offers no Like rather than a dead one. Repost
/// with no handler and Copy Link are shown disabled until they exist (#801;
/// no post URL yet), the owner's choice.
@MainActor
public struct PostMenuRows {
    public var bookmarks: PostBookmarkStore?
    public var staking: PostCardStaking?
    /// Nil: Repost is shown disabled.
    public var repost: (() -> Void)?
    /// Opens the post on its comments. Nil: no Comment row.
    public var comment: (() -> Void)?
    /// After Save toggled: the host redraws its card's star.
    var savedDidChange: ((Bool) -> Void)?
    /// Selects the caption where the card draws it (#1498 §4). Nil: no
    /// Select Text row — a tile, which draws no caption.
    public var selectText: (() -> Void)?
    /// Whether the menu offers Share. False where the card draws its own share
    /// in its closing line (#2441): one place for an action, not two.
    public var offersShare: Bool = true
    /// "Turn on / off notifications" (#2715, `-post-comment-bell`): the
    /// post's new comments. Nil: no row.
    public var commentFollows: PostCommentFollowStore?
    /// Where Copy Text writes. Tests record it instead: ⚠️ a test that reads
    /// or writes `UIPasteboard.general` blocks the main thread on a CI
    /// simulator (80 s locally, past the 600 s limit on a hosted runner,
    /// taking every main-actor test of its process down with it).
    var copyToPasteboard: @MainActor (String) -> Void = { UIPasteboard.general.string = $0 }

    public func rows(for post: GalleryPost, anchor: UIView) -> [PostCardMenuAction] {
        var rows: [PostCardMenuAction] = []
        let id = post.id
        if let bookmarks {
            let savedDidChange = savedDidChange
            rows.append(.save(isOn: bookmarks.isSaved(id.rawValue)) { [weak anchor] in
                guard let anchor else { return }
                MemberGates.toggle(.save, from: anchor, isOn: { bookmarks.isSaved(id.rawValue) }, flip: {
                    Feedback.toggled(on: bookmarks.toggle(id.rawValue))
                }, then: { savedDidChange?(bookmarks.isSaved(id.rawValue)) })
            })
        }
        rows.append(.repost(isOn: false, perform: repost))
        // A channel's showcase takes comments as any text post does (#3116,
        // reversing #2216's none): its Comment and its bell are offered too.
        if let comment { rows.append(.comment(perform: comment)) }
        if let row = staking?.menuRow(for: id, from: anchor) { rows.append(row) }
        if offersShare {
            rows.append(.share { [weak anchor, weak staking] in
                guard let anchor else { return }
                Self.presentShareSheet(for: post, from: anchor, staking: staking)
            })
        }
        rows += Self.saveRows(for: post, anchor: anchor)
        if let row = PostCommentNotifications.menuRow(
            postID: id.rawValue, authorID: post.authorID?.rawValue, store: commentFollows, from: anchor
        ) {
            rows.append(row)
        }
        let caption = post.caption.trimmingCharacters(in: .whitespacesAndNewlines)
        if !caption.isEmpty {
            let copyToPasteboard = copyToPasteboard
            rows.append(.copyText { [weak anchor] in
                copyToPasteboard(caption)
                if let screen = anchor.flatMap(Self.screen(of:)) {
                    Feedback.success("Text copied", symbol: "core.copy", from: screen)
                }
            })
        }
        rows.append(.copyLink(perform: nil))
        if let selectText, !caption.isEmpty { rows.append(.selectText(perform: selectText)) }
        return rows
    }

    /// Who a post's author submenu is named after.
    static public func author(of post: GalleryPost) -> PostCardMenuAuthor? {
        guard let handle = post.authorHandle, !handle.isEmpty else { return nil }
        return PostCardMenuAuthor(handle: handle)
    }

    /// The screen `view` is on, for what a row presents.
    static public func screen(of view: UIView) -> UIViewController? {
        var responder: UIResponder? = view
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }

    /// "Save to Photos" (#3111), for the page the card has in front: none on a
    /// post its author keeps from being saved, nor where nobody saves
    /// (`PostMediaSavesTrait`).
    static func saveRows(for post: GalleryPost, anchor: UIView) -> [PostCardMenuAction] {
        guard let saves = anchor.traitCollection.postMediaSaves else { return [] }
        let page = (anchor as? PostGridListRowCell)?.pageInFront ?? 0
        return PostSaveOffer.rows(allowed: post.allowsSaving, pages: post.pages, page: page).map { offer in
            .saveMedia(title: offer.title) { [weak anchor] in
                guard let anchor, let screen = screen(of: anchor) else { return }
                MemberGates.perform(.save, from: anchor) {
                    saves.save(offer.choice, of: post.id, from: screen, progress: .inToast)
                }
            }
        }
    }

    /// What a card shares: the post's words and the post's link.
    ///
    /// ⚠️ **NEVER ITS MEDIA'S OWN ADDRESS** (#3111). It used to hand over the
    /// clip's or the picture's URL, which opened the bare file for anyone, a
    /// post its author keeps from being saved included.
    static func shareItems(for post: GalleryPost) -> [Any] { shareItems(of: post.id, caption: post.caption) }

    static func shareItems(of id: PostID, caption: String) -> [Any] {
        var items: [Any] = []
        if !caption.isEmpty { items.append(caption) }
        if let link = AppRoute.postLink(id) { items.append(link) }
        return items
    }

    /// The system share sheet with the post's words and its link — what the
    /// post screen shares (`SnapFeedViewController.presentShareSheet`).
    static public func presentShareSheet(for post: GalleryPost, from anchor: UIView, staking: PostCardStaking?) {
        presentShareSheet(of: post.id, caption: post.caption, from: anchor) { [weak staking] in
            staking?.countShare(of: post.id)
        }
    }

    /// The same, for a page that holds its post's id and words (a text post's
    /// own page, #3108). `onShared`: the post left, in an app or a message;
    /// a sheet closed without a choice shared nothing.
    static public func presentShareSheet(
        of id: PostID, caption: String, from anchor: UIView, onShared: (@MainActor () -> Void)? = nil
    ) {
        guard let host = screen(of: anchor) else { return }
        let items = shareItems(of: id, caption: caption)
        guard !items.isEmpty else { return }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = anchor
        if let onShared { sheet.onCompletion(onShared) }
        host.present(sheet, animated: true)
    }
}

public extension UIActivityViewController {
    /// Calls `perform` when an activity went to its end, never on a cancel.
    func onCompletion(_ perform: @escaping @MainActor () -> Void) {
        completionWithItemsHandler = { _, completed, _, _ in
            if completed { perform() }
        }
    }
}

public extension PostMenuRows {
    /// The rows a host outside this package builds (the sound sheet's tiles):
    /// in an extension, so the memberwise initializer stays for the rest.
    init(bookmarks: PostBookmarkStore?) {
        self.init(bookmarks: bookmarks, staking: nil)
    }
}
