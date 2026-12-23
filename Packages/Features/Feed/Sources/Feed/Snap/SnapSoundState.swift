import CoreModels
import DesignSystem
import FeedInterface
import Foundation
import MediaPlayback
import PostSurfaces
import ThreadKit

/// The page's sound, without the screen: which sound a post is set to, what
/// its attribution and its sound bubble draw, whether its song may be heard,
/// whether the record turns, and what the sound sheet opens with.
///
/// No mute since #1931: the sound follows the device until a volume key
/// turns it on (`FeedSoundSession`). Low Power Mode, followed, is
/// `LowPowerMode`'s — process-wide, so READ through an injected closure: the
/// screen passes the real one (the default), tests their own, and no test
/// ever forces the shared answer.
///
/// The impure half — the audible surface and Picture in Picture (the playback
/// pool's wiring), the song player, the spin timer — is `SnapSoundPlayback`;
/// the screen keeps the sheet's presentation and every redraw.
///
/// Unit-tested without a screen (`SnapSoundStateTests`).
@MainActor
struct SnapSoundState {
    /// What the sound sheet opens with for a page.
    struct SheetInputs: Equatable {
        /// The sound the page is set to.
        var sound: PostSound
        /// The posts set to it, per section — empty when nobody can be asked.
        var rankings: PostSoundRankings
        /// The sound's original post, when known: the provider's answer, or —
        /// with nobody to ask — the page itself for a clip's own sound.
        var original: PostID?
        var authorHandle: String
        /// An original sound stands for the post it came from; a named song
        /// with no artwork keeps the sheet's neutral note rather than
        /// borrowing somebody's photo.
        var fallbackArtworkURL: URL?
        /// Whether a new post can be made with it (`offersUse(of:)`).
        var offersUseSound: Bool
    }

    /// See `FeedFeatureBuilder.soundProvider`.
    let provider: (any PostSoundProviding)?
    private let readsLowPowerMode: @MainActor () -> Bool

    init(
        provider: (any PostSoundProviding)?,
        lowPowerMode: @escaping @MainActor () -> Bool = { LowPowerMode.savesBattery }
    ) {
        self.provider = provider
        self.readsLowPowerMode = lowPowerMode
    }

    // MARK: - Which sound

    /// A carousel: a post of several pages (#1849). Its pages are its media;
    /// its sound is the POST's, one track across every page, and its clips
    /// play muted.
    static func isCarousel(_ model: FeedItemDisplayModel) -> Bool {
        !model.extraMedia.isEmpty
    }

    /// A post made of one clip: it is heard with that clip's own audio, from
    /// the clip's player.
    static func isSingleClip(_ model: FeedItemDisplayModel) -> Bool {
        model.mediaKind == .video && model.mediaURL != nil && !isCarousel(model)
    }

    /// The sound `model` is set to — ONE per post, whatever page is on screen
    /// (#1849): the provider's answer, or — with nobody to ask — a single
    /// clip's own "original sound", played from the clip itself when a player
    /// can open it. A carousel never takes a sound from one of its media.
    ///
    /// ⚠️ NIL FOR A TEXT POST, WHATEVER IT CARRIES (#1999, the owner
    /// 2026-11-01): a text post has no sound. One a server or a cache sends
    /// with an `audio_ref` is ignored, not played: no song, no track, no
    /// face, no sheet.
    func sound(for model: FeedItemDisplayModel) -> PostSound? {
        guard !Self.isText(model) else { return nil }
        if let known = provider?.sound(forPost: model.id) { return known }
        if let reused = Self.reusedSound(of: model) { return reused }
        guard Self.isSingleClip(model), let url = model.mediaURL else { return nil }
        return PostSound(
            id: "original-\(model.id.rawValue)", title: nil, artist: nil,
            previewURL: Self.isPlayable(url) ? url : nil, artworkURL: model.thumbnailURL, duration: nil,
            // An original sound is named by its own post (`PostSoundOrigin`).
            audioID: model.soundReference?.id ?? model.id.rawValue,
            allowsReuse: model.allowsSoundReuse != false
        )
    }

