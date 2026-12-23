import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import Foundation

/// In-process upload transport: parses the asset id from the mock ticket URL
/// (`mock://upload/{asset_id}`) and deposits the bytes in the shared blob
/// store, returning a synthetic ETag — standing in for the object-store PUT.
public struct MockMediaUploadTransport: MediaUploadTransport {
    private let store: MockBlobStore
    private let faults: MockNetworkFaults?

    public init(store: MockBlobStore, faults: MockNetworkFaults? = nil) {
        self.store = store
        self.faults = faults
    }

    public func upload(_ data: Data, using ticket: MediaUploadTicket) async throws -> String {
        try receive(data.count, using: ticket) { store.put(data, assetID: $0) }
    }

    /// A file goes to the store as a file, never through memory (#3132).
    public func upload(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String {
        guard let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            throw MediaUploadError.transport("could not read \(fileURL.lastPathComponent)")
        }
        return try receive(size, using: ticket) { store.put(fileAt: fileURL, assetID: $0) }
    }

    private func receive(
        _ size: Int, using ticket: MediaUploadTicket, storing: (_ assetID: String) -> Bool
    ) throws -> String {
        // The PUT bypasses the BFF, so the fault switchboard is asked here too
        // (#790): offline, or a failed PUT at the configured rate.
        // Offline throws what URLSession throws, so the upload reads as
        // offline the way a real one does (#794).
        if faults?.isOffline == true {
            throw URLError(.notConnectedToInternet)
        }
        if faults?.failsUpload() == true {
            throw MediaUploadError.transport("simulated upload failure")
        }
        guard size <= ticket.maxSizeBytes else {
            throw MediaUploadError.payloadTooLarge(limit: ticket.maxSizeBytes)
        }
        let assetID = ticket.uploadURL.lastPathComponent
        guard storing(assetID) else {
            throw MediaUploadError.transport("unknown asset \(assetID)")
        }
        return "etag-\(assetID)"
    }
}

/// Fake of media.v1: the ticket → commit → resolve flow over the blob store.
public final class MockMediaService: @unchecked Sendable {
    private let store: MockBlobStore
    private let maxSizeBytes: UInt64
    private let maxVideoSizeBytes: UInt64

    /// The backend's own ceilings (`MediaUploadCeiling`), a picture's and a
    /// video's. Told apart by the declared type, since the client sends no video
    /// kind yet (`MediaAssetUploader.upload`).
    public init(
        store: MockBlobStore, maxSizeBytes: UInt64 = MediaUploadCeiling.picture,
        maxVideoSizeBytes: UInt64 = MediaUploadCeiling.video
    ) {
        self.store = store
        self.maxSizeBytes = maxSizeBytes
        self.maxVideoSizeBytes = maxVideoSizeBytes
    }

    public func register(on bff: MockBFF) {
        bff.register(path: "/media.v1.MediaService/IssueUploadTicket") { [self] (request: Media_V1_IssueUploadTicketRequest) in
            issueTicket(request)
        }
        bff.register(path: "/media.v1.MediaService/CommitUpload") { [self] (request: Media_V1_CommitUploadRequest) in
            commit(request)
        }
        bff.register(path: "/media.v1.MediaService/ResolveDelivery") { [self] (request: Media_V1_ResolveDeliveryRequest) in
            resolve(request)
        }
    }

    private func issueTicket(_ request: Media_V1_IssueUploadTicketRequest) -> Result<Media_V1_IssueUploadTicketResponse, ConnectError> {
        guard !request.ownerID.isEmpty else {
            return .failure(ConnectError(code: .invalidArgument, message: "owner_id required"))
        }
        // ⚠️ A REPLAYED KEY GETS "THE SAME ASSET/TICKET RATHER THAN A NEW
        // ONE", in the proto's words (#795), and is NOT `deduplicated`: that
        // flag means a content-hash match onto an asset already READY, which
        // this mock never does (dedup is off by default on the fleet too). A
        // replay of a finished asset therefore gets its ticket back; the
        // second PUT changes nothing and the commit is idempotent. The fleet's
        // media.v1 accepts the key but does not honour it yet (its "Phase-4
        // cache adapter"); this is the behaviour the field promises.
        let assetID: String
        switch store.reserve(
            ownerID: request.ownerID,
            mimeType: request.declaredMimeType,
            size: request.declaredSizeBytes,
            sha256: request.contentSha256,
            idempotencyKey: request.idempotencyKey
        ) {
        case .fresh(let id), .replay(let id):
            assetID = id
        case .conflict:
            return .failure(ConnectError(
                code: .failedPrecondition, message: "idempotency_key already used for different content"
            ))
        }

        var ticket = Media_V1_UploadTicket()
        ticket.uploadURL = "mock://upload/\(assetID)"
        ticket.method = "PUT"
        ticket.requiredHeaders = ["Content-Type": request.declaredMimeType]
        ticket.maxSizeBytes = request.declaredMimeType.hasPrefix("video/") ? maxVideoSizeBytes : maxSizeBytes

        var response = Media_V1_IssueUploadTicketResponse()
        response.assetID = assetID
        response.ticket = ticket
        response.deduplicated = false
        return .success(response)
    }

    private func commit(_ request: Media_V1_CommitUploadRequest) -> Result<Media_V1_CommitUploadResponse, ConnectError> {
        guard let record = store.commit(assetID: request.assetID) else {
            return .failure(ConnectError(code: .failedPrecondition, message: "asset not uploaded"))
        }
        var asset = Media_V1_Asset()
        asset.id = request.assetID
        asset.ownerID = record.ownerID
        asset.kind = .postImage
        asset.state = record.state
        asset.mimeType = record.mimeType
        asset.byteSize = record.declaredSize

        var response = Media_V1_CommitUploadResponse()
        response.asset = asset
        return .success(response)
    }

    /// Renditions only for a finalised asset: a pending one answers with its
    /// state and nothing to play, as the fleet does before its worker runs.
    private func resolve(_ request: Media_V1_ResolveDeliveryRequest) -> Result<Media_V1_ResolveDeliveryResponse, ConnectError> {
        guard let record = store.record(for: request.assetID) else {
            return .failure(ConnectError(code: .notFound, message: "asset \(request.assetID) not found"))
        }
        var media = Media_V1_DeliveredMedia()
        media.assetID = request.assetID
        media.state = record.state
        if record.state == .mediaAssetStateReady {
            var rendition = Media_V1_DeliveredRendition()
            rendition.kind = .mediaRenditionKindLarge
            rendition.url = MockBlobStore.deliveryURL(of: request.assetID, isVideo: record.isVideo)
            media.renditions = [rendition]
        }

        var response = Media_V1_ResolveDeliveryResponse()
        response.media = media
        return .success(response)
    }
}
