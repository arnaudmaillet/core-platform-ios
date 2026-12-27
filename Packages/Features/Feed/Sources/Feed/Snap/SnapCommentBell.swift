import CoreModels
import CoreStorage
import DesignSystem
import PostSurfaces
import UIKit

/// The text page's bell (#2715): the top bar's last item, which follows the
/// post's new comments. Off: `core.bell` in the bar's ink. On:
/// `core.bell.fill` in the primary colour. A tap toggles it, the glyph swaps
/// with a bounce, and the toast says what happened
/// (`PostCommentNotifications`).
///
/// ⚠️ ONE ITEM, KEPT (#2331): the bar composer asks for it at every change
/// of the engaged page (`barItem(for:authorID:)`), and the bell is dressed
/// in place, never rebuilt, so the bar never re-lays its glass.
///
/// The state is the store's, one per post: a change made from a menu, or by
/// commenting, redraws the bell too.
@MainActor
final class SnapCommentBell {
    /// The app's one, while `-post-comment-bell` is on; nil: no bell.
    var store: PostCommentFollowStore? {
        didSet { observeStore() }
    }

    /// Where the toasts go from.
    weak var screen: UIViewController?

    /// The post the bell stands for, and its author.
    private(set) var postID: PostID?
    private var authorID: ProfileID?
    private var storeObservation: StoreObservation?

    private(set) lazy var item: UIBarButtonItem = {
        // The action carries no image: an action's image is re-applied to
        // its item when it fires (`BarItems.icon`'s note).
        let item = UIBarButtonItem(
            title: nil, image: BarItems.glyph(AppSymbol.bell.image()),
            primaryAction: UIAction { [weak self] _ in self?.toggle() }, menu: nil
        )
        item.identifier = Self.itemID
        item.accessibilityLabel = PostCommentNotifications.accessibilityLabel
        item.accessibilityTraits = .button
        return item
    }()

    /// The bell's passage when tapped (#3179).
    private lazy var icon = AnimatedBarIcon(
        .bell, on: item, onInk: Palette.tint,
        traits: { [weak self] in self?.screen?.navigationController?.navigationBar.traitCollection ?? .current },
        rest: { [weak self] in self?.applyLook(animated: false) }
    )

    static let itemID = "snap.commentBell"

    /// The bell for `postID`'s page, dressed for its state; nil without a
    /// store, for a guest, or with no post.
    func barItem(for postID: PostID?, authorID: ProfileID?) -> UIBarButtonItem? {
        guard let store, store.appliesToViewer, let postID else { return nil }
        let changed = postID != self.postID || authorID != self.authorID
        self.postID = postID
        self.authorID = authorID
        if changed { applyLook(animated: false) }
        return item
    }

    /// Whether the shown post's new comments notify the viewer.
    var isOn: Bool {
        guard let store, let postID else { return false }
        return store.isFollowing(postID.rawValue, authorID: authorID?.rawValue)
    }

    private func toggle() {
        guard let store, let postID else { return }
        let wanted = !isOn
        // The store writes in a task: the passage starts at the touch, and
        // the store's news finds it under way, or takes it back (a refusal).
        icon.tapped()
        icon.show(isOn: wanted, of: postID)
        PostCommentNotifications.set(wanted, postID: postID.rawValue, in: store, from: screen)
    }

    private func observeStore() {
        storeObservation = store?.changes.observeOnMain { [weak self] changed in
            guard let self, changed == postID?.rawValue else { return }
            applyLook(animated: true)
        }
    }

    /// The glyph, its colour and its spoken value. Animated: the symbol is
    /// replaced in place with a bounce, its glass kept.
    private func applyLook(animated: Bool) {
        let on = isOn
        let image = BarItems.glyph(PostCommentNotifications.symbol(isOn: on).image())
        if icon.show(isOn: on, of: postID) {
            // The passage draws it, image by image; it rests on `image`.
        } else if animated, let image {
            item.setSymbolImage(image, contentTransition: .replace)
            item.addSymbolEffect(.bounce)
        } else {
            item.image = image
        }
        item.tintColor = on ? Palette.tint : .label
        item.accessibilityValue = on ? "On" : "Off"
    }
}
