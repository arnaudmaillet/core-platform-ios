import CoreModels
import Foundation

/// A shared post as a reply quotes it (#2720): a small cover and the
/// author's handle — "Post" stands in for a cover where there is none.
extension SharedPost {
    /// "@wes" beside a media post's cover; "Post · @wes" for a text post;
    /// "Post unavailable" for one that is gone.
    var quoteSnippet: String {
        guard let preview else { return "Post unavailable" }
        let handle = preview.author.handle.hasPrefix("@") ? preview.author.handle : "@" + preview.author.handle
        return quoteCover == nil ? "Post · " + handle : handle
    }

    /// The cover a quote draws before the snippet: a media post's.
    var quoteCover: URL? {
        guard case .media(let media)? = preview?.content else { return nil }
        return media.coverURL
    }
}
