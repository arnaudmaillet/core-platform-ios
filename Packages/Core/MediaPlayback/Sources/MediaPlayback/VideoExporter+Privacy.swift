import AVFoundation

extension VideoExporter {
    /// The file a session writes for an upload: an MP4 that opens before it has
    /// all arrived, and that says nothing about who shot it, where, when or
    /// with what (#3099).
    ///
    /// ⚠️ **A SESSION COPIES THE SOURCE'S METADATA UNLESS IT IS TOLD NOT TO.**
    /// A phone writes the position of a video, to a few metres, into the file.
    /// A clip nobody cut went out through a session over the file itself
    /// (`exportsTheFileItself`), and the MP4 it wrote still held that position. A
    /// composition carries none, but this is said on every path all the same: no
    /// route added later has to remember it.
    ///
    /// ⚠️ **TWO SETTINGS, BECAUSE NEITHER IS ENOUGH** (measured on a clip holding
    /// all of it):
    /// - `forSharing()` takes out the positions, wherever they are: the film's
    ///   own, its tracks', and a track of timed positions. It KEEPS the moment of
    ///   the shot.
    /// - `metadata` replaces what the film says of itself, the moment of the shot
    ///   included. An empty list reads as "none given", and the session then
    ///   copies the source's; so the list holds one date with nothing in it,
    ///   which writes nothing.
    static func writeForUpload(_ session: AVAssetExportSession) {
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.metadataItemFilter = .forSharing()
        let noDate = AVMutableMetadataItem()
        noDate.identifier = .commonIdentifierCreationDate
        noDate.value = "" as NSString
        session.metadata = [noDate]
    }

    /// Whether `plan` is exported from the author's own file, rather than from a
    /// composition its pieces are laid into: as shot, trimmed, or uncut under a
    /// crop, a look or overlays.
    ///
    /// Those exports said where and when the clip was shot until #3099, and the
    /// author's copy in Photos took its place and its date from them.
    public static func exportsTheFileItself(_ plan: VideoExportPlan) -> Bool {
        !needsComposition(for: plan) || (plan.segments.isEmpty && plan.soundtrack == nil)
    }
}
