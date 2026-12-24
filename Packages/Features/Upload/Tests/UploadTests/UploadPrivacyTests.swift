import AuthInterface
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import EntityStore
import Foundation
import ImageIO
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import MediaPlaybackFixtures
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Upload

/// What actually leaves the phone (#3099): the bytes of every upload, read as
/// the server would, say nothing of where, when or with what they were shot.
@MainActor
struct UploadPrivacyTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    /// The mock's transport, keeping a copy of each upload.
    private final class Wire: MediaUploadTransport, @unchecked Sendable {
        private let transport: MockMediaUploadTransport
        private let lock = NSLock()
        private var kept: [(mime: String, bytes: Data)] = []

        init(_ transport: MockMediaUploadTransport) { self.transport = transport }

        func upload(_ data: Data, using ticket: MediaUploadTicket) async throws -> String {
            lock.withLock { kept.append((ticket.requiredHeaders["Content-Type"] ?? "", data)) }
            return try await transport.upload(data, using: ticket)
        }

        func sent(_ mime: String) -> [Data] { lock.withLock { kept.filter { $0.mime == mime }.map(\.bytes) } }
    }

    private func composer() -> (composer: PostComposer, wire: Wire) {
        let bff = MockBFF()
        let blobs = MockBlobStore()
        let posts = MockPostStore()
        MockAuthService().register(on: bff)
        MockSocialServices(postStore: posts).register(on: bff)
        MockMediaService(store: blobs).register(on: bff)
        MockPostAuthoringService(store: posts).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let wire = Wire(MockMediaUploadTransport(store: blobs))
        let clips = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        return (PostComposer(
            mediaClient: Media_V1_MediaServiceClient(client: client),
            postClient: Post_V1_PostServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(),
            uploadTransport: wire,
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            composedChannel: ComposedPostChannel(), entities: EntityStore(), onPublished: { _ in },
            publishedVideos: PublishedVideoFiles(root: clips)
        ), wire)
    }

    /// A photo file with a position, a date and a device in it.
    private func shotPhoto() throws -> URL {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 40)).image { context in
            UIColor.systemGreen.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
        }
        let place: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: ShotClip.latitude, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: ShotClip.longitude, kCGImagePropertyGPSLongitudeRef: "E"
        ]
        let properties: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: place,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026-05-04 10:11:12"]
        ]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shot-\(UUID().uuidString).jpg")
        let destination = try #require(CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ))
        CGImageDestinationAddImage(destination, try #require(picture.cgImage), properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    private func photoTraces(_ data: Data) throws -> [String] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let position = properties[kCGImagePropertyGPSDictionary] == nil ? [] : ["a position"]
        return position + ShotClip.words(in: data)
    }

    /// A post's clip and its poster, published as they were shot, and a photo.
    @Test func aPublishedClipItsPosterAndAPhotoSayNothingOfTheShot() async throws {
        let clip = try await ShotClip.write()
        let photo = try shotPhoto()
        defer { [clip, photo].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(try photoTraces(Data(contentsOf: photo)).count == 2, "guard: the photo says it")
        let (composer, wire) = composer()

        try await composer.publish(
            media: .video(PickedVideo(sourceURL: clip)), caption: "clip"
        )
        try await composer.publish(
            media: .image(PickedImage(try #require(UIImage(contentsOfFile: photo.path)))), caption: "photo"
        )

        let film = try #require(wire.sent("video/mp4").first)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("sent-\(UUID().uuidString).mp4")
        try film.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let traces = try await ShotClip.traces(in: file)
        #expect(traces.isEmpty, "the clip: \(traces)")

        let pictures = wire.sent("image/jpeg")
        #expect(pictures.count == 2, "the poster and the photo")
        for picture in pictures { #expect(try photoTraces(picture).isEmpty) }
    }

    /// A clip and a photo picked for a message go through the same exporter and
    /// encoder.
    @Test func whatIsPickedForAMessageSaysNothingOfTheShot() async throws {
        let clip = try await ShotClip.write()
        let photo = try shotPhoto()
        defer { [clip, photo].forEach { try? FileManager.default.removeItem(at: $0) } }
        let library = CapturedMediaLibrary()
        let items = [library.register(clip, kind: .video(duration: 2)), library.register(photo, kind: .photo)]

        let picked = await UploadFeatureBuilder.resolve(items, edits: [:], library: library).picked

        guard picked.count == 2, case .video(let film, let poster) = picked[0], case .photo(let image) = picked[1]
        else {
            Issue.record("picked \(picked)")
            return
        }
        let traces = try await ShotClip.traces(in: film.fileURL)
        #expect(traces.isEmpty, "the clip: \(traces)")
        // Chat encodes both pictures as a post does (`ChatRepository.upload`).
        for picture in [image, try #require(poster)] {
            #expect(try photoTraces(MediaEncoder().encode(picture).data).isEmpty)
        }
    }

    // MARK: - The author's own copy

    /// "Save to Photos" keeps where and when the clip was shot: read from the
    /// author's clip, since the exported file no longer says it.
    @Test func theAuthorsCopyKeepsItsPlaceAndItsDate() async throws {
        let clip = try await ShotClip.write()
        defer { try? FileManager.default.removeItem(at: clip) }
        let exported = URL(fileURLWithPath: "/tmp/exported.mp4")

        #expect(PhotoLibraryCopy.clip(exported, of: PickedVideo(sourceURL: clip)) == .video(exported, shotAs: clip))
        let mono = PickedVideo(sourceURL: clip, finish: FrameFinish(look: FrameLook(preset: .mono)))
        #expect(PhotoLibraryCopy.clip(exported, of: mono) == .video(exported, shotAs: clip))
        let faster = PickedVideo(sourceURL: clip, keptPieces: [VideoExportSegment(start: 0, end: 2, speed: 2)])
        #expect(PhotoLibraryCopy.clip(exported, of: faster) == .video(exported, shotAs: nil),
                "a copy put together from pieces never said it")

        let record = await ShotRecord.read(from: clip)
        #expect(record.latitude == ShotClip.latitude && record.longitude == ShotClip.longitude)
        #expect(record.moment == ISO8601DateFormatter().date(from: "2026-05-04T08:11:12Z"))
    }

    @Test(arguments: [
        ("+48.8566+002.3522+035.000/", 48.8566, 2.3522), ("-33.8688+151.2093/", -33.8688, 151.2093),
        ("+40-074/", 40, -74)
    ])
    func aPositionIsReadAsThePhoneSpellsIt(text: String, latitude: Double, longitude: Double) throws {
        let point = try #require(ShotRecord.point(iso6709: text))
        #expect(point.latitude == latitude && point.longitude == longitude)
    }

    @Test(arguments: ["", "Paris", "+98.0+002.0/", "+48.8566"])
    func anythingElseIsNoPosition(text: String) {
        #expect(ShotRecord.point(iso6709: text) == nil)
    }
}
