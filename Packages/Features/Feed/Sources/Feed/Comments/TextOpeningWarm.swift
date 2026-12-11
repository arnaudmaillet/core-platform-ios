import CoreModels
import PostSurfaces

extension PostOpenWarm {
    /// The warm of text pages' OPENINGS (#2855): a text page opens on one
    /// screenful of Popular (#2844, `TextPageOpening`), so that is the page
    /// warmed ahead of it — held where its panel reads it synchronously
    /// (`CommentsProviding.cachedOpening`) and shows it on its first frame,
    /// with nothing asked.
    ///
    /// The same warm as the first comments' (`PostOpenWarm`), on its own
    /// queue: what it holds is another page. Nothing is asked twice — a
    /// post whose opening is held or in flight is skipped, and the
    /// repository joins a mount that asks while the warm is out.
    ///
    /// ⚠️ TEXT POSTS ONLY, AND ONLY THE FEED'S WINDOW AND THE MAP'S TEXT
    /// MARKERS: a screenful asks the replies of every thread it shows, one
    /// request each (`CommentsRepository.repliesShownWithAPage`), so warming
    /// every post a surface lists would multiply them.
    ///
    /// `limit`: the screenful for the screen the app shows now; nil (no
    /// window) warms nothing.
    @MainActor
    static func textOpenings(
        of provider: any CommentsProviding, limit: @escaping @MainActor @Sendable () -> Int?
    ) -> PostOpenWarm {
        PostOpenWarm(
            prefetch: { id in
                guard let size = await limit() else { return }
                await provider.prefetchOpening(for: id, order: .popular, limit: size)
            },
            isHeld: { id in
                guard let size = limit() else { return true }
                return provider.cachedOpening(for: id, order: .popular, limit: size) != nil
            }
        )
    }
}
