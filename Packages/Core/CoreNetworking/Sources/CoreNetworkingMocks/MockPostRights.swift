import CoreContracts
import CoreModels
import CoreNetworking
import Foundation

/// What a reader may do with a post, as post.v1 tells them (#3111):
/// `downloads_disabled` for anyone but the author when the author's
/// interaction settings turn downloads off (backend #809), and the sound the
/// post is linked to (`audio_ref`).
public final class MockPostRights: @unchecked Sendable {
    /// Authors who keep their posts from being saved, so both answers are on
    /// the first screens without any setup.
    public static let authorsRefusingSaves = ["prof-3", "prof-10"]

    /// The settings some authors start with. prof-13 takes comments from its
    /// followers only (#404).
    static let seededInteractionSettings: [String: Profile_V1_InteractionSettings] = {
        var seeded: [String: Profile_V1_InteractionSettings] = [:]
        for author in authorsRefusingSaves {
            var settings = MockSocialServices.defaultInteractionSettings
            settings.allowDownloads = false
            seeded[author] = settings
        }
        var followersOnly = MockSocialServices.defaultInteractionSettings
        followersOnly.comments = .followers
        seeded["prof-13"] = followersOnly
        return seeded
    }()

    private let lock = NSLock()
    private var sounds: (@Sendable (_ postID: String) -> PostSoundReference?)?

    init() {}

    /// Which sound each seeded post names: the composition's, which knows the
    /// corpus's sounds. Without it, no seeded post names any.
    public func setSounds(_ sounds: @escaping @Sendable (_ postID: String) -> PostSoundReference?) {
        lock.withLock { self.sounds = sounds }
    }

    func applied(to view: Post_V1_PostView, readers: [String], allowsSaving: Bool) -> Post_V1_PostView {
        var view = view
        view.downloadsDisabled = !allowsSaving && !readers.contains(view.profileID)
        if !view.hasAudioRef, let sound = lock.withLock({ sounds })?(view.postID) {
            view.audioRef = PostSoundWire.message(for: sound)
        }
        return view
    }
}
