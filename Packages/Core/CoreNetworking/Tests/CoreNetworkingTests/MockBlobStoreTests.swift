import CoreContracts
import CoreNetworking
@testable import CoreNetworkingMocks
import Foundation
import Testing

/// The mock keeps what was uploaded in files and serves it back (#3132).
struct MockBlobStoreTests {
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("uploads-\(UUID().uuidString)", isDirectory: true)

    /// Uploads `bytes` as a file, and returns where the asset is delivered from.
    private func upload(_ bytes: Data, as mimeType: String, to store: MockBlobStore) async throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try bytes.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        guard case .fresh(let assetID) = store.reserve(
            ownerID: "me", mimeType: mimeType, size: UInt64(bytes.count), sha256: "", idempotencyKey: ""
        ) else { throw CocoaError(.fileWriteUnknown) }
        _ = try await MockMediaUploadTransport(store: store).upload(fileURL: file, using: MediaUploadTicket(
            uploadURL: try #require(URL(string: "mock://upload/\(assetID)")), httpMethod: "PUT",
            requiredHeaders: [:], maxSizeBytes: 1_000
        ))
        #expect(store.commit(assetID: assetID) != nil)
        return try #require(URL(string: MockBlobStore.deliveryURL(
            of: assetID, isVideo: mimeType.hasPrefix("video/")
        )))
    }

    @Test func anUploadedFileIsServedAsWhatItIs() async throws {
        let store = MockBlobStore()
        let film = Data("film".utf8)
        let clip = try await upload(film, as: "video/mp4", to: store)
        let photo = try await upload(Data("photo".utf8), as: "image/jpeg", to: store)

        #expect(try Data(contentsOf: try #require(store.clip(for: clip))) == film)
        #expect(store.clip(for: clip)?.pathExtension == "mp4")
        #expect(MockMediaFixtures.isVideoURL(clip.absoluteString))
        #expect(!MockMediaFixtures.isVideoURL(photo.absoluteString))
        #expect(store.picture(for: photo) != nil && store.clip(for: photo) == nil && store.picture(for: clip) == nil)
        // An address the store does not know is left to the others.
        #expect(store.clip(for: try #require(URL(string: "mock://video/clip-1.mp4"))) == nil)
        #expect(store.clip(for: try #require(URL(string: "mock://asset/none.mp4"))) == nil)
    }

    /// A post the app still shows after a relaunch still has its media.
    @Test func anUploadOutlivesTheLaunchThatMadeIt() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let clip = try await upload(Data("film".utf8), as: "video/mp4", to: MockBlobStore(directory: folder))

        #expect(MockBlobStore(directory: folder).clip(for: clip) != nil)
    }

    /// A post taken up again finds what it had sent (#3158), and an upload begun
    /// under the same key goes to the same asset.
    @Test func whatWasReservedAndSentIsKnownAtTheNextLaunch() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        func reserve(_ store: MockBlobStore, _ key: String) -> MockBlobStore.Reservation {
            store.reserve(ownerID: "me", mimeType: "video/mp4", size: 4, sha256: "s", idempotencyKey: key)
        }
        let first = MockBlobStore(directory: folder)
        let sent = try await upload(Data("film".utf8), as: "video/mp4", to: first).deletingPathExtension().lastPathComponent
        guard case .fresh(let begun) = reserve(first, "begun") else { Issue.record("not a new one"); return }

        let next = MockBlobStore(directory: folder)
        #expect(next.record(for: sent)?.state == .mediaAssetStateReady)
        guard case .replay(begun) = reserve(next, "begun") else { Issue.record("another asset"); return }

        next.lose(sent)
        next.lose(begun)
        #expect(MockBlobStore(directory: folder).record(for: sent) == nil)
        guard case .fresh = reserve(next, "begun") else { Issue.record("its key is still held"); return }
    }

    /// What earlier launches uploaded is kept up to a size, the newest first.
    @Test func theOldestUploadsAreDroppedPastTheirBudget() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = MockBlobStore(directory: folder)
        let old = try await upload(Data(count: 600), as: "video/mp4", to: store)
        let new = try await upload(Data(count: 600), as: "video/mp4", to: store)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: try #require(store.clip(for: old)).path
        )

        let next = MockBlobStore(directory: folder, keeping: 1_000)

        #expect(next.clip(for: new) != nil && next.clip(for: old) == nil)
    }

    /// A store given no folder leaves nothing behind.
    @Test func aStoreOfItsOwnTakesItsFilesWithIt() async throws {
        var store: MockBlobStore? = MockBlobStore()
        let file: URL
        do {
            let kept = try #require(store)
            let clip = try await upload(Data("film".utf8), as: "video/mp4", to: kept)
            file = try #require(kept.clip(for: clip))
        }
        store = nil
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
