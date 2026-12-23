import DesignSystem
import UIKit

/// What the app says of a like the server cannot save yet (#3095): the
/// economy is paused, and the fleet still knows a like only as a stake that
/// spends points (backend#1013). One line for a post's ♥ (`StakeSession`)
/// and a comment's, updated in place by the next tap.
@MainActor
public enum LikesUnavailable {
    public nonisolated static let message = "Likes aren't available yet"

    /// Said on the screen `source` is on; nothing where there is none.
    public static func say(from source: UIResponder) {
        guard let screen = source.nearestScreen else { return }
        Feedback.info(message, symbol: LikesSymbol.outlineGlyph, from: screen, id: "likes-unavailable")
    }
}

extension UIResponder {
    /// The first controller up the responder chain, this one included.
    var nearestScreen: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }
}
