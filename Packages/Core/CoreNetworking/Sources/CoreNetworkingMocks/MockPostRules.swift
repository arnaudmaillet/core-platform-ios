import Connect
import CoreContracts
import Foundation

/// What post.v1 refuses of a post's caption and attachments, when it is created
/// and when it is edited, with its own codes (#3134). Read in the service's
/// source (`post.rs`, `caption.rs`, `create_post.rs`), 2026-12-23.
///
/// ⚠️ **THE SERVER'S NUMBERS, WRITTEN HERE AGAIN ON PURPOSE.** The app has its
/// own (`PostLimits`) and a test compares them: read from the app, they would
/// agree with it whatever it said.
///
/// ⚠️ **KINDER THAN THE FLEET IN TWO PLACES, BOTH ASKED IN
/// arnaudmaillet/core-platform-backend#1017** (dev/BACKEND_GAPS.md, 28):
/// - a carousel of ONE PHOTO is accepted: a single photo has no kind the server
///   takes and reads back as a photo. One video in a carousel is refused;
/// - a clip's length is never a reason: the server refuses one over 15 seconds
///   in a carousel when the request says its length (PST-2003).
public enum MockPostRules {
    public static let carouselItems = 2...10
    public static let captionScalars = 2_200
    public static let mentions = 20

    static func refusal(
        kind: Post_V1_PostKind, caption: String, attachments: [Post_V1_MediaAttachmentInput], author: String
    ) -> ConnectError? {
        if caption.unicodeScalars.count > captionScalars {
            return refusal("PST-9004: caption must be at most \(captionScalars) characters")
        }
        if attachments.contains(where: { $0.width == 0 || $0.height == 0 }) {
            return refusal("PST-3004: Attachment dimensions must be greater than zero.")
        }
        // A single video's post is read by its first attachment alone, and an
        // edit that sends none erases it.
        let checked: [Post_V1_MediaAttachmentInput]
        switch kind {
        case .carousel:
            let isOnePhoto = attachments.count == 1 && !isVideo(attachments[0])
            if attachments.count < carouselItems.lowerBound, !isOnePhoto {
                return refusal("PST-2001: A carousel must contain at least \(carouselItems.lowerBound) items.")
            }
            if attachments.count > carouselItems.upperBound {
                return refusal("PST-2002: A carousel can contain at most \(carouselItems.upperBound) items.")
            }
            checked = attachments
        case .mainVideo:
            checked = Array(attachments.prefix(1))
        default:
            checked = []
        }
        if checked.contains(where: { isVideo($0) && $0.thumbnailURL.isEmpty }) {
            return refusal("PST-3001: Video attachments require a thumbnail URL.")
        }
        if Set(mentionedProfiles(in: caption)).subtracting([author]).count > mentions {
            return refusal("PST-9004: caption must mention at most \(mentions) profiles")
        }
        return nil
    }

    /// The profiles a caption mentions, each once, in order: only the links
    /// count (`[@handle](profile:<id>)`), as the server reads them. A bare
    /// `@handle` mentions nobody.
    ///
    /// The mock's ids are its own ("prof-7"), so any id does where the server
    /// wants a UUID.
    public static func mentionedProfiles(in caption: String) -> [String] {
        var found: [String] = []
        var rest = caption[...]
        while let link = rest.range(of: "](profile:") {
            rest = rest[link.upperBound...]
            guard let end = rest.firstIndex(of: ")") else { break }
            let id = String(rest[..<end])
            if !id.isEmpty, !found.contains(id) { found.append(id) }
            rest = rest[end...]
        }
        return found
    }

    private static func isVideo(_ attachment: Post_V1_MediaAttachmentInput) -> Bool {
        attachment.mimeType.hasPrefix("video/")
    }

    /// Every one of these is a 422 on the wire.
    private static func refusal(_ message: String) -> ConnectError {
        ConnectError(code: .invalidArgument, message: message)
    }
}
