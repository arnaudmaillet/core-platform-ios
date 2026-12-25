import Auth
import AuthInterface
import Chat
import ChatInterface
import Connect
import CoreContracts
import CoreModels
import CoreNavigation
import CoreNetworking
import CoreStorage
import EntityStore
import Feed
import FeedInterface
import Foundation
import LaunchArguments
import LocalStore
import MediaCore
import MediaPlayback
import PostGrid
import ProfileData
import UIKit
import Upload

// Chat (#2375): the conversations' repositories and builder, the thread's media
// picker and the channel showcase's actions. Its properties are declared in
// `AppContainer.swift`, since an extension holds no stored property; they are
// built here.
extension AppContainer {
    /// What a channel showcase's card does (#2216) — Join, Request to join,
    /// cancel, Open — on the card (`PostEmbedView`), which Feed, Maps and
    /// Profile draw and which can't reach Chat: Chat's own, over the
    /// repository and the catalog Chats reads (#2230). Made on the first
    /// tap, not here: building Chat is no launch's business, and a launch
    /// that lands on a post never opens Messages. Nil with `-channels` off
    /// (`ChatFeatureBuilder.makeChannelEmbedActions`). The app's window
    /// carries it as a trait (#2506, `AppCoordinator`).
    func makeChannelEmbedActionsSource() -> ChannelEmbedActionsSource {
        ChannelEmbedActionsSource { [unowned self] in chatFeature.makeChannelEmbedActions() }
    }

    func makeChatRepository() -> ChatRepository {
        ChatRepository(
            chatClient: Chat_V1_ChatServiceClient(client: authenticatedRPCClient),
            profileClient: Profile_V1_ProfileServiceClient(client: authenticatedRPCClient),
            authSession: sessionManager,
            viewer: viewerSession,
            // A message's photo or video goes up the way a post's does (#681).
            mediaUploader: MediaAssetUploader(
                mediaClient: Media_V1_MediaServiceClient(client: authenticatedRPCClient),
                transport: mediaUploadTransport
            ),
            inboxPageSize: Self.inboxPageSize,
            // Groups' and channels' own calls (#2213), on backend #995's shape.
            proposals: ProposedChatClient(client: authenticatedRPCClient)
        )
    }

    /// The thread's library (#681) and camera (#3160): the upload flow's own
    /// sheets, in its send mode, what they give spelled as Chat sends it.
    private var chatMediaPicker: ChatMediaPickerFactory {
        { [unowned self] source, completion in
            self.uploadBuilder.makeSendMediaPicker(source == .camera ? .camera : .library) { picked in
                completion(picked.map(Self.chatUpload))
            }
        }
    }

    private static func chatUpload(_ picked: PickedSendMedia) -> ChatMediaUpload {
        switch picked {
        case .photo(let image):
            .image(image)
        case .video(let exported, let poster):
            .video(ChatVideoUpload(
                fileURL: exported.fileURL, mimeType: exported.mimeType, poster: poster,
                pixelWidth: exported.pixelWidth, pixelHeight: exported.pixelHeight,
                duration: exported.durationSeconds,
                // The bubble owns the export: deleted once sent or discarded (#898).
                fileOwner: exported.file
            ))
        }
    }

