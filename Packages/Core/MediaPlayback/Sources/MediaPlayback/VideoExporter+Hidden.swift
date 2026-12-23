import AVFoundation

extension VideoExporter {
    /// The most sound a file may hold unplayed and still be an ordinary one.
    ///
    /// ⚠️ **NEARLY EVERY VIDEO HIDES A LITTLE.** An AAC encoder writes one or two
    /// packets before the first sound, and the file's edit list skips them: 23 to
    /// 48 ms in every clip measured. A trim made by a copy leaves about as much,
    /// so under this the two cannot be told apart by the sound alone; its hidden
    /// pictures tell.
    static let ordinaryLeadIn: Double = 0.1

    /// Whether the clip at `url` holds film that playback never shows (#3145).
    ///
    /// Some apps trim a video by copying it: the pictures before the cut stay in
    /// the file, skipped by its edit list. Copied again as an uncut clip, it would
    /// publish them. This reads the file's own table of samples, never the
    /// pictures, so it costs nothing on a long clip.
    static func hidesFilm(at url: URL) async throws -> Bool {
        let asset = AVURLAsset(url: url)
        for track in try await asset.loadTracks(withMediaType: .video)
        where try await hidden(in: track).samples > 0 { return true }
        for track in try await asset.loadTracks(withMediaType: .audio)
        where try await hidden(in: track).seconds > ordinaryLeadIn { return true }
        return false
    }

    /// What `track` stores wholly outside the stretches its edit list plays. A
    /// picture shown even for an instant is not hidden.
    static func hidden(in track: AVAssetTrack) async throws -> (samples: Int, seconds: Double) {
        let played = try await track.load(.segments).filter { !$0.isEmpty }.map(\.timeMapping.source)
        // A file whose table cannot be read is not vouched for: all of it counts.
        guard let cursor = track.makeSampleCursorAtFirstSampleInDecodeOrder() else { return (1, .infinity) }
        var samples = 0
        var seconds: Double = 0
        repeat {
            let start = cursor.presentationTimeStamp
            let end = start + cursor.currentSampleDuration
            if !played.contains(where: { $0.start < end && start < $0.end }) {
                samples += 1
                seconds += (end - start).seconds
            }
        } while cursor.stepInDecodeOrder(byCount: 1) == 1
        return (samples, seconds)
    }
}
