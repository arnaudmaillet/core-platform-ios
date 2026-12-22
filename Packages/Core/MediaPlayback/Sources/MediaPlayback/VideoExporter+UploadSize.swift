import AVFoundation

extension VideoExporter {
    /// What a video is uploaded at: up to 1080p, whatever it was shot at, on
    /// every path and every connection (#3114). A smaller clip keeps its size: a
    /// preset scales down and never up.
    public static let uploadPreset = AVAssetExportPreset1920x1080

    /// The largest picture a composed export draws: 1080 x 1920 either way up.
    ///
    /// ⚠️ **BOTH SIDES ARE CAPPED, BECAUSE THE PRESET CAPS ONLY THE LONGER ONE.**
    /// It writes a square cut out of a 4K clip at 1920 x 1920, nearly twice the
    /// pixels of 1080p. Drawn at 1080 x 1080, it also costs a quarter of the
    /// memory that composing at the source's 4K would.
    static let uploadLongestSide: CGFloat = 1_920
    static let uploadShortestSide: CGFloat = 1_080
}

extension VideoExportPlan {
    /// The largest picture this plan draws: the upload's, or the film's own size
    /// (nil) for a plan that asks for the highest quality. A copy a reader saves
    /// is as large as what they are served (#3111).
    var longestSide: CGFloat? { keepsItsSize ? nil : VideoExporter.uploadLongestSide }
    var shortestSide: CGFloat? { keepsItsSize ? nil : VideoExporter.uploadShortestSide }

    private var keepsItsSize: Bool { preset == AVAssetExportPresetHighestQuality }
}