    /// `-mock-group-private-after <seconds>` (DEBUG, #2217): the public
    /// group the mock's viewer follows is turned private by its owner that
    /// long after launch — so a follower can watch "This group is private
    /// now" with its thread open, the mock having no other account to do it.
    static var groupGoesPrivateAfter: TimeInterval? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let seconds = LaunchArgument.mockGroupPrivateAfter.doubleValue(in: arguments), seconds >= 0 {
            return seconds
        }
        #endif
        return nil
    }

    /// Conversations per inbox page (#593).
    ///
    /// `-inbox-page-size <n>` (DEBUG): smaller pages, so the mock's sixteen
    /// conversations and five requests page on the simulator at all — at the
    /// real size they fit in one.
    private static var inboxPageSize: Int32 {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let size = LaunchArgument.inboxPageSize.value(in: arguments).flatMap { Int32($0) }, size > 0 {
            return size
        }
        #endif
        return 20
    }

    func makeSocialConnectionsRepository() -> SocialConnectionsRepository {
        SocialConnectionsRepository(
            socialGraphClient: SocialGraph_V1_SocialGraphServiceClient(client: authenticatedRPCClient),
            profileClient: Profile_V1_ProfileServiceClient(client: authenticatedRPCClient),
            viewer: chatRepository,
            pageSize: 200,
            followEvents: followGraphEvents,
            people: entityStore
        )
    }

    func makePeopleDirectoryRepository() -> PeopleDirectoryRepository {
        PeopleDirectoryRepository(
            searchClient: Search_V1_SearchServiceClient(client: authenticatedRPCClient)
        )
    }

    func makeInboxRelations() -> InboxRelations {
        InboxRelations(
            entities: entityStore, reader: profileRepository, writer: profileRepository
        )
    }

    func makeChatFeature() -> any ChatFeatureBuilding {
        ChatFeatureBuilder(dependencies: .init(
            repository: chatRepository,
            presence: sectionPresence,
            voicePlayed: voicePlayed,
            // Suggestions, and every row's and thread's faces: the same
            // repository.
            connections: socialConnectionsRepository,
            people: peopleDirectoryRepository,
            // The "New message" sheet's Friends (#2411): the profile's own
            // Friends list for the viewer, the app's one mutual-follow read.
            friends: ViewerFriends(relationships: profileRelationshipsRepository, viewer: profileRepository),
            imagePipeline: imagePipeline,
            router: routeResolver,
            // One history for the whole app: a query typed in the inbox is recent on
            // the search screen, and the other way round.
            recentSearches: recentSearchStore,
            mediaPicker: chatMediaPicker,
            // The inbox and the last 50 conversations × 200 messages (#897).
            localStore: localStore,
            relations: inboxRelations,
            // Groups (#2214) and channels (#2215), each behind its flag: the
            // same repository answers both.
            groups: DebugFlags.isOn("-group-chats") ? chatRepository : nil,
            channels: DebugFlags.isOn("-channels") ? chatRepository : nil,
            // The Posts page under a group's or a channel's info header (#2237):
            // For You's own grid, as the profile's and the place's pages — the
            // text posts that showcase it, laid out as a profile's Posts.
            postsPage: { [unowned self] in self.feedBuilder.makePostGridPage(style: .list, savesPosts: false) },
            // The conversation's peer pill follows and marks through the SAME
            // repositories and store the feed's author pill does (#752, #2049):
            // the conversation is Chat's own screen since #2380.
            socialGraph: profileRepository,
            followRelations: profileRepository,
            entities: entityStore,
            // A shared post's Forward (#2720): the post's sheet, with the
            // profile sheet's people, sending from Messages.
            shareTargets: profileShareTargetsRepository,
            // A shared post's bubble opens the post in place (#2721): Feed's
            // reader for that post alone, flying from the bubble.
            postReader: makeSharedPostReader()
        ))
    }

    /// The reader a shared post opens (#2721): held, a media post flies from
    /// its bubble; not held yet, or a text post, the reader slides in. Each
    /// post is warmed once, as its bubble is first drawn.
    func makeSharedPostReader() -> SharedPostReader {
        var warmed = Set<PostID>()
        return SharedPostReader(
            heldPost: { [unowned self] id in self.feedFeature.heldGalleryPost(id) },
            prewarm: { [unowned self] ids in
                let fresh = ids.filter { warmed.insert($0).inserted }
                guard !fresh.isEmpty else { return }
                let feed = self.feedFeature
                Task { await feed.prewarmPosts(fresh) }
            },
            openHero: { [unowned self] id, presenter, origin in
                self.feedFeature.presentSnapFeedHero(postIDs: [id], from: presenter, origin: origin)
            },
            push: { [unowned self] id, presenter, isText in
                // The whole source: its one post is the end (#674).
                self.feedFeature.pushSnapFeed(
                    postIDs: [id], from: presenter, sourceIsComplete: true, beneath: nil,
                    opening: isText ? .text : .media
                )
            },
            // A shared video's bubble plays through the app's one pool, under
            // every grid's autoplay rule (#2742).
            videoPlayback: videoPlayback,
            // A shared gallery's video tiles play the map's baked preview
            // sheets (#2820)...
            previewSheets: Self.mapPreviewProvider,
            // ...and a tapped one's page player starts at the tap.
            warmPlayback: { [unowned self] (id: PostID, page: Int) -> (@MainActor (Bool) -> Void)? in
                guard let warm = self.feedFeature.warmPlayback(of: id, page: page) else { return nil }
                return { (opened: Bool) in warm.end(opened: opened) }
            }
        )
    }
}

/// The viewer's friends for Chat's "New message" sheet (#2411): one page of
/// the profile's Friends list (`ProfileRelationshipsRepository`, mutual
/// follows) for the viewer, spelled as Chat's people. Chat never intersects
/// the follow lists itself.
private struct ViewerFriends: FriendsProviding {
    let relationships: ProfileRelationshipsRepository
    let viewer: any ProfileViewerResolving

    func friends(limit: Int) async throws -> [DirectoryPerson] {
        guard let viewerID = await viewer.viewerProfileID() else { return [] }
        let page = try await relationships.relationships(
            for: viewerID, direction: .friends, pageToken: "", limit: Int32(limit)
        )
        return page.relations.filter { !$0.isViewer }.map {
            DirectoryPerson(id: $0.id, handle: $0.handle, displayName: $0.displayName, isVerified: $0.isVerified)
        }
    }
}
