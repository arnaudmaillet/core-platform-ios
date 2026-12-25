import CoreModels
import Foundation
import MediaPlayback

/// A file of a post, on the server already (#3158), and what the post says of
/// it.
public struct SentFile: Codable, Equatable, Sendable {
    let assetID: String
    /// Where it is delivered from.
    var url: URL
    let mimeType: String
    let pixelWidth: Int
    let pixelHeight: Int
    let byteSize: UInt64
}

/// What a post remembers of its files from one try to the next, in this process
/// or a later one (#3158): those the server has, and the videos made ready for
/// it. Each is known by its upload key, so a file changed since is another one.
///
/// ⚠️ TOLD AS EACH FILE ARRIVES, AND ON THE DISK BEFORE IT RETURNS: the app may
/// be killed the instant after.
public protocol PostFileMemory: Sendable {
    /// The file sent under `key`, as far as this phone knows: whether the
    /// server still has it is the server's to say.
    func sentFile(for key: String) async -> SentFile?
    func keep(_ file: SentFile, for key: String) async
    /// The server has it no longer.
    func forgetSentFile(for key: String) async
    /// What each file of the post weighs, by its key: how far a later try
    /// starts from.
    func keepSizes(_ sizes: [String: UInt64]) async

    /// The video made ready under `key`, if its file is still there.
    func film(for key: String) async -> ExportedVideo?
    /// Takes a video just made ready; the same one is returned, wherever its
    /// file now is.
    func keep(_ film: ExportedVideo, for key: String) async -> ExportedVideo
}

/// The server took back a file it had confirmed, and refused the post over it:
/// the post goes again, with every file sent anew.
struct PostFilesGone: Error {}
