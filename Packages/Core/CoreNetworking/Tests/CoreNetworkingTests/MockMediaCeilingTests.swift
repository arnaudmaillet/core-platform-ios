import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import Testing

/// The mock's media service allows what the backend does (#3114): a video may
/// be larger than a picture, so a clip is not refused at a picture's 25 MiB.
struct MockMediaCeilingTests {
    @Test(arguments: [("image/jpeg", MediaUploadCeiling.picture), ("video/mp4", MediaUploadCeiling.video)])
    func aTicketAllowsTheBackendsCeiling(mimeType: String, bytes: UInt64) async throws {
        let bff = MockBFF()
        MockMediaService(store: MockBlobStore()).register(on: bff)
        let client = Media_V1_MediaServiceClient(
            client: ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        )
        var request = Media_V1_IssueUploadTicketRequest()
        request.ownerID = "acct-1"
        request.declaredMimeType = mimeType
        let answer = try await client.issueUploadTicket(request: request, headers: [:]).result.get()

        #expect(answer.ticket.maxSizeBytes == bytes)
    }
}
