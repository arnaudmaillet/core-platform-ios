import Connect
import CoreModels
import CoreNetworking
import Foundation
import LaunchArguments

/// One-call assembly of the whole in-process backend: the shared dataset,
/// the mutable stores, and a `MockBFF` with every mock service registered —
/// the same wiring `AppContainer` uses in mock mode, reusable from previews,
/// unit tests, and UI-test hosts that want the full surface rather than a
/// hand-picked subset.
public struct MockBackend: Sendable {
    public let dataset: MockSocialDataset
    /// The map's mock — also asked where each post stands.
    public let geoDiscovery: MockGeoDiscoveryService
    public let counterStore: MockCounterStore
    public let blobStore: MockBlobStore
    public let postStore: MockPostStore
    /// Held (not just registered) so tests can read back the cases the
    /// profile's Report action filed.
    public let moderationService: MockModerationService
    /// Held so tests (and the app's DEBUG arguments) can reach its seams —
    /// a takedown (#447), a back-dated deletion.
    public let socialServices: MockSocialServices
    /// Held so the app can reach its clear (#1574), which the contract does
    /// not carry yet (backend #971).
    public let notificationService: MockNotificationService
    /// Held so the app can reach its take-back (#3084), which the contract
    /// does not carry yet (backend#1012).
    public let walletService: MockWalletService
    /// Held so the app's DEBUG arguments can read a showcase's channel as
    /// the viewer stands in it (`-open-showcase-channel`, #3053).
    public let chatService: MockChatService
    public let bff: MockBFF

