import AVFoundation

extension VideoExporter {
    /// The session that writes `film` with `preset`: what is drawn and heard, and
    /// the stretch of the film it covers. A session exports once, so a second
    /// try asks for another.
    static func session(for film: Film, preset: String) async throws -> AVAssetExportSession {
        guard let session = AVAssetExportSession(asset: film.asset, presetName: preset) else {
            throw VideoExportError.exportFailed
        }
        session.videoComposition = film.arranged?.videoComposition
        session.audioMix = film.arranged?.audioMix
        session.outputURL = film.output
        // MP4, and nothing in it of who, where or when (#3099).
        writeForUpload(session)
        // ⚠️ **PITCH IS SPECTRAL BY DEFAULT, WHICH IS WHAT A SPEED CHANGE WANTS**
        // — a voice sped up keeps its pitch instead of turning into a chipmunk.
        // Stated rather than left implicit because it is one algorithm for the
        // WHOLE export: a timeline mixing 0.5x and 2x gets one treatment, not one
        // per piece.
        session.audioTimePitchAlgorithm = .spectral
        // ⚠️ **ASSIGNED ONLY WHEN THERE IS ONE, AND NEVER OVER A COMPOSITION.**
        // The composition already holds only the film that is kept; a range on
        // top of it would cut the cut. Setting a range that happens to cover the
        // whole clip is also not the same as setting none: a film with a range is
        // encoded again (`encodeAgain`), and every untouched video would pay for a
        // feature it is not using.
        if film.arranged == nil, let only = film.plan.segments.first {
            session.timeRange = CMTimeRange(
                start: CMTime(seconds: only.start, preferredTimescale: 600),
                end: CMTime(seconds: only.end, preferredTimescale: 600)
            )
        } else if let arranged = film.arranged {
            // ⚠️ **A COMPOSITION IS BOUND TO ITS OWN LENGTH — WHICH CUTS NONE OF
            // ITS FILM, AND ENDS THE SOUND WITH THE PICTURES.** The time-pitch
            // pass hands a rated piece's sound back with a tail past the end of
            // its edit, and unbound the writer kept it: a 0.5x piece ending the
            // film published 160–165ms of silence after the last picture (and a
            // plain rated export 35–55ms), which a looping feed holds on a still
            // frame every time round.
            session.timeRange = CMTimeRange(start: .zero, duration: try await arranged.asset.load(.duration))
        }
        // Nothing of what the author cut goes into the file (#3144).
        try await encodeAgain(film, in: session)
        return session
    }
}
