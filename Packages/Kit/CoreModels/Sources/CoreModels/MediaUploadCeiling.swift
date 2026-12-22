/// The largest files the backend takes: media.v1's own ceilings
/// (`MediaKind::max_bytes`), which it checks when an upload is asked for and
/// again once the bytes are in.
///
/// ⚠️ **ONE PLACE, READ BY WHO WRITES THE FILE AND BY WHO REFUSES IT.** The video
/// export keeps its file under `video` (#3114, the owner 2026-12-22: a long
/// video stays 1080p at a lower bit rate), and the mock media service refuses
/// what is over. On the server the ticket says its own ceiling, and the upload
/// transport holds to that one.
public enum MediaUploadCeiling {
    /// A post's picture: 25 MiB.
    public static let picture: UInt64 = 25 * 1_024 * 1_024
    /// A video: 200 MiB.
    public static let video: UInt64 = 200 * 1_024 * 1_024
}
