import AuthInterface
import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import FeedInterface
import Foundation
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import MediaPlaybackFixtures
import Testing
import UIKit
@testable import Upload

/// Every kind of post carries its place at its level (#3100), read off the
/// CreatePost request that left: photo, video, text, voice and showcase, at
/// each of the five levels, under each ceiling, on a server that keeps levels
/// and on one that doesn't.
@MainActor
struct PostPlacePublishTests {
    enum Kind: CaseIterable { case photo, video, text, voice, showcase }

    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    /// The CreatePost requests as they arrived.
    private final class Requests: @unchecked Sendable {
        private let lock = NSLock()
        private var received: [Post_V1_CreatePostRequest] = []
        var all: [Post_V1_CreatePostRequest] { lock.withLock { received } }
        func add(_ request: Post_V1_CreatePostRequest) { lock.withLock { received.append(request) } }
    }

    private struct Rig {
        let bff: MockBFF
        let requests: Requests
        let composer: PostComposer
        let profiles: Profile_V1_ProfileServiceClient

        /// Where the last post was sent, nil when it carried no place.
        var sent: (latitude: Double, longitude: Double)? {
            requests.all.last.flatMap { $0.hasLocation ? ($0.location.lat, $0.location.lng) : nil }
        }
    }

    nonisolated private static let gate = PostPlace(name: "Skatepark de Bercy", latitude: 48.8349, longitude: 2.3814)
    nonisolated private static let paris = PostPlaceArea(
        id: "city:paris", kind: .city, name: "Paris", countryCode: "FR", latitude: 48.8566, longitude: 2.3522
    )
    nonisolated private static let france = PostPlaceArea(
        id: "country:fr", kind: .country, name: "France", countryCode: "FR", latitude: 46.70, longitude: 2.55
    )
    nonisolated private static let areas = PostPlaceAreas(cities: [paris]) { _, _ in france }

    /// What each level may say of `gate`, spelled out.
    nonisolated private static func expected(_ level: PostPlacePrecision) -> (latitude: Double, longitude: Double)? {
        switch level {
        case .precise: (48.8349, 2.3814)
        case .neighbourhood: (48.83, 2.395318040012)
        case .city: (48.8566, 2.3522)
        case .country: (46.70, 2.55)
        case .offMap: nil
        }
    }

    private func rig(isMinor: Bool = false, keepsLevels: Bool = true) -> Rig {
        let bff = MockBFF()
        let blobs = MockBlobStore()
        let posts = MockPostStore()
        let requests = Requests()
        MockAuthService().register(on: bff)
        MockSocialServices(postStore: posts).register(on: bff)
        MockMediaService(store: blobs).register(on: bff)
        MockPostAuthoringService(store: posts).register(on: bff)
        // The server is not the subject: every request is kept, and answered.
        bff.register(path: "/post.v1.PostService/CreatePost") { (request: Post_V1_CreatePostRequest) in
            requests.add(request)
            var response = Post_V1_CreatePostResponse()
            response.postID = "post-\(requests.all.count)"
            return .success(response)
        }
        bff.register(path: "/post.v1.PostService/PublishPost") { (_: Post_V1_PublishPostRequest) in
            .success(Post_V1_CommandResponse())
        }
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let profiles = Profile_V1_ProfileServiceClient(client: client)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let composer = PostComposer(
            mediaClient: Media_V1_MediaServiceClient(client: client),
            postClient: Post_V1_PostServiceClient(client: client),
            profileClient: profiles,
            authSession: Session(),
            uploadTransport: MockMediaUploadTransport(store: blobs),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            composedChannel: ComposedPostChannel(),
            publishedVideos: PublishedVideoFiles(root: root),
            isMinor: { isMinor },
            placeAreas: Self.areas,
            serverKeepsPlaceLevels: keepsLevels
        )
        return Rig(bff: bff, requests: requests, composer: composer, profiles: profiles)
    }

    private let embed = PostEmbed.channel(ChannelEmbed(conversationID: ConversationID("ch-daily"), name: "Daily light"))

