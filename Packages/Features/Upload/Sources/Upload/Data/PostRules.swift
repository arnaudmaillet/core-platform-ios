import CoreContracts
import CoreModels
import DesignSystem
import UIKit

/// What post.v1 takes, said by the app before it is asked (#3134).
enum PostRules {
    /// The kind of post `attachments` make.
    ///
    /// ⚠️ **ONE VIDEO IS A VIDEO POST, NEVER A CAROUSEL OF ONE.** The server
    /// refuses a carousel under two items (PST-2001), and a profile draws a
    /// post by its kind.
    static func kind(of attachments: [Post_V1_MediaAttachmentInput]) -> Post_V1_PostKind {
        switch attachments.count {
        case 0: .textOnly
        case 1: attachments[0].mimeType.hasPrefix("video/") ? .mainVideo : singlePhotoKind
        default: .carousel
        }
    }

    /// ⚠️ **A SINGLE PHOTO HAS NO KIND OF ITS OWN YET.** Asked in
    /// arnaudmaillet/core-platform-backend#1017: until it answers, the server
    /// refuses this one, and the mock alone takes it (`MockPostRules`). The
    /// answer changes this line and the mock's exception, nothing else.
    static let singlePhotoKind: Post_V1_PostKind = .carousel

    /// Why a post of `items` photos and videos can't go on; nil when it can.
    /// Said in the picker and in the editor, long before publishing.
    static func refusal(items: Int) -> String? {
        let extra = items - PostLimits.items
        guard extra > 0 else { return nil }
        return "A post can hold \(PostLimits.items) photos and videos at most. Remove \(extra) to continue."
    }

    /// Why `caption`, as it is sent, is refused; nil when it isn't.
    static func refusal(caption: String) -> String? {
        let extra = caption.unicodeScalars.count - PostLimits.captionScalars
        guard extra > 0 else { return nil }
        return "Your text is \(extra) character\(extra == 1 ? "" : "s") too long. Shorten it to post."
    }

    /// The last guard: nothing is uploaded for a post the server would refuse.
    static func check(items: Int, caption: String) throws {
        if let words = refusal(items: items) ?? refusal(caption: caption) { throw ComposeError.overLimit(words) }
    }
}

extension UIViewController {
    /// Says that `items` are more than a post can hold; false, silently, when
    /// they aren't. A draft from before the limit can still hold twenty.
    func refusesToGoOn(with items: Int) -> Bool {
        guard let words = PostRules.refusal(items: items) else { return false }
        Haptics.play(.warning)
        let alert = UIAlertController(title: "That's too many", message: words, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
        return true
    }
}
