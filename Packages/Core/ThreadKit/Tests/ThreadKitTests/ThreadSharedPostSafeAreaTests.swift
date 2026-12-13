import CoreModels
import Testing
import UIKit
@testable import ThreadKit

/// A shared text post's card and the unavailable row in a conversation
/// (#2892): their margins are their own, never the safe area's. A
/// conversation scrolls them under its bars, where UIKit grows a view's
/// layout margins by the part of the safe area it overlaps: measured there,
/// the card came out taller, and its words slid inside it.
@MainActor
struct ThreadSharedPostSafeAreaTests {
    private static let width: CGFloat = 300

    private static var textPost: SharedPost {
        let author = SharedPostPreview.Author(
            profileID: ProfileID("prof-a"), handle: "ava", displayName: "Ava Moreau", avatarURL: nil, isFriend: false
        )
        return .available(SharedPostPreview(
            postID: "post-text", author: author,
            content: .text(SharedPostPreview.Text(excerpt: "Weekend build log: the queue was never the problem.")),
            publishedAt: nil
        ))
    }

    private func height(of view: UIView) -> CGFloat {
        view.systemLayoutSizeFitting(
            CGSize(width: Self.width, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
    }

    @Test(arguments: [true, false])
    func theCardMeasuresTheSameUnderABar(available: Bool) {
        let post: SharedPost = available ? Self.textPost : .unavailable(postID: "post-gone")
        let alone = ThreadSharedPostView()
        alone.configure(post, pipeline: nil)
        let expected = height(of: alone)

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let root = UIViewController()
        root.additionalSafeAreaInsets = UIEdgeInsets(top: 44, left: 0, bottom: 49, right: 0)
        window.rootViewController = root
        window.isHidden = false
        window.layoutIfNeeded()
        defer {
            window.rootViewController = nil
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
            window.layoutIfNeeded()
        }
        let screen = root.view!
        #expect(screen.safeAreaInsets.bottom > 0, "no safe area to cross")
        for y in [screen.bounds.midY, screen.bounds.height - screen.safeAreaInsets.bottom - expected / 2,
                  screen.safeAreaInsets.top - expected / 2] {
            let view = ThreadSharedPostView()
            view.configure(post, pipeline: nil)
            screen.addSubview(view)
            view.frame = CGRect(x: 16, y: y, width: Self.width, height: expected)
            view.layoutIfNeeded()
            #expect(abs(height(of: view) - expected) < 0.5,
                    "at y \(y): measured \(height(of: view)), \(expected) off screen")
            view.removeFromSuperview()
        }
    }
}
