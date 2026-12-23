import CoreContracts
import CoreModels
import CoreNetworking
import Foundation

/// What a reader may do with a post, as post.v1 tells them (#3111):
/// `downloads_disabled` for anyone but the author when the author's
/// interaction settings turn downloads off (backend #809), the sound the post is
/// linked to (`audio_ref`), and whether others may use its own (#3113).
///
/// ⚠️ `allow_sound_reuse` IS SERVED RESOLVED HERE, AND THE FLEET SERVES IT RAW:
/// there, a post that follows its author's default leaves it unset, and a reader
/// cannot tell what that default is. Both refuse the post made with it
/// (PST-1008, `mayUseSound`).
public final class MockPostRights: @unchecked Sendable {
    /// Authors who keep their posts from being saved, so both answers are on
    /// the first screens without any setup.
    public static let authorsRefusingSaves = ["prof-3", "prof-10"]
    /// Authors whose sounds are theirs alone (#3113).
    public static let authorsKeepingTheirSounds = ["prof-4"]

    /// The settings some authors start with. prof-13 takes comments from its
    /// followers only (#404).
    static let seededInteractionSettings: [String: Profile_V1_InteractionSettings] = {
        var seeded: [String: Profile_V1_InteractionSettings] = [:]
        for author in authorsRefusingSaves {
            var settings = MockSocialServices.defaultInteractionSettings
            settings.allowDownloads = false
            seeded[author] = settings
        }
        for author in authorsKeepingTheirSounds {
            var settings = MockSocialServices.defaultInteractionSettings
            settings.allowSoundReuse = false
            seeded[author] = settings
        }
        var followersOnly = MockSocialServices.defaultInteractionSettings
        followersOnly.comments = .followers
        seeded["prof-13"] = followersOnly
        return seeded
    }()

    private let lock = NSLock()
    private var sounds: (@Sendable (_ postID: String) -> PostSoundReference?)?
    private var authored: (@Sendable (_ postID: String) -> PostSoundReference?)?

    init() {}

    /// Which sound a post made in this session was created with.
    func setAuthoredSounds(_ authored: @escaping @Sendable (_ postID: String) -> PostSoundReference?) {
        lock.withLock { self.authored = authored }
    }

    /// Which sound each seeded post names: the composition's, which knows the
    /// corpus's sounds. Without it, no seeded post names any.
    public func setSounds(_ sounds: @escaping @Sendable (_ postID: String) -> PostSoundReference?) {
        lock.withLock { self.sounds = sounds }
    }

    func applied(
        to view: Post_V1_PostView, readers: [String], settings: Profile_V1_InteractionSettings
    ) -> Post_V1_PostView {
        var view = view
        let isOwn = readers.contains(view.profileID)
        view.downloadsDisabled = !settings.allowDownloads && !isOwn
        if !settings.allowSoundReuse, !isOwn { view.allowSoundReuse = false }
        let (authored, sounds) = lock.withLock { (self.authored, self.sounds) }
        if !view.hasAudioRef, let sound = authored?(view.postID) ?? sounds?(view.postID) {
            view.audioRef = PostSoundWire.message(for: sound)
        }
        return view
    }
}

extension MockSocialServices {
    /// Whether `author` may make a post with the sound `audioID` names (backend
    /// #669): their own, one of an author who lets others use it, or one that is
    /// no post's (a track).
    public func mayUseSound(_ audioID: String, by author: String) -> Bool {
        guard let owner = self.author(ofPost: audioID), owner != author else { return true }
        return storedInteractionSettings(for: owner).allowSoundReuse
    }
}
