import CoreModels
import Foundation
import MediaPlayback

/// A post in the making, as it is written on the device (#3106): a draft, the
/// silent copy taken while editing, and what a publish runs from (#3107).
///
/// ⚠️ ITS OWN TYPES, NEVER THE EDITOR'S. A field renamed in `MediaEdits`, or a
/// case removed from a filter, would silently make every draft on every phone
/// unreadable. What is stored is spelled here, by hand, and
/// `StoredPostEditsTests` reads `MediaEdits` with `Mirror` to fail when a field
/// is added there and forgotten here.
///
/// ⚠️ EVERY FIELD BUT THE VERSION CAN BE ABSENT. A new field is an optional
/// one, so a draft written before it still opens. The version moves only when
/// an old file would be read WRONG; `read(_:)` is then where the old shape is
/// turned into this one.
///
/// ⚠️ NAMES, NOT URLS, FOR FILES. The app's container moves with an update:
/// a stored path would point at nothing. `MediaDraftFolder` turns a name into
/// today's URL.
struct StoredPost: Codable, Equatable, Sendable {
    static let currentVersion = 1

    /// The screen the author was on.
    enum Step: String, Sendable { case camera, selection, editor, details }

    /// Absent is the first one.
    var version: Int? = StoredPost.currentVersion
    /// A `Step`; one this version does not know opens on the choice.
    var step: String?
    /// What was chosen, in carousel order.
    var items: [Item]?
    /// The camera's clips, while a take is being made.
    var take: Take?
    /// The sound the camera was opened with ("Use this sound").
    var presetSound: Song?
    /// The item the author picked as the cover; nil when they never did.
    var coverID: String?
    var title: String?
    var caption: String?
    var settings: Settings?
    /// Where the post stands on the map and the level others see it at, as
    /// "On the map" said it (#3102); nil before that row was reached. The exact
    /// point may be kept here: the draft never leaves the device (`PostPlace`).
    var place: PostPlaceChoice?
    /// The profile a text or voice post is by, when its page showed another
    /// than the active one.
    var author: String?
    /// The recording a voice post starts with (#3107).
    var voice: Voice?

    struct Voice: Codable, Equatable, Sendable {
        var file: String
        var seconds: Double
        var waveform: [UInt8]
    }

    struct Item: Codable, Equatable, Sendable {
        /// The Photos library's identifier, or the capture's.
        var id: String
        /// A clip's length; nil is a photograph.
        var videoSeconds: Double?
        /// The draft's own file, for a capture; nil is a library item, kept by
        /// reference.
        var file: String?
        /// Absent means untouched, as in the editor.
        var edits: Edits?
        /// Where a capture was shot: a post made later is still from there.
        var place: PostPlace?
    }

    struct Take: Codable, Equatable, Sendable {
        struct Clip: Codable, Equatable, Sendable {
            var file: String
            var seconds: Double
        }

        var clips: [Clip]
        /// `CaptureRatio` and `MediaFilter`, which the clips are handed to the
        /// editor with.
        var ratio: String?
        var filter: String?
    }

    struct Settings: Codable, Equatable, Sendable {
        var comments: String?
        var showsLikes: Bool?
        var showsReposts: Bool?
        var showsBookmarks: Bool?
        var allowsDownloads: Bool?
        var disclosesAI: Bool?
        var savesToPhotos: Bool?
    }

    struct Song: Codable, Equatable, Sendable {
        var file: String
        var title: String?
        var startSeconds: Double?
        var musicVolume: Double?
        var originalVolume: Double?
        /// The app's own sound it is, which the post names (#3113).
        var link: PostSoundLink?
    }
}

// MARK: - On disk

extension StoredPost {
    private struct Header: Decodable { var version: Int? }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        // An angle that is not a number would otherwise cost the whole draft.
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan"
        )
        return try encoder.encode(self)
    }

    /// Reads a post written by this version or an older one.
    static func read(_ data: Data) throws -> StoredPost {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan"
        )
        guard let header = try? decoder.decode(Header.self, from: data) else { throw DraftOpenError.unreadable }
        guard (header.version ?? 1) <= currentVersion else { throw DraftOpenError.fromNewerApp }
        do {
            var post = try decoder.decode(StoredPost.self, from: data)
            post.version = currentVersion
            return post
        } catch {
            throw DraftOpenError.unreadable
        }
    }
}

/// Why a draft cannot be opened, in words for its author.
enum DraftOpenError: LocalizedError, Equatable {
    case gone
    case unreadable
    case fromNewerApp
    case noPhotoAccess

    var errorDescription: String? {
        switch self {
        case .gone: "It isn't on this iPhone any more."
        case .unreadable: "Its content can't be read."
        case .fromNewerApp: "It was made with a newer version of the app. Update the app to open it."
        case .noPhotoAccess: "Allow access to your photos in Settings to open it."
        }
    }
}
