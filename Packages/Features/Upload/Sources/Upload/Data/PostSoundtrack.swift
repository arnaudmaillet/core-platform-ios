import MediaPlayback

/// The one sound a post is set to (#3113), and which posts can hold which.
///
/// ⚠️ **ONE SOUND PER POST, WRITTEN ON EVERY PIECE.** Each piece's edits carry the
/// post's sound, so whatever plays or exports a piece finds it there; they never
/// disagree, since `MediaEditSession` writes a change of it on them all.
///
/// Two ways a post carries it, by what it is made of:
/// - **One video**: the sound is in the file, at the level and from the start the
///   author chose, over the video's own. A song from the author's files or a
///   sound of the app's, either way.
/// - **Photographs, or several pieces**: the post NAMES the sound (`audio_ref`) and
///   the reader plays it across every page. So it has to be one the app can name,
///   and it plays whole, from its start: the link says nothing of a start or a
///   level.
enum PostSoundtrack {
    /// Whether a post of `items` holds its sound in its file.
    static func isInTheFile(of items: [MediaLibraryItem]) -> Bool {
        items.count == 1 && items[0].isVideo
    }

    /// Whether a post of `items` can carry `song` at all.
    static func holds(_ song: VideoSoundtrack, for items: [MediaLibraryItem]) -> Bool {
        isInTheFile(of: items) || song.link != nil
    }

    /// `song` as a post of `items` plays it.
    static func laid(_ song: VideoSoundtrack, for items: [MediaLibraryItem]) -> VideoSoundtrack {
        isInTheFile(of: items) ? song : across(song)
    }

    /// `song` played across several pages, or over a photograph.
    private static func across(_ song: VideoSoundtrack) -> VideoSoundtrack {
        var across = song
        across.startSeconds = 0
        across.musicVolume = 1
        // A collection's clips play muted under the post's sound (#1849): the
        // editor is heard as the reader will be.
        across.originalVolume = 0
        return across
    }

    /// `edits`, with the sound chosen before the media (the camera's) on every
    /// piece. As they are without one, or with one this post cannot hold.
    static func laying(
        _ song: VideoSoundtrack?, on items: [MediaLibraryItem], over edits: [String: MediaEdits] = [:]
    ) -> [String: MediaEdits] {
        guard let song, holds(song, for: items) else { return edits }
        var laid = edits
        for item in items {
            laid[item.id, default: .untouched].soundtrack = self.laid(song, for: items)
        }
        return laid
    }

    /// `edits` for a post of `items`, as they are now that the choice may have
    /// changed (a draft keeps every edit, #3106): the sound its pieces have, or
    /// `opening`, the camera's, goes on them all. One this post cannot hold
    /// leaves them.
    ///
    /// ⚠️ BACK FROM SEVERAL PIECES TO ONE VIDEO, THE CAMERA'S SOUND IS LAID AGAIN.
    /// The collection wrote its own start and levels on it (`across`): kept, they
    /// would mute the video's own sound and forget where it was filmed from. The
    /// piece taken out, whose edits stay, is what tells it from an author who
    /// muted their video themselves.
    static func settled(
        _ edits: [String: MediaEdits], for items: [MediaLibraryItem], opening: VideoSoundtrack? = nil
    ) -> [String: MediaEdits] {
        let found = sound(in: edits, of: items).flatMap { holds($0, for: items) ? $0 : nil }
        let ids = Set(items.map(\.id))
        let wasShared = edits.contains { id, edit in !ids.contains(id) && edit.soundtrack == found }
        let isTheCollections = isInTheFile(of: items) && wasShared && found == opening.map(across)
        let song = isTheCollections ? opening : found
        var bare = edits
        for id in ids {
            bare[id]?.soundtrack = nil
            if bare[id]?.isUntouched == true { bare[id] = nil }
        }
        return laying(song ?? opening, on: items, over: bare)
    }

    /// The sound a post with these edits is set to.
    static func sound(in edits: [String: MediaEdits]) -> VideoSoundtrack? {
        edits.values.lazy.compactMap(\.soundtrack).first
    }

    /// The same, of a post of `items`: a draft's edits hold more than its pieces.
    static func sound(in edits: [String: MediaEdits], of items: [MediaLibraryItem]) -> VideoSoundtrack? {
        items.lazy.compactMap { edits[$0.id]?.soundtrack }.first
    }
}
