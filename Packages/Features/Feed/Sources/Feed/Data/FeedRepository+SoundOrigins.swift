import CoreModels

/// A reused sound, traced to the post it was made with (#3113).
///
/// ⚠️ **THE SOUND'S ID IS THAT POST'S.** post.v1 returns a sound's id and nothing
/// else about it; `timeline.v1.GetAudioFeed` says an original sound's id is "the
/// UUID of the originating post". So its name, its author and its audio are read
/// from there. A sound that is no post's (a track) answers nothing, once, and the
/// post is shown without a claim on whose sound it plays.
extension FeedRepository {
    /// `post`, its reused sound's origin read. The post itself when it reuses
    /// none, or when that post doesn't answer.
    func withSoundOrigin(_ post: Post) async -> Post {
        guard let sound = post.soundReference, sound.origin == .reused, post.soundOrigin == nil,
              let origin = await soundOrigin(sound.id) else { return post }
        return post.with(soundOrigin: origin)
    }

    /// `posts` in the same order, each origin read once.
    func withSoundOrigins(_ posts: [Post?]) async -> [Post?] {
        let wanted = Set(posts.compactMap { post in
            post?.soundReference?.origin == .reused ? post?.soundReference?.id : nil
        })
        guard !wanted.isEmpty else { return posts }
        await withTaskGroup(of: Void.self) { group in
            for id in wanted { group.addTask { _ = await self.soundOrigin(id) } }
        }
        var traced: [Post?] = []
        for post in posts {
            if let post { traced.append(await withSoundOrigin(post)) } else { traced.append(nil) }
        }
        return traced
    }

    private func soundOrigin(_ id: String) async -> PostSoundOrigin? {
        if let known = soundOrigins[id] { return known }
        do {
            let origin = try await readSoundOrigin(PostID(id))
            if let origin { soundOrigins[id] = .some(origin) }
            return origin
        } catch FeedError.notFound {
            // No such post, or none this viewer may see: not asked again.
            soundOrigins[id] = .some(nil)
            return nil
        } catch {
            return nil
        }
    }

    private func readSoundOrigin(_ id: PostID) async throws -> PostSoundOrigin? {
        let post = try await fetchPost(id)
        guard let author = await fetchAuthor(id: post.authorID) else { return nil }
        let clip = post.attachments.first { $0.mimeType.hasPrefix("video/") }
        return PostSoundOrigin(
            postID: post.id, authorHandle: author.handle, url: clip?.url,
            artworkURL: (clip ?? post.attachments.first)?.thumbnailURL, allowsReuse: post.allowsSoundReuse != false
        )
    }
}
