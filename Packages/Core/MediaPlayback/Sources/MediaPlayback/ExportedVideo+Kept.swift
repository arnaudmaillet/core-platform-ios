import Foundation

public extension ExportedVideo {
    /// What an exported file is, apart from where it is: enough to use it again
    /// in another process, without making it a second time (#3158).
    struct Facts: Codable, Equatable, Sendable {
        public let mimeType: String
        public let pixelWidth: Int
        public let pixelHeight: Int
        public let durationSeconds: Double
        public let byteSize: UInt64
        public let sha256Hex: String
        public let transitionWindows: [ClosedRange<Double>]
    }

    var facts: Facts {
        Facts(
            mimeType: mimeType, pixelWidth: pixelWidth, pixelHeight: pixelHeight, durationSeconds: durationSeconds,
            byteSize: byteSize, sha256Hex: sha256Hex, transitionWindows: transitionWindows
        )
    }

    /// The file described by `facts`, kept at `fileURL`: somebody else's to
    /// delete, unlike an export's own. Nil when what is there is not that file.
    init?(_ facts: Facts, keptAt fileURL: URL) {
        let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.size] as? UInt64
        guard size == facts.byteSize else { return nil }
        self.init(
            fileURL: fileURL, mimeType: facts.mimeType, pixelWidth: facts.pixelWidth, pixelHeight: facts.pixelHeight,
            durationSeconds: facts.durationSeconds, byteSize: facts.byteSize, sha256Hex: facts.sha256Hex,
            transitionWindows: facts.transitionWindows, file: nil
        )
    }
}