    /// The sound `model` took from another post (#3113), credited to whoever
    /// made it. When that post didn't answer, a single clip is still heard, and
    /// its sound is said to be another's rather than its author's own.
    private static func reusedSound(of model: FeedItemDisplayModel) -> PostSound? {
        guard let reference = model.soundReference, reference.origin == .reused else { return nil }
        guard let origin = model.soundOrigin else {
            guard isSingleClip(model), let url = model.mediaURL else { return nil }
            return PostSound(
                id: reference.id, title: "Sound from another post", artist: nil,
                previewURL: isPlayable(url) ? url : nil, artworkURL: nil, duration: nil,
                audioID: reference.id, allowsReuse: false
            )
        }
        return PostSound(
            id: reference.id, title: nil, artist: "@" + origin.authorHandle,
            previewURL: origin.url.flatMap { isPlayable($0) ? $0 : nil }, artworkURL: origin.artworkURL,
            duration: nil, audioID: reference.id, allowsReuse: origin.allowsReuse
        )
    }

    private static func isPlayable(_ url: URL) -> Bool {
        url.isFileURL || ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    /// Whether "Use this sound" is offered (#3113): its author lets others use
    /// it, a post can name it, and it is a file, here or to be fetched. ⚠️ Not a
    /// stream: nothing can be laid under a clip from one.
    static func offersUse(of sound: PostSound) -> Bool {
        guard sound.allowsReuse, sound.audioID != nil, let url = sound.previewURL else { return false }
        return !MediaSaver.isStream(url)
    }

    /// Whether a clip of `model` is heard through its own player: a single
    /// clip only. A carousel's clips are muted: the post's track is its only
    /// sound (#1849).
    static func clipIsHeard(in model: FeedItemDisplayModel) -> Bool {
        !isCarousel(model)
    }

    // MARK: - What it draws

    /// The attribution's second line: the track, or the author's original
    /// sound. Nil for a post with nothing to hear.
    static func line(for sound: PostSound?, of model: FeedItemDisplayModel) -> String? {
        guard let sound else { return nil }
        guard let title = sound.title else {
            return "Original sound · \(sound.artist ?? "@\(handle(of: model))")"
        }
        return [title, sound.artist].compactMap { $0 }.joined(separator: " · ")
    }

    /// The author's handle without its "@", the author's name otherwise.
    static func handle(of model: FeedItemDisplayModel) -> String {
        model.handleText.isEmpty ? model.authorName : String(model.handleText.dropFirst())
    }

    /// The cover that is the SOUND's — its artwork, a note for a song that has
    /// none, and the post's own picture only for a sound with neither.
    static func cover(for sound: PostSound?) -> SnapMediaAttributionView.Cover {
        switch (sound?.artworkURL, sound?.isOriginal) {
        case (let artwork?, _): .artwork(artwork)
        case (nil, false): .note
        default: .post
        }
    }

    /// What the attribution draws for `model`: the sound's line, and its cover.
    func attribution(
        for model: FeedItemDisplayModel
    ) -> (sound: SnapMediaAttributionView.SoundCredit, cover: SnapMediaAttributionView.Cover) {
        let postSound = sound(for: model)
        return (Self.line(for: postSound, of: model).map { .sound($0) } ?? .none, Self.cover(for: postSound))
    }

    /// What the sound bubble and the composer's rail slot draw for `model`
    /// (#671): the sound's cover — and for a MEDIA post
    /// with no sound, a greyed `music.note.slash` that keeps the slot (#683).
    ///
    /// ⚠️ NIL FOR A TEXT POST (#1999): a text post has no sound, so it has
    /// no sound slot. It used to keep one when it carried a song (#1790).
    func face(for model: FeedItemDisplayModel) -> SnapSoundFace? {
        guard !Self.isText(model) else { return nil }
        let postSound = sound(for: model)
        return SnapSoundFace(
            coverURL: SnapMediaAttributionView.coverURL(for: model, cover: Self.cover(for: postSound)),
            isAvailable: postSound != nil
        )
    }

    /// A text post: no picture, no clip — the page draws it as a card.
    static func isText(_ model: FeedItemDisplayModel) -> Bool {
        model.mediaURL == nil && model.extraMedia.isEmpty
    }

    // MARK: - What is heard

    /// The track the feed's song player plays for `model` — the post's sound
    /// heard OUTSIDE a clip's own player — or nil.
    /// - **A carousel** (#1849): the post's sound, on every page, pictures and
    ///   clips alike. ⚠️ Low Power Mode, followed, does NOT silence it (the
    ///   owner, 2026-10-28): it is the post's sound, as a clip's own is.
    /// - **A single clip**: nil. Its sound is its own player's.
    /// - **A text post**: nil (#1999).
    /// - **A photograph**: its song, and ⚠️ NOTHING IN LOW POWER
    ///   MODE, FOLLOWED (#580, #1808): a clip there does not start on its own,
    ///   and a photograph's song is the same thing without a picture.
    func song(for model: FeedItemDisplayModel) -> URL? {
        if Self.isCarousel(model) {
            return sound(for: model)?.previewURL
        }
        guard Self.pageSongPlays(lowPowerMode: readsLowPowerMode()),
              model.mediaKind != .video
        else { return nil }
        return sound(for: model)?.previewURL
    }

    /// Whether `model` carries a track the song player plays when heard — a
    /// carousel's sound or a photograph's song. A single
    /// clip's sound is its own player's (#1875).
    func hasTrack(for model: FeedItemDisplayModel) -> Bool {
        guard sound(for: model)?.previewURL != nil else { return false }
        return Self.isCarousel(model) || model.mediaKind != .video
    }

    /// Whether the post PLAYS — what the sound's record turns for (#1148): a
    /// clip running or the track playing, on screen. Whether the device lets
    /// it be heard is the session's (#1931): the record turns on silent too.
    /// Pure, for tests.
    static func postPlays(onScreen: Bool, clipAdvancing: Bool, songPlaying: Bool) -> Bool {
        onScreen && (clipAdvancing || songPlaying)
    }

    /// Whether a page's song may play at all: Low Power Mode not followed
    /// (#580, #1808).
    static func pageSongPlays(lowPowerMode: Bool) -> Bool {
        !lowPowerMode
    }

    // MARK: - The sound sheet

    /// What the sound sheet opens with for `model`; nil for a page with
    /// nothing to hear.
    ///
    /// The sheet lists EVERY post set to this sound, not only this feed's
    /// (`SoundSheetSections`): popular — only when the provider gives the
    /// sound one; the sound's original post first when it is a media
    /// post, then the page it was opened from — then recent: every post
    /// the popular row does not show, newest first.
    func sheetInputs(for model: FeedItemDisplayModel) -> SheetInputs? {
        guard let postSound = sound(for: model) else { return nil }
        let ranked = provider?.rankings(using: postSound) ?? .empty
        // With nobody to ask, a single clip's own sound (`sound(for:)`) is
        // this page's: it is its own original.
        let original = provider?.originalPostID(of: postSound)
            ?? (postSound.id == "original-\(model.id.rawValue)" ? model.id : model.soundOrigin?.postID)
        return SheetInputs(
            sound: postSound,
            rankings: ranked,
            original: original,
            authorHandle: Self.handle(of: model),
            fallbackArtworkURL: postSound.isOriginal ? (model.thumbnailURL ?? model.avatarURL) : nil,
            offersUseSound: Self.offersUse(of: postSound)
        )
    }
}
