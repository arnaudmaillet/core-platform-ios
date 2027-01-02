import CoreModels
import Testing
import UIKit
@testable import Feed

/// The rows of a text post's menu (#3108).
@MainActor
struct TextPageMenuTests {
    @Test func theRowsFollowWhoseItIsAndWhetherItHasWords() {
        func titles(isOwn: Bool, caption: String) -> [String] {
            TextPageMenu(
                postID: PostID("p"), authorID: ProfileID("a"), caption: caption, isOwn: isOwn, commentFollows: nil,
                share: {}, edit: {}, viewProfile: {}
            ).rows(from: UIView()).map(\.title)
        }
        #expect(titles(isOwn: true, caption: "words") == ["Share", "Copy Text", "Edit post", "View Profile"])
        #expect(titles(isOwn: false, caption: "words") == ["Share", "Copy Text", "View Profile"])
        #expect(titles(isOwn: true, caption: "") == ["Share", "Edit post", "View Profile"], "a voice alone has no words")
    }
}
