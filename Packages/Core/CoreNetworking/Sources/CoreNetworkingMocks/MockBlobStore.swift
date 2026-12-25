import CoreContracts
import Foundation

/// Shared store for in-flight and committed mock assets, plus the uploaded
/// files. The mock upload transport writes here; MockMediaService reads here
/// on commit/resolve — the same split the real system has between the object
/// store and the media service. What was uploaded is then played and drawn
/// from here (`clip(for:)`, `picture(for:)`), as a CDN would serve it.
///
/// ⚠️ **FILES, NEVER BYTES IN MEMORY (#3132).** Three minutes of video weigh up to
/// 200 MiB. An uploaded file is copied beside the others, which on the device's
/// disk shares its blocks and costs nothing until one of the two changes.
public final class MockBlobStore: @unchecked Sendable {
    struct AssetRecord: Codable {
        var ownerID: String
        var mimeType: String
        var declaredSize: UInt64
        var sha256: String
        var state: Media_V1_AssetState
        /// The uploaded file, once its bytes are in.
        var file: URL?

        var isVideo: Bool { mimeType.hasPrefix("video/") }

        /// ⚠️ THE STATE BY ITS NUMBER, AND NO FILE: the app's folder moves
        /// between two launches, so the file is found again by the asset's name.
        private enum CodingKeys: String, CodingKey { case ownerID, mimeType, declaredSize, sha256, state }

        init(ownerID: String, mimeType: String, declaredSize: UInt64, sha256: String) {
            (self.ownerID, self.mimeType, self.declaredSize, self.sha256) = (ownerID, mimeType, declaredSize, sha256)
            state = .mediaAssetStatePending
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            ownerID = try values.decode(String.self, forKey: .ownerID)
            mimeType = try values.decode(String.self, forKey: .mimeType)
            declaredSize = try values.decode(UInt64.self, forKey: .declaredSize)
            sha256 = try values.decode(String.self, forKey: .sha256)
            state = Media_V1_AssetState(rawValue: try values.decode(Int.self, forKey: .state)) ?? .mediaAssetStatePending
        }