    private func publish(_ kind: Kind, _ place: PostPlaceChoice, on rig: Rig) async throws {
        let key = "place-key-\(UUID().uuidString)"
        switch kind {
        case .photo:
            let picture = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }
            try await rig.composer.publish(
                media: [.image(PickedImage(picture))], caption: "", as: nil, place: place,
                idempotencyKey: key, progress: { _ in }
            )
        case .video:
            let source = try #require(URL(string: "mock://video/place?w=64&h=64"))
            let file = try await PlaceholderVideoFetcher(durationSeconds: 0.4, framesPerSecond: 10)
                .playableURL(for: source)
            try await rig.composer.publish(
                media: [.video(PickedVideo(sourceURL: file))], caption: "", as: nil, place: place,
                idempotencyKey: key, progress: { _ in }
            )
        case .text:
            _ = try await ComposerTextPostPublisher(composer: rig.composer)
                .publishTextPost("Here", voice: nil, place: place, as: nil)
        case .voice:
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(key).m4a")
            try Data(repeating: 7, count: 512).write(to: file)
            let take = TextPostVoice(fileURL: file, duration: 3, waveform: [1, 2, 3])
            _ = try await ComposerTextPostPublisher(composer: rig.composer)
                .publishTextPost("", voice: take, place: place, as: nil)
        case .showcase:
            _ = try await ComposerTextPostPublisher(composer: rig.composer)
                .publishTextPost("Join", embed: embed, place: place, as: nil)
        }
    }

    private func expect(
        _ rig: Rig, sent level: PostPlacePrecision, _ what: String, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let sent = rig.sent
        guard let expected = Self.expected(level) else {
            #expect(sent == nil, "\(what) sent a place", sourceLocation: sourceLocation)
            return
        }
        let gap = sent.map { max(abs($0.latitude - expected.latitude), abs($0.longitude - expected.longitude)) }
        #expect((gap ?? 1) < 1e-9, "\(what) sent \(String(describing: sent))", sourceLocation: sourceLocation)
    }

    private func setLocation(ghost: Bool, city: Bool, on rig: Rig) async throws {
        var request = Profile_V1_SetLocationSettingsRequest()
        request.profileID = MockSocialDataset.viewerProfileID
        request.settings.ghost = ghost
        request.settings.precision = city ? .city : .precise
        _ = try await rig.profiles.setLocationSettings(request: request, headers: [:]).result.get()
    }

    // MARK: - Kind × level

    @Test(arguments: Kind.allCases)
    func aPostIsSentAtItsLevelAndNoFiner(_ kind: Kind) async throws {
        let rig = rig()
        for level in PostPlacePrecision.allCases {
            try await publish(kind, PostPlaceChoice(place: Self.gate, level: level), on: rig)
            expect(rig, sent: level, "\(kind) at \(level)")
            let request = try #require(rig.requests.all.last)
            #expect(PostPlaceWire.level(in: request) == (level == .offMap ? nil : level))
            // Not the point, nor its name, anywhere else in the request.
            let text = String(decoding: try request.serializedData(), as: UTF8.self)
            #expect(!text.contains("Bercy") && (level == .precise || !text.contains("48.83")))
        }
    }

    @Test(arguments: Kind.allCases)
    func withoutAChoiceAPostStandsAroundItsNeighbourhood(_ kind: Kind) async throws {
        let rig = rig()
        try await publish(kind, PostPlaceChoice(place: Self.gate), on: rig)
        expect(rig, sent: .neighbourhood, "\(kind)")
    }

    /// No permission, no picture that knows its place: the post goes out,
    /// off the map — and asks the server nothing about its author's place.
    @Test(arguments: Kind.allCases)
    func withNoPlaceKnownAPostPublishesOffTheMap(_ kind: Kind) async throws {
        let rig = rig()
        try await publish(kind, PostPlaceChoice(), on: rig)
        #expect(rig.requests.all.count == 1)
        expect(rig, sent: .offMap, "\(kind)")
        #expect(!rig.bff.recordedRequests.contains { $0.path.hasSuffix("/GetProfileById") })
    }

    // MARK: - The real server

    /// It holds a bare point: City and Country would show on a street, so
    /// neither is sent there, and no undeclared field is.
    @Test(arguments: [Kind.photo, .text, .voice, .showcase])
    func aServerWithoutLevelsIsNeverSentACityAsAPoint(_ kind: Kind) async throws {
        let rig = rig(keepsLevels: false)
        for level in PostPlacePrecision.allCases {
            try await publish(kind, PostPlaceChoice(place: Self.gate, level: level), on: rig)
            let held: PostPlacePrecision = level == .city || level == .country ? .offMap : level
            expect(rig, sent: held, "\(kind) at \(level)")
            #expect(try #require(rig.requests.all.last).hasLocation == (held != .offMap))
            #expect(PostPlaceWire.level(in: try #require(rig.requests.all.last)) == nil)
        }
    }

    // MARK: - The ceilings

    @Test(arguments: [Kind.photo, .text, .voice, .showcase])
    func under18PreciseIsSentAsTheNeighbourhood(_ kind: Kind) async throws {
        let rig = rig(isMinor: true)
        try await publish(kind, PostPlaceChoice(place: Self.gate, level: .precise), on: rig)
        expect(rig, sent: .neighbourhood, "\(kind)")
    }

    @Test(arguments: [Kind.photo, .text, .voice, .showcase])
    func theProfilesLocationSharingIsACeiling(_ kind: Kind) async throws {
        let rig = rig()
        try await setLocation(ghost: false, city: true, on: rig)
        for level in [PostPlacePrecision.precise, .neighbourhood] {
            try await publish(kind, PostPlaceChoice(place: Self.gate, level: level), on: rig)
            expect(rig, sent: .city, "\(kind) at \(level) under City Level")
        }
        try await publish(kind, PostPlaceChoice(place: Self.gate, level: .country), on: rig)
        expect(rig, sent: .country, "\(kind) at country under City Level")
        // Read again at each publish: a change in Settings holds at once.
        try await setLocation(ghost: true, city: false, on: rig)
        try await publish(kind, PostPlaceChoice(place: Self.gate, level: .country), on: rig)
        expect(rig, sent: .offMap, "\(kind) under Ghost Mode")
        try await setLocation(ghost: false, city: false, on: rig)
        try await publish(kind, PostPlaceChoice(place: Self.gate, level: .precise), on: rig)
        expect(rig, sent: .precise, "\(kind) with no ceiling")
    }

    /// The profile can't be read: the post still goes out, with no place —
    /// a point finer than the profile allows could not be taken back.
    @Test func unreadableCeilingsSendNoPlace() async throws {
        let rig = rig()
        rig.bff.register(path: "/profile.v1.ProfileService/GetProfileById") { (_: Profile_V1_GetProfileByIdRequest) in
            Result<Profile_V1_ProfileView, ConnectError>.failure(ConnectError(code: .unavailable, message: "down"))
        }
        try await publish(.text, PostPlaceChoice(place: Self.gate), on: rig)
        #expect(rig.requests.all.count == 1)
        expect(rig, sent: .offMap, "a text post")
    }

    // MARK: - Where an unasked post is placed

    /// A library whose second picture alone knows where it was taken.
    private final class Library: MediaLibraryReading {
        let access = MediaLibraryAccess.granted
        func requestAccess() async -> MediaLibraryAccess { .granted }
        func presentLimitedPicker(from host: UIViewController) {}
        func albums() async -> [MediaLibraryAlbum] { [] }
        func items(in album: MediaLibraryAlbum.ID) async -> [MediaLibraryItem] { [] }
        func thumbnail(for item: MediaLibraryItem.ID, size: CGSize) async -> UIImage? { nil }
        func videoFile(for item: MediaLibraryItem.ID) async -> URL? { nil }
        func place(for item: MediaLibraryItem.ID) -> PostPlace? {
            item == "taken" ? PostPlace(latitude: 43.2965, longitude: 5.3698) : nil
        }
    }

    @MainActor private final class Device {
        var place: PostPlace?
        init(_ place: PostPlace?) { self.place = place }
    }

    private let screenshot = MediaLibraryItem(id: "screenshot", kind: .photo)
    private let taken = MediaLibraryItem(id: "taken", kind: .photo)

    @Test func theAuthorsPickComesFirstThenThePicturesThenTheDevices() {
        let here = PostPlace(latitude: 45.76, longitude: 4.83)
        let device = Device(here)
        let library = Library()
        let draft = PostDraft(placeSuggestions: PostPlaceSuggestions(device: { device.place }))
        #expect(draft.place(for: [screenshot, taken], in: library).place?.latitude == 43.2965)
        #expect(draft.place(for: [screenshot], in: library).place == here)
        draft.placeChoice = PostPlaceChoice(place: Self.gate, level: .city)
        #expect(draft.place(for: [taken], in: library) == PostPlaceChoice(place: Self.gate, level: .city))
        draft.placeChoice = .offMap
        #expect(draft.place(for: [taken], in: library) == .offMap, "off the map, and nothing read")
        device.place = nil
        #expect(PostDraft(placeSuggestions: PostPlaceSuggestions(device: { nil }))
            .place(for: [screenshot], in: library).place == nil)
    }

    /// A build that doesn't show the place yet places nothing on its own.
    @Test func withoutSuggestionsOnlyTheAuthorsPickIsAPlace() {
        #expect(PostDraft().place(for: [taken], in: Library()).place == nil)
    }

    /// The device moved between a lost answer and the retry: same place, same
    /// key, so one post. Once it is up, the next is placed afresh.
    @Test func aRetryKeepsItsPlaceAndItsKey() async throws {
        let rig = rig()
        let device = Device(Self.gate)
        let publisher = ComposerTextPostPublisher(
            composer: rig.composer, places: PostPlaceKeeper(PostPlaceSuggestions(device: { device.place }))
        )
        rig.bff.register(path: "/post.v1.PostService/PublishPost") { (_: Post_V1_PublishPostRequest) in
            Result<Post_V1_CommandResponse, ConnectError>.failure(ConnectError(code: .unavailable, message: "lost"))
        }
        await #expect(throws: ComposeError.self) { _ = try await publisher.publishTextPost("Here", as: nil) }
        device.place = PostPlace(latitude: 45.76, longitude: 4.83)
        rig.bff.register(path: "/post.v1.PostService/PublishPost") { (_: Post_V1_PublishPostRequest) in
            .success(Post_V1_CommandResponse())
        }
        _ = try await publisher.publishTextPost("Here", as: nil)
        let sent = rig.requests.all
        try #require(sent.count == 2)
        #expect(sent[0].idempotencyKey == sent[1].idempotencyKey && !sent[0].idempotencyKey.isEmpty)
        #expect(sent[0].location == sent[1].location)
        expect(rig, sent: .neighbourhood, "the retry")

        _ = try await publisher.publishTextPost("Here", as: nil)
        let next = try #require(rig.requests.all.last)
        #expect(next.idempotencyKey != sent[1].idempotencyKey && next.location != sent[1].location)
    }

    @Test func anotherLevelIsAnotherPost() {
        let around = PostPlaceChoice(place: Self.gate)
        let wide = PostPlaceChoice(place: Self.gate, level: .city)
        let content = { NewPostViewController.postContent(caption: "Hi", media: [], place: $0) }
        #expect(content(around) == content(around))
        #expect(content(around) != content(wide))
        #expect(content(PostPlaceChoice()) == content(.offMap))
    }

    @Test func aCaptureRemembersWhereItWasShot() {
        let device = Device(Self.gate)
        let captures = CapturedMediaLibrary(places: PostPlaceSuggestions(device: { device.place }))
        let shot = captures.register(URL(fileURLWithPath: "/tmp/shot.jpg"), kind: .photo)
        device.place = nil
        #expect(captures.place(for: shot.id) == Self.gate)
        #expect(captures.place(for: "unknown") == nil)
        let blind = CapturedMediaLibrary()
        #expect(blind.place(for: blind.register(URL(fileURLWithPath: "/tmp/b.jpg"), kind: .photo).id) == nil)
    }
}
