import AVFoundation

extension VideoExporter.Film {
    /// Whether the author left some of the clip out: nothing of that part may
    /// be in the file.
    var isCut: Bool { !plan.segments.isEmpty }
}

extension VideoExporter {
    /// Has `session` encode a cut film again, picture and sound, so that its file
    /// holds the kept part and nothing else (#3144). The same goes for a clip that
    /// came with hidden film of its own (`hidesFilm`, #3145).
    ///
    /// ⚠️ **A SESSION COPIES WHAT IT CAN, EVEN UNDER A PRESET THAT ENCODES.** It
    /// keeps the samples of an H.264 clip light enough for the preset, and of AAC
    /// sound beside any picture. A copy starts at a key frame, so a trimmed file
    /// held up to a second or more of the pictures BEFORE the cut and one after
    /// it, and about 50 ms of the sound. Players skip them (an edit list), and
    /// anyone with the file can read them.
    ///
    /// ⚠️ **NO SETTING ASKS FOR AN ENCODE; HAVING SOMETHING TO DRAW OR TO MIX
    /// FORCES ONE.** So the picture goes through a composition that draws it as it
    /// is, and the sound through a mix that leaves its level alone. A mix that
    /// states no level at all is ignored: the sound is still copied.
    ///
    /// Any other film is still copied: it hides nothing, and it leaves faster
    /// and as good as it was shot.
    static func encodeAgain(_ film: Film, in session: AVAssetExportSession) async throws {
        guard film.isEncodedAgain else { return }
        if session.videoComposition == nil, let picture = try await pictureToCopy(of: film) {
            session.videoComposition = try await drawnAsItIs(picture, of: film.asset)
        }
        if session.audioMix == nil {
            session.audioMix = try await levelMix(for: film)
        }
    }

    /// The picture a session may copy, or nil. Its presets write H.264, so any
    /// other codec is always encoded, and so is a picture that has to shrink:
    /// those are not drawn, which at 4K costs memory.
    private static func pictureToCopy(of film: Film) async throws -> AVAssetTrack? {
        guard let track = try await film.asset.loadTracks(withMediaType: .video).first else { return nil }
        let (formats, size) = try await track.load(.formatDescriptions, .naturalSize)
        guard formats.contains(where: { $0.mediaSubType == .h264 }) else { return nil }
        if let longest = film.plan.longestSide, max(size.width, size.height) > longest { return nil }
        return track
    }

    /// A composition that draws `picture` upright, at its size and at its own
    /// moments, and changes nothing else.
    ///
    /// ⚠️ **NOT `videoComposition(withPropertiesOf:)`**: over an edited film it
    /// takes the stored size and drops the turn, so a clip shot upright and cut
    /// in the middle came out lying on its side.
    private static func drawnAsItIs(
        _ picture: AVAssetTrack, of asset: AVAsset
    ) async throws -> AVVideoComposition {
        let (size, turn, shortestFrame) = try await picture.load(
            .naturalSize, .preferredTransform, .minFrameDuration
        )
        let bounds = CGRect(origin: .zero, size: size).applying(turn)
        var layer = AVVideoCompositionLayerInstruction.Configuration(assetTrack: picture)
        layer.setTransform(
            turn.concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY)), at: .zero
        )
        var whole = AVVideoCompositionInstruction.Configuration()
        whole.timeRange = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
        whole.layerInstructions = [AVVideoCompositionLayerInstruction(configuration: layer)]
        var drawing = AVVideoComposition.Configuration()
        drawing.instructions = [AVVideoCompositionInstruction(configuration: whole)]
        drawing.renderSize = CGSize(width: abs(bounds.width).rounded(), height: abs(bounds.height).rounded())
        let hasShortest = shortestFrame.isNumeric && shortestFrame > .zero
        drawing.frameDuration = hasShortest ? shortestFrame : CMTime(value: 1, timescale: 30)
        drawing.sourceTrackIDForFrameTiming = picture.trackID
        return AVVideoComposition(configuration: drawing)
    }

    /// The film's own sound at its own level; nil where nothing can be copied:
    /// a silent film, or one with a piece at another speed, whose sound is always
    /// made anew and must never be given a level (`soundSteps`).
    private static func levelMix(for film: Film) async throws -> AVAudioMix? {
        guard film.plan.segments.allSatisfy(\.isAsShot) else { return nil }
        let tracks = try await film.asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = tracks.map { track in
            let level = AVMutableAudioMixInputParameters(track: track)
            level.setVolume(1, at: .zero)
            return level
        }
        return mix
    }
}