    /// `mediaCatalog` defaults to `.synthetic` so tests and previews stay
    /// offline; `AppContainer` passes `.realAssets` under `-rich-media`.
    /// `seedsMapHierarchy` spreads a third of the corpus across the European
    /// geo anchors (`MockGeoDiscoveryService`) and appends the posts
    /// published beyond France (`MockWorldSeed`) — the app passes true in mock
    /// mode (semantic map clusters are the default experience, opt out with
    /// `-maps-mock-no-places`); the false default keeps tests and previews
    /// on the Paris-only scatter their fixtures are calibrated against.
    /// `enforcesEdgePolicy` refuses a guest's call to a member route
    /// (`MockEdgePolicy`); the app passes true, tests opt in.
    /// `persistence` is where the services that keep across launches (the
    /// wallet, the saves, the unlocked countries) keep: the app's standard
    /// defaults; a test that spends passes a suite of its own, or the
    /// test host's wallet runs dry over a day of local runs (it did:
    /// `SnapUnavailablePostTests`' stake refused, `points: 0`).
    public init(
        conditions: SimulatedConditions = .none,
        mediaCatalog: MockSocialDataset.MediaCatalog = .synthetic,
        seedsMapHierarchy: Bool = false,
        enforcesEdgePolicy: Bool = false,
        countryOf: (@Sendable (Double, Double) -> String?)? = nil,
        persistence: UserDefaults = .standard,
        seedsGroups: Bool = false,
        seedsChannels: Bool = false,
        drawsVoicePosts: Bool = false,
        groupGoesPrivateAfter: TimeInterval? = nil,
        seedsSharedPosts: Bool = false,
        previewSheets: [String] = [],
        placeAreas: PostPlaceAreas = MockWorldSeed.placeAreas,
        uploads: URL? = nil
    ) {
        // The world beyond France (`MockWorldSeed`) rides the same decision
        // as the European seed: it is what the map's places are for.
        let dataset = Self.seededPostCount.map {
            MockSocialDataset(postCount: $0, mediaCatalog: mediaCatalog, seedsWorld: seedsMapHierarchy)
        } ?? MockSocialDataset(mediaCatalog: mediaCatalog, seedsWorld: seedsMapHierarchy)
        let counterStore = MockCounterStore(dataset: dataset)
        let blobStore = MockBlobStore(directory: uploads)
        let postStore = MockPostStore()
        // `-mock-account-restricted` puts one active restriction on the viewer's
        // account, so Settings → Account Status can be seen in both states;
        // `-mock-report-history` gives the viewer past reports, one per outcome.
        // Three of the viewer's posts are limited, kept for adults and removed
        // (#3112); `-mock-no-post-standings` gives them back a clean record.
        let postStandings = LaunchArgument.mockNoPostStandings.isPassed() ? [] : MockPostStanding.seeds
        postStore.setStandings(postStandings)
        let moderationService = MockModerationService(
            seedsViewerRestriction: LaunchArgument.mockAccountRestricted.isPassed(),
            seedsReportHistory: LaunchArgument.mockReportHistory.isPassed(),
            postStandings: postStandings
        )

        let bff = MockBFF()
        bff.simulatedConditions = conditions
        bff.enforcesEdgePolicy = enforcesEdgePolicy
        // One account lifecycle for both: step-up proofs minted by auth are
        // what account's gated RPCs check, and a deactivation made through
        // account is what the next auth login resumes.
        // `-mock-two-step`: the demo account starts with two-step sign-in on
        // (#383), so the sign-in's second step shows without enrolling first.
        let accountLifecycle = MockAccountLifecycle(twoStepOn: LaunchArgument.mockTwoStep.isPassed())
        let auth = MockAuthService(lifecycle: accountLifecycle)
        auth.register(on: bff)
        // Apps and Websites (#485): none unless `-mock-authorized-apps`.
        MockAuthorizedAppsService().register(on: bff)
        MockAccountService(lifecycle: accountLifecycle).register(on: bff)
        // `-mock-verification pending|rejected|approved` gives the viewer a
        // verification request in that state (#415).
        let arguments = ProcessInfo.processInfo.arguments
        let verificationSeed = LaunchArgument.mockVerification.value(in: arguments)
        let socialServices = MockSocialServices(
            dataset: dataset, postStore: postStore, verificationSeed: verificationSeed, counters: counterStore,
            drawsVoicePosts: drawsVoicePosts
        )
        socialServices.register(on: bff)
        // Its author alone reads a removed post (backend #688).
        for standing in postStandings where standing.moderation == .removed { socialServices.takeDown(standing.postID) }
        // Following a private profile asks (backend #655); profile.v1 owns
        // who is private. `-mock-follow-requests` seeds the viewer's inbox.
        let socialGraph = MockSocialGraphService(
            dataset: dataset,
            isPrivate: { socialServices.isPrivate($0) },
            isSuggestible: { socialServices.isSuggestible($0) },
            seedsFollowRequests: LaunchArgument.mockFollowRequests.isPassed()
        )
        // Viewer-aware reads (#447, backend #690/#691): a block either way,
        // or a private author none of the readers follows, withholds the
        // author's posts — guests (no profile) follow no one.
        socialServices.setAudienceGate { readers, author, privacy in
            socialGraph.mayAccess(author, readers: readers, privacy: privacy)
        }
        // Saves are kept per profile, the account's own only, and across
        // launches as the server keeps them (#837).
        MockEngagementService(store: counterStore, dataset: dataset, persistence: persistence).register(on: bff)
        // A like is a point staked in the wallet (#676).
        // The wallet is the server's (#1098): it opens at the charter's 250
        // points and keeps across launches, as the fleet's does.
        let wallet = MockWalletService(
            store: counterStore, dataset: dataset, startingLikes: 250, persistence: persistence,
            // Stakes the wallet opens with, so the sheet's lists show
            // something on a fresh install (#903).
            demoPositions: dataset.posts.prefix(8).map(\.postID),
            // ... and keeps a few of them active, however old the install
            // (#1494).
            keepsDemoStakesActive: true,
            // A post the account may not read takes no stake (#1409).
            mayStakeOnPost: { account, postID in
                socialServices.mayReadPost(
                    postID, readers: dataset.profileIDs(inAccount: account), privacy: false
                )
            },
            // Gems are adults only (#1475): the demo account under 18
            // (`-mock-birthdate`) is refused every spend, as the fleet's is.
            isGemSpendingRestricted: { account in
                account == MockAuthService.accountID && (accountLifecycle.viewerAge ?? 18) < 18
            }
        )
        wallet.register(on: bff)
        // The account's countries (#1475): unlocked with the wallet's gems,
        // kept across launches as the fleet keeps them.
        MockCountryUnlockService(wallet: wallet, persistence: persistence).register(on: bff)
        // A guest signing up is credited the welcome gift by the wallet
        // (#1008): a flat 50, once per device (#1146). The upgrade itself is
        // the "a guest was here" — no date is needed for the amount.
        // None while the economy is paused (#3096).
        auth.onGuestUpgraded = { [wallet] account, device, _ in
            guard Economy.isOn else { return }
            wallet.creditWelcomeGift(
                account: account,
                device: device.deviceID.isEmpty ? "this-device" : device.deviceID
            )
        }
        MockCounterService(store: counterStore).register(on: bff)
        // The Liked tab (#411): the posts the account staked on, hidden from
        // others when its owner turns the tab off.
        MockLikesByProfileService(
            store: counterStore, dataset: dataset,
            showsLikes: { socialServices.tabSettings(of: $0).showLikes }
        ).register(on: bff)
        MockMediaService(store: blobStore).register(on: bff)
        // A post mentioning someone outside their "Who Can Mention" is
        // refused (#397), as a comment outside "Who Can Comment" is.
        MockPostAuthoringService(store: postStore, areas: placeAreas, mayMention: { author, handle in
            guard let target = socialServices.profileID(forHandle: handle), target != author else { return true }
            switch socialServices.mentionAudience(of: target) {
            case .noOne: return false
            case .followers: return socialGraph.isFollowing(author, target)
            case .mutuals: return socialGraph.isFollowing(author, target) && socialGraph.isFollowing(target, author)
            default: return true
            }
        }, mayUseSound: { author, audioID in
            socialServices.mayUseSound(audioID, by: author)
        }, storedPost: { id in socialServices.storedPost(id) }).register(on: bff)
        socialServices.postRights.setAuthoredSounds { [postStore] in postStore.sound(ofPost: $0) }
        // A profile whose owner turned off "Show Up in Search" is left out (#412),
        // and results are viewer-aware (#447, backend #693): no profile hidden
        // from the reader, no post by an author they may not see (a private
        // one they don't follow included — search follows the fleet here,
        // unlike a member's GetPost; see `MockSocialServices.mayRead`) and
        // none taken down. Hashtags stay; their counts leave taken-down
        // posts out, as the fleet's index drops them (backend #687).
        //
        // Who is hidden from the readers — a block either way, a hidden or
        // suspended profile — is one rule, search's and comments' alike.
        let hiddenFromReaders: @Sendable ([String], String) -> Bool = { readers, profileID in
            socialServices.isHidden(profileID) || !socialGraph.mayAccess(profileID, readers: readers, privacy: false)
        }
        MockSearchService(
            dataset: dataset,
            counters: counterStore,
            isFindable: { socialServices.isFindableInSearch($0) },
            hidesProfile: hiddenFromReaders,
            mayShowPost: { readers, postID in socialServices.mayReadPost(postID, readers: readers, privacy: true) },
            isTakenDown: { socialServices.isTakenDown($0) }
        ).register(on: bff)
        // Supervision notices ride on `-mock-supervision` (#1106).
        let notificationService = MockNotificationService(dataset: dataset, supervisionSeed: MockSupervisionService.launchSeed)
        notificationService.register(on: bff)
        // Comments matching a post owner's hidden words are dropped (#404),
        // and one outside the owner's "Who Can Comment" is refused (#397).
        let commentService = MockCommentService(
            dataset: dataset,
            postStore: postStore,
            hiddenWords: { socialServices.hiddenWords(of: $0) },
            mayComment: { commenter, owner in
                switch socialServices.commentAudience(of: owner) {
                case .noOne: false
                case .followers: socialGraph.isFollowing(commenter, owner)
                case .mutuals: socialGraph.isFollowing(commenter, owner) && socialGraph.isFollowing(owner, commenter)
                default: true
                }
            },
            // `-mock-held-comments` holds two comments on each of the viewer's first
            // three posts for their review (#416).
            seedsHeldComments: LaunchArgument.mockHeldComments.isPassed(),
            // Replies rank by their likes — wallet stakes on the comment (#637).
            likeCount: { counterStore.likeCount(target: "comment:" + $0) },
            // Viewer-aware (#447, backend #692): a post's comments are read
            // as the post is (a member's private-author divergence included,
            // so a post that opens shows its comments), and a commenter
            // hidden from the reader is dropped.
            mayReadPost: { readers, postID in
                socialServices.mayReadPost(postID, readers: readers, privacy: readers.isEmpty)
            },
            hidesAuthor: hiddenFromReaders
        )
        commentService.register(on: bff)
        // A followed post's grouped row names its newest commenters (#2715).
        notificationService.followedPostComments = { [commentService] postID, viewer in
            commentService.newestComments(
                on: postID, excluding: viewer, people: MockNotificationService.followedPostPeople
            )
        }
        // A message to someone who takes none is refused (#397).
        let chatService = MockChatService(dataset: dataset, mayMessage: { _, recipient in
            socialServices.messageAudience(of: recipient) != .noOne
        }, admission: { sender, recipient in
            // The recipient's "Who Can Message" (#397) decides a DM's opening
            // (#656, #2212): outside the audience, the opener's messages are
            // a request.
            switch socialServices.messageAudience(of: recipient) {
            case .noOne: .refused
            case .followers: socialGraph.isFollowing(sender, recipient) ? .open : .request
            case .mutuals:
                socialGraph.isFollowing(sender, recipient) && socialGraph.isFollowing(recipient, sender) ? .open : .request
            default: .open
            }
        },
        // Groups and channels (#2213), seeded behind their flags — read by
        // the app (`DebugFlags`) and handed in.
        seedsGroups: seedsGroups,
        seedsChannels: seedsChannels,
        // The followed public group turned private by its owner (#2217).
        groupGoesPrivateAfter: groupGoesPrivateAfter,
        // The viewer's requests approved by the owner (#3053).
        channelRequestsApprovedEvery: LaunchArgument.mockChannelAcceptAfter.doubleValue(),
        // Shared posts (#2718), when seeded: read as `GetPost`
        // reads a post for a stranger to its author — deleted, taken down,
        // a private author the reader doesn't follow or a block hide it.
        sharedPosts: seedsSharedPosts ? .corpus(dataset, previewSheets: previewSheets, mayRead: { postID, reader in
            socialServices.mayReadPost(postID, readers: [reader], privacy: true)
        }, areFriends: { reader, author in
            socialGraph.isFollowing(reader, author) && socialGraph.isFollowing(author, reader)
        }) : nil
        )
        chatService.register(on: bff)
        // Channel showcases (#2216), with the channels: text posts whose
        // card shows one, hydrated from the conversation book at every read
        // — a join or a request made in Messages shows on the next read of
        // the post. A block either way with the channel's owner hides it.
        let showcase: (@Sendable (String) -> (embed: PostEmbed, text: String)?)?
        if seedsChannels {
            let picked = dataset.channelShowcases()
            let viewer = MockSocialDataset.viewerProfileID
            showcase = { postID in
                guard let pick = picked[postID],
                      let channel = chatService.channelEmbed(pick.conversationID, blocksOwner: { owner in
                          socialGraph.isBlockedEitherWay(viewer, owner)
                      }) else { return nil }
                return (.channel(channel), pick.text)
            }
        } else {
            showcase = nil
        }
        var pinShowcase: (@Sendable (String) -> PostEmbed?)?
        if let showcase {
            socialServices.setShowcases(showcase)
            pinShowcase = { showcase($0)?.embed }
        }
        // A showcase published this session (#2216) is read the same way: its
        // channel re-read for the viewer at every read of the post or its
        // pin. Without the channels, it is served as it was created.
        var hydrateEmbed: (@Sendable (PostEmbed) -> PostEmbed)?
        if seedsChannels {
            let viewer = MockSocialDataset.viewerProfileID
            let hydrate: @Sendable (PostEmbed) -> PostEmbed = { embed in
                switch embed {
                case .channel(let created):
                    let read = chatService.channelEmbed(created.conversationID.rawValue, blocksOwner: { owner in
                        socialGraph.isBlockedEitherWay(viewer, owner)
                    })
                    return read.map(PostEmbed.channel) ?? embed
                }
            }
            socialServices.setEmbedHydration(hydrate)
            hydrateEmbed = hydrate
        }
        socialGraph.register(on: bff)
        // Contacts find a profile only through a channel its owner left on,
        // and never across a block (#412, backend #806).
        MockContactMatching(
            dataset: dataset,
            lifecycle: accountLifecycle,
            isFindable: { socialServices.isFindableByContact($0, byPhone: $1) },
            isHidden: { socialGraph.isBlockedEitherWay($0, $1) }
        ).register(on: bff)
        let geoDiscovery = MockGeoDiscoveryService(
            dataset: dataset, spreadsHierarchy: seedsMapHierarchy,
            likeCount: { counterStore.likeCount(for: $0) }, countryOf: countryOf,
            showcase: pinShowcase,
            // The session's own placed posts stand on the map (#2216).
            postStore: postStore,
            hydrateEmbed: hydrateEmbed,
            areas: placeAreas,
            // The author's own Location Sharing, and the under-18 rule, on
            // top of each post's level (#3101).
            rules: { profileID in
                let settings = socialServices.storedLocationSettings(of: profileID)
                let isOwn = dataset.profileIDs(inAccount: MockAuthService.accountID).contains(profileID)
                return PostPlaceRules(
                    isMinor: isOwn && (accountLifecycle.viewerAge ?? 18) < 18,
                    isCityLevel: settings?.precision == .city, isGhost: settings?.ghost ?? false,
                    serverKeepsLevels: true
                )
            }
        )
        geoDiscovery.register(on: bff)
        moderationService.register(on: bff)
        // Family supervision (#417): each side checked against the date of
        // birth account keeps; `-mock-supervision <seed>` starts with links.
        MockSupervisionService(
            dataset: dataset, viewerAge: { accountLifecycle.viewerAge }, seed: MockSupervisionService.launchSeed
        ).register(on: bff)

        self.dataset = dataset
        self.geoDiscovery = geoDiscovery
        self.counterStore = counterStore
        self.blobStore = blobStore
        self.postStore = postStore
        self.moderationService = moderationService
        self.socialServices = socialServices
        self.notificationService = notificationService
        self.walletService = wallet
        self.chatService = chatService
        self.bff = bff
    }

    /// A Connect client speaking binary proto against the fake edge. Mock
    /// routes don't verify bearer tokens, so the unauthenticated client is
    /// enough for previews and tests to feed generated service clients.
    public func makeRPCClient() -> ProtocolClientInterface {
        ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
    }

    /// `-mock-post-count <n>`: opt-in larger seeded corpus for QA (fills the
    /// map's hierarchy bands, which seed by default in mock mode).
    /// The DEFAULT (120, `MockSocialDataset.init`) must stay untouched:
    /// position-measured fixtures — the venue walk, the opening-viewport pin
    /// census, the pinned-category indexes — are calibrated against it, and
    /// tests construct their datasets directly so the argument never reaches
    /// them. Appending at the tail is the safe direction; this argument only
    /// ever changes `postCount`, never the head of the corpus. Clamped to
    /// 1...2000 (the scatter/venue arithmetic has no meaning past that, and a
    /// typo'd huge number should not hang the app seeding posts).
    private static var seededPostCount: Int? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let count = LaunchArgument.mockPostCount.intValue(in: arguments) else { return nil }
        return min(max(count, 1), 2000)
    }
}
