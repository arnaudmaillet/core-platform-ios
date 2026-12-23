import AVFoundation
import OSLog

/// How heavy an exported file may be, and what that asks of the encoder
/// (#3114): a long video stays at its size in pixels and gets a lower bit rate,
/// so three minutes of 1080p fit under what the backend takes.
struct VideoFileBudget: Sendable, Equatable {
    /// What the file may never pass.
    let ceiling: UInt64

    /// What the encoder is asked for: 5 % under the ceiling, for the container
    /// and for an encoder that lands a little over what it is asked.
    var aim: UInt64 { ceiling / 20 * 19 }

    /// Bits a second no preset writes: the 1080p one was measured from 11 to 17
    /// million, the most at 60 frames a second.
    static let fastestRate: Double = 25_000_000

    /// The least a second of film gets, for each pixel of its picture: about 4
    /// million bits a second at 1080p. Under it the picture falls apart, and the
    /// film is refused rather than published like that.
    static let leastBitsPerPixel: Double = 2

    /// What to hold a film of `seconds` to, or nil for one that fits at any
    /// rate: a short clip is exported as if there were no ceiling.
    func limit(forSeconds seconds: Double) -> UInt64? {
        seconds * Self.fastestRate / 8 > Double(aim) ? aim : nil
    }

    /// The longest film of `pixels` that still gets a decent picture.
    func longestSeconds(forPixels pixels: Double) -> Double {
        Double(aim) * 8 / (Self.leastBitsPerPixel * max(pixels, 1))
    }
}

extension VideoExportError {
    /// What the author is told, for a refusal they can do something about; nil
    /// for a failure that has no words of its own.
    public var advice: String? {
        switch self {
        case .tooLong(let seconds):
            let inMinutes = seconds >= 60
            let count = inMinutes ? seconds / 60 : max(seconds, 1)
            let unit = inMinutes ? "minute" : "second"
            let length = "\(count) \(unit)\(count == 1 ? "" : "s")"
            return "This video is too long to upload. Trim it to \(length) or less."
        case .tooHeavy: return "This video is too large to upload. Trim it and try again."
        case .unreadable, .exportFailed, .noVideoTrack: return nil
        }
    }
}

extension VideoExporter {
    /// One plan's film, and where its file is written.
    ///
    /// ⚠️ **NOT SENDABLE**, for `Arrangement`'s reason: made and used in the one
    /// task that exports it.
    struct Film {
        let asset: AVAsset
        let arranged: Arrangement?
        let plan: VideoExportPlan
        let output: URL
        /// Whether a copy would publish film nobody is meant to see: what the
        /// author cut, or what the clip already hid. Set by `write`.
        var isEncodedAgain = false
    }

    private static let budgetLog = Logger(subsystem: "cn.wynn.core-platform-ios", category: "video-export")

    /// Writes `film` with `preset`, whole and never over the budget. `progress`
    /// hears each try from its start (`run`): a file written again starts over.
    ///
    /// ⚠️ **`fileLengthLimit` IS A BIT RATE, NOT A CUT — AND THAT IS CHECKED.**
    /// Measured on five seconds of noise at 1080p: asked for 9, 6, 4 or 2 million
    /// bits a second, the session writes about that and every second of the film,
    /// up to a fifth over what it was asked. Its documentation allows the other
    /// reading, an export that stops at the limit, so a file held to a limit is
    /// measured before it is handed over: one that lost its end is refused.
    ///
    /// ⚠️ **A FILE THAT STILL COMES OUT TOO HEAVY IS WRITTEN AGAIN**, asked for less
    /// by as much as it was over. After two files held to a limit it is refused:
    /// some pictures an encoder can not make lighter (every pixel at random). This is also what takes a passthrough:
    /// it copies the samples at the rate they were shot, refuses any limit
    /// (-11838), and so goes to the upload's own preset when they are too many.
    func write(_ film: Film, preset: String, progress: (@Sendable (Double) -> Void)?) async throws {
        let (seconds, pixels) = try await Self.extent(of: film)
        var film = film
        film.isEncodedAgain = if film.isCut { true } else { try await Self.hidesFilm(at: film.plan.sourceURL) }
        // ⚠️ A PASSTHROUGH OF A CUT FILM KEEPS WHAT WAS CUT (#3144): it copies, whatever
        // it is given to draw. Only a film that hides nothing may leave by it.
        var preset = film.isEncodedAgain && preset == AVAssetExportPresetPassthrough ? Self.uploadPreset : preset
        var limit: UInt64?
        var squeezes = 0
        while squeezes < 2 {
            let encodes = preset != AVAssetExportPresetPassthrough
            if encodes {
                let longest = budget.longestSeconds(forPixels: pixels)
                guard seconds <= longest else { throw VideoExportError.tooLong(maximumSeconds: Int(longest)) }
                limit = limit ?? budget.limit(forSeconds: seconds)
            }
            let session = try await Self.session(for: film, preset: preset)
            if let limit {
                session.fileLengthLimit = Int64(limit)
                squeezes += 1
            }
            let started = ContinuousClock.now
            try await Self.run(session, progress: progress)
            let written = try Self.byteSize(of: film.output)
            if written <= budget.ceiling {
                if limit != nil { try await Self.refuseIfCutShort(film.output, of: seconds) }
                // How long a clip takes is only known on a device (#3132): one
                // light enough in H.264 is copied, whole, in about a second.
                Self.budgetLog.notice("\(seconds)s of film, \(written) bytes, in \(started.duration(to: .now))")
                return
            }
            Self.budgetLog.notice("\(written) bytes, over \(budget.ceiling), asked for \(limit ?? 0)")
            try FileManager.default.removeItem(at: film.output)
            let over: Double = limit == nil ? 1 : Double(written) / Double(budget.aim)
            limit = UInt64(Double(budget.aim) / max(over, 1))
            if !encodes { preset = Self.uploadPreset }
        }
        throw VideoExportError.tooHeavy
    }

    /// How long the film lasts, and how many pixels its published picture has.
    private static func extent(of film: Film) async throws -> (seconds: Double, pixels: Double) {
        var end: Double = 0
        for kind in [AVMediaType.video, .audio] {
            for track in try await film.asset.loadTracks(withMediaType: kind) {
                end = max(end, try await track.load(.timeRange).end.seconds)
            }
        }
        var start: Double = 0
        if film.arranged == nil, let only = film.plan.segments.first {
            start = max(only.start, 0)
            end = min(only.end, end)
        }
        var size = film.arranged?.videoComposition?.renderSize ?? .zero
        if size == .zero, let track = try await film.asset.loadTracks(withMediaType: .video).first {
            size = try await track.load(.naturalSize)
        }
        let shrink = min(1, uploadLongestSide / max(size.width, size.height, 1))
        return (max(end - start, 0), Double(size.width * shrink * size.height * shrink))
    }

    static func byteSize(of file: URL) throws -> UInt64 {
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        return (attributes[.size] as? UInt64) ?? 0
    }

    private static func refuseIfCutShort(_ file: URL, of seconds: Double) async throws {
        let written = try await AVURLAsset(url: file).load(.duration).seconds
        guard isCutShort(written: written, of: seconds) else { return }
        budgetLog.error("the file lasts \(written)s of a film of \(seconds)s")
        throw VideoExportError.tooHeavy
    }

    /// Whether a file of `written` seconds lost the end of a film of `seconds`:
    /// more than the few frames a trim and an encoder round by.
    static func isCutShort(written: Double, of seconds: Double) -> Bool {
        !written.isFinite || written < seconds - 0.25
    }
}
