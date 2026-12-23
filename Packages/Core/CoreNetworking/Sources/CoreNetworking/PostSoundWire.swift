import CoreContracts
import CoreModels

/// How a post's link to a sound travels: `post.v1.AudioReference`, read and
/// written in one place.
public enum PostSoundWire {
    /// The link `view` carries. Nil when it names none, and when it names one
    /// without saying whose it is: the server treats that as no link too.
    public static func reference(in view: Post_V1_PostView) -> PostSoundReference? {
        view.hasAudioRef ? reference(from: view.audioRef) : nil
    }

    public static func reference(from message: Post_V1_AudioReference) -> PostSoundReference? {
        guard !message.audioID.isEmpty else { return nil }
        switch message.audioKind {
        case .originalSound: return PostSoundReference(id: message.audioID, origin: .original)
        case .reused: return PostSoundReference(id: message.audioID, origin: .reused)
        case .unspecified, .UNRECOGNIZED: return nil
        }
    }

    public static func message(for reference: PostSoundReference) -> Post_V1_AudioReference {
        var message = Post_V1_AudioReference()
        message.audioID = reference.id
        message.audioKind = switch reference.origin {
        case .original: .originalSound
        case .reused: .reused
        }
        return message
    }
}
