import CoreModels
import CoreNavigation
import DesignSystem
import ShareSheet
import ThreadKit
import UIKit

// A post shared in the conversation (#2720): its bubble's taps, and its
// menu — Reply, Forward (the post's share sheet, sending from Messages,
// #2719), Copy Link and Delete.
extension ConversationThreadViewController {
    /// The row's shared post, drawn under it; a tap opens the post, the
    /// author's chip their profile.
    func configurePost(_ cell: ThreadRowCell, for message: ConversationThreadMessage) {
        cell.postView.configure(
            message.sharedPost, pipeline: imagePipeline, previewSheets: driver.postReader?.previewSheets
        )
        guard let post = message.sharedPost else { return }
        let messageID = message.id
        cell.postView.onOpen = { [weak self] in self?.openSharedPost(post, messageID: messageID) }
        // A carousel's tile opens the post at its page (#2820).
        cell.postView.onOpenPage = { [weak self] page in self?.openSharedPost(post, messageID: messageID, page: page) }
        // Warmed as it is drawn (#2721): a media post is held at the tap and
        // flies, a text post's page arrives with its post and first comments.
        if let preview = post.preview {
            driver.postReader?.prewarm([PostID(preview.postID)])
        }
        cell.postView.onOpenAuthor = { [weak self] author in self?.driver.openAuthor(author) }
        // A video's bubble may play once its poster is up (#2742).
        if bubbleAutoplay != nil {
            cell.postView.onCoverLoaded = { [weak self] in self?.reconcileBubbles() }
        }
    }

    /// A shared post's menu: Reply and Delete as any message's (none for a
    /// channel's reader), Forward and Copy Link while the post can be read.
    /// No Copy or Select Text: there is no text to take.
    func sharedPostMenu(
        _ post: SharedPost, heading: String, reply: UIAction?, delete: UIAction, canPost: Bool
    ) -> UIMenu {
        var actions: [UIMenuElement] = canPost ? [reply].compactMap { $0 } : []
        if let preview = post.preview {
            if driver.postSharing != nil {
                actions.append(UIAction(title: "Forward", image: UIImage.symbol(named: PostActionSymbol.share)) {
                    [weak self] _ in self?.forward(preview)
                })
            }
            actions.append(UIAction(title: "Copy Link", image: UIImage.symbol(named: "core.link")) {
                [weak self] _ in self?.copyLink(of: preview)
            })
        }
        if canPost { actions.append(UIMenu(options: .displayInline, children: [delete])) }
        return UIMenu(title: heading, children: actions)
    }

    /// Where Copy Link puts the link. Tests swap it: `UIPasteboard.general`
    /// is refused in the test host, and once blocked a CI shard (#2568).
    static var copyToPasteboard: @MainActor (URL) -> Void = { link in
        UIPasteboard.general.url = link
        UIPasteboard.general.string = link.absoluteString
    }

    /// Copy Link: the post's link, as its share sheet copies it.
    func copyLink(of preview: SharedPostPreview) {
        guard let link = AppRoute.postLink(PostID(preview.postID)) else { return }
        Self.copyToPasteboard(link)
        Feedback.success("Link copied", symbol: "core.link", from: self)
    }

    /// Forward: the post's own share sheet once the menu has gone, picking
    /// people and groups and sending in place, as from the post (#2719).
    func forward(_ preview: SharedPostPreview) {
        guard let sharing = driver.postSharing, let link = AppRoute.postLink(PostID(preview.postID)) else { return }
        contextMenu.afterMenuDismissal { [weak self] in
            guard let self, presentedViewController == nil else { return }
            let author = preview.author
            let card = ShareCard(
                displayName: author.displayName, handle: "@" + author.handle, avatarURL: author.avatarURL, url: link
            )
            let post = SharedPost.available(preview)
            let sheet = ShareSheetViewController(
                card: card, imagePipeline: imagePipeline, targeting: sharing,
                deviceCornerRadius: ScreenGeometry.cornerRadius(behind: view), fallbackWidth: view.bounds.width,
                configuration: ShareSheetConfiguration(sendsSelection: { [weak self] targets, note in
                    guard let self else { return }
                    sharing.send(post, note: note, to: targets, from: self)
                })
            )
            present(sheet, animated: true)
        }
    }
}
