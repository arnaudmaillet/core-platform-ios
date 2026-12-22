import CoreStorage
import Foundation

extension PostDraftStore {
    /// Drafts of the test's own: never the app's, nor another test's.
    static func forTest(scope: StorageScope = StorageScope()) -> PostDraftStore {
        PostDraftStore(name: "post-drafts-test-\(UUID().uuidString)", scope: scope)
    }
}
