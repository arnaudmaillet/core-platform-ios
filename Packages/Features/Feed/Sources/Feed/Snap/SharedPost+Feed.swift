import CoreModels
import MediaCore
import PostSurfaces

extension SharedPost {
    /// The post as its sender sees it (#2719). The server resolves it again
    /// for every reader (#2718); this is the sender's own copy of the
    /// message, never what anyone else is shown.
    init(sharing model: FeedItemDisplayModel) {
        let author = SharedPostPreview.Author(
            profileID: model.authorID, handle: model.authorHandle ?? "", displayName: model.authorName,
            avatarURL: model.avatarURL, isFriend: false
        )
        let content: SharedPostPreview.Content
        if let mediaURL = model.mediaURL {
            let kind: SharedPostPreview.Media.Kind = model.isCollection
                ? .carousel : model.mediaKind == .video ? .video : .photo
            content = .media(SharedPostPreview.Media(
                kind: kind, coverURL: model.mediaKind == .video ? model.thumbnailURL : mediaURL,
                pageCount: model.mediaPages.count
            ))
        } else {
            content = .text(SharedPostPreview.Text(
                excerpt: String((model.caption ?? "").prefix(SharedPostPreview.excerptLimit)),
                hasVoice: model.hasVoice, isShowcase: model.embed != nil
            ))
        }
        self = .available(SharedPostPreview(postID: model.id.rawValue, author: author, content: content))
    }
}