        func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: CodingKeys.self)
            try values.encode(ownerID, forKey: .ownerID)
            try values.encode(mimeType, forKey: .mimeType)
            try values.encode(declaredSize, forKey: .declaredSize)
            try values.encode(sha256, forKey: .sha256)
            try values.encode(state.rawValue, forKey: .state)
        }
    }

    /// What a store kept across launches writes down: a post taken up again
    /// finds the files it had sent, as on the fleet (#3158).
    private struct Index: Codable {
        var assets: [String: AssetRecord]
        var assetsByKey: [String: String]
    }

    private let lock = NSLock()
    private var assets: [String: AssetRecord] = [:]
    /// The asset each (owner, idempotency key) reserved (#795).
    private var assetsByKey: [String: String] = [:]
    private let directory: URL
    /// Whether the files go with this store: a test's or a preview's own.
    private let isTemporary: Bool

    /// The most the uploads of earlier launches keep on disk, newest first.
    public static let keptBytes = 500 * 1_024 * 1_024

    /// - Parameter directory: where the files go, kept across launches: a post
    ///   the app still shows from its cache then still has its media. By
    ///   default a folder of the store's own, deleted with it.
    public init(directory: URL? = nil, keeping keptBytes: Int = MockBlobStore.keptBytes) {
        let own = FileManager.default.temporaryDirectory.appendingPathComponent("mock-assets-\(UUID().uuidString)")
        self.directory = directory ?? own
        isTemporary = directory == nil
        guard directory != nil else { return }
        Self.trim(self.directory, to: keptBytes)
        readIndex()
    }

    private var indexURL: URL { directory.appendingPathComponent(Self.indexName) }
    private static let indexName = "assets.json"

    private func readIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let index = try? JSONDecoder().decode(Index.self, from: data) else { return }
        assetsByKey = index.assetsByKey
        for (id, record) in index.assets {
            var record = record
            let file = Self.file(of: id, isVideo: record.isVideo, in: directory)
            if FileManager.default.fileExists(atPath: file.path) { record.file = file }
            // Dropped with the oldest: the server has it no longer.
            guard record.file != nil || record.state == .mediaAssetStatePending else { continue }
            assets[id] = record
        }
        assetsByKey = assetsByKey.filter { assets[$0.value] != nil }
    }

    /// Call it with the lock held.
    private func writeIndex() {
        guard !isTemporary, let data = try? JSONEncoder().encode(Index(assets: assets, assetsByKey: assetsByKey))
        else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: indexURL, options: .atomic)
    }

    /// The server lost `assetID`, as it may a file no post holds: unknown from
    /// now on, its key free.
    public func lose(_ assetID: String) {
        lock.withLock {
            if let file = assets.removeValue(forKey: assetID)?.file { try? FileManager.default.removeItem(at: file) }
            assetsByKey = assetsByKey.filter { $0.value != assetID }
            writeIndex()
        }
    }

    deinit {
        if isTemporary { try? FileManager.default.removeItem(at: directory) }
    }

    /// Deletes the oldest files of `directory` past `bytes`.
    private static func trim(_ directory: URL, to bytes: Int) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys)
        )) ?? []
        let dated = files.filter { $0.lastPathComponent != indexName }.map { file -> (file: URL, date: Date, size: Int) in
            let values = try? file.resourceValues(forKeys: keys)
            return (file, values?.contentModificationDate ?? .distantPast, values?.fileSize ?? 0)
        }
        var kept = 0
        for entry in dated.sorted(by: { $0.date > $1.date }) {
            kept += entry.size
            if kept > bytes { try? FileManager.default.removeItem(at: entry.file) }
        }
    }

    /// How many assets have been reserved — what a test counts to tell a
    /// replayed upload from a second one (#795).
    public var assetCount: Int { lock.withLock { assets.count } }

    /// What a ticket request reserved (#795).
    enum Reservation {
        /// A new asset.
        case fresh(String)
        /// The asset an earlier ticket under the same key reserved.
        case replay(String)
        /// The key was used before for DIFFERENT content.
        case conflict
    }

    /// Reserves an asset — or, under an idempotency key an earlier ticket
    /// already used for this owner, answers with THAT asset, reserving
    /// nothing (#795).
    ///
    /// ⚠️ **ONE KEY, ONE CONTENT.** A key replayed with another SHA-256 is
    /// refused (`conflict`), never answered with the first asset: that would
    /// hand back the OLD bytes for a picture the caller has since changed.
    /// The client keys on the content too (`MediaAssetUploader.wireKey`), so
    /// this only fires for a caller that does not.
    ///
    /// ⚠️ **LOOKUP AND RESERVATION ARE ONE CRITICAL SECTION.** Two tickets
    /// racing under one key must not both miss and reserve two assets — the
    /// very duplicate the key exists to prevent.
    func reserve(
        ownerID: String, mimeType: String, size: UInt64, sha256: String, idempotencyKey: String
    ) -> Reservation {
        lock.withLock {
            let keyed = idempotencyKey.isEmpty ? nil : ownerID + "\u{1F}" + idempotencyKey
            if let keyed, let assetID = assetsByKey[keyed], let record = assets[assetID] {
                return record.sha256 == sha256 ? .replay(assetID) : .conflict
            }
            let assetID = "asset-\(UUID().uuidString.prefix(12))"
            assets[assetID] = AssetRecord(
                ownerID: ownerID, mimeType: mimeType, declaredSize: size, sha256: sha256
            )
            if let keyed { assetsByKey[keyed] = assetID }
            writeIndex()
            return .fresh(assetID)
        }
    }

    /// Stages a picture's bytes, or a recording's.
    func put(_ data: Data, assetID: String) -> Bool {
        stage(assetID) { try data.write(to: $0) }
    }

    /// Stages a copy of `file`: a video's, never read into memory.
    func put(fileAt file: URL, assetID: String) -> Bool {
        stage(assetID) { try FileManager.default.copyItem(at: file, to: $0) }
    }

    /// Stages what `write` puts in a file. The asset stays PENDING until its
    /// commit, as on the fleet; a finalised asset keeps the file it was
    /// committed with (a replayed ticket's second PUT changes nothing).
    private func stage(_ assetID: String, write: (URL) throws -> Void) -> Bool {
        guard let record = record(for: assetID) else { return false }
        guard record.state == .mediaAssetStatePending else { return true }
        let staged = directory.appendingPathComponent(UUID().uuidString)
        let file = Self.file(of: assetID, isVideo: record.isVideo, in: directory)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try write(staged)
        } catch {
            return false
        }
        return lock.withLock {
            guard assets[assetID]?.state == .mediaAssetStatePending else {
                try? FileManager.default.removeItem(at: staged)
                return true
            }
            try? FileManager.default.removeItem(at: file)
            guard (try? FileManager.default.moveItem(at: staged, to: file)) != nil else { return false }
            assets[assetID]?.file = file
            writeIndex()
            return true
        }
    }

    /// `.mp4` for a video: the player reads a file's type from its name.
    private static func file(of assetID: String, isVideo: Bool, in directory: URL) -> URL {
        directory.appendingPathComponent(isVideo ? "\(assetID).mp4" : assetID)
    }

    // MARK: - Delivery

    /// Where an asset is delivered from. A video's address says that it is one,
    /// as a CDN's does: the post read back is then a video post, with the clip's
    /// own first frame for its poster (`MockMediaFixtures.isVideoURL`). Without
    /// it a published clip came back as a picture, a flat colour (#3132).
    static func deliveryURL(of assetID: String, isVideo: Bool) -> String {
        "mock://asset/\(assetID)" + (isVideo ? ".mp4" : "")
    }

    /// The uploaded video behind a delivery URL; nil for any other address.
    public func clip(for url: URL) -> URL? { file(for: url, isVideo: true) }

    /// The uploaded picture behind a delivery URL; nil for any other address.
    public func picture(for url: URL) -> URL? { file(for: url, isVideo: false) }

    /// Read from the disk, not from the records: an asset of an earlier launch
    /// has its file and no record.
    private func file(for url: URL, isVideo: Bool) -> URL? {
        guard url.scheme == "mock", url.host() == "asset", (url.pathExtension == "mp4") == isVideo else { return nil }
        let file = directory.appendingPathComponent(url.lastPathComponent)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// Idempotent like media.v1's (`commit_upload.rs`): an asset already
    /// past pending is returned unchanged.
    func commit(assetID: String) -> AssetRecord? {
        lock.withLock {
            guard var record = assets[assetID], record.file != nil else { return nil }
            guard record.state == .mediaAssetStatePending else { return record }
            record.state = .mediaAssetStateReady
            assets[assetID] = record
            writeIndex()
            return record
        }
    }

    func record(for assetID: String) -> AssetRecord? {
        lock.withLock { assets[assetID] }
    }
}
