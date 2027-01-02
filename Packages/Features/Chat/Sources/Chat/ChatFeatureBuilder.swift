import ChatInterface
import CoreModels
import CoreStorage
import CoreNavigation
import DesignSystem
import EntityStore
import LaunchArguments
import LocalStore
import MediaCore
import PostGrid
import ShareSheet
import Transitions
import UIKit

/// The groups' and channels' service (#2213): what a group or a channel
/// thread, its info screen and its creation call, and the read behind a
/// profile's Channels tab (#2232). `ChatRepository` answers all of it: the
/// composition is typed, so a repository without it fails to compile
/// instead of quietly drawing no groups (#2375).
public typealias ChatConversationServicing = GroupChatServicing & ProfileChannelsReading

/// The chat feature's entry point, resolved by the composition root and
/// consumed through `ChatFeatureBuilding` by the app shell.
@MainActor
public struct ChatFeatureBuilder: ChatFeatureBuilding {
    /// Everything Chat needs, handed in by the composition root (#2375):
    /// each collaborator the app always wires is required, so forgetting one
    /// fails to compile.
    public struct Dependencies {
        /// The conversations: the inbox, the threads, the viewer.
        public var repository: any ChatProviding
        /// The app's one memory of each screen's sections (#1774).
        public var presence: SectionPresenceStore
        /// The voice messages played (#2104).
        public var voicePlayed: VoicePlayedStore
        /// Suggestions, and the peers' faces and handles for every row and
        /// thread: one repository answers both.
        public var connections: any SuggestionsProviding & PeerAvatarProviding
        /// The compose picker's and the inbox search's people directory.
        public var people: any PeopleDirectoryProviding
        /// The viewer's friends, the "New message" sheet's first section
        /// (#2411). Nil: the sheet has no Friends.
        public var friends: (any FriendsProviding)?
        public var imagePipeline: ImagePipeline
        public var router: any Router
        /// The SAME history the global search screen writes to.
        public var recentSearches: RecentSearchStore
        /// The thread's camera and library (#681).
        public var mediaPicker: ChatMediaPickerFactory
        /// The inbox opens on its last rows and a conversation on its last
        /// 200 messages, offline and at a cold start (#897). Nil when the
        /// device store can't be opened: they are kept in memory.
        public var localStore: LocalStore?
        /// The peers' relations, for the rows' mark (#2049).
        public var relations: InboxRelations
        /// Groups (#2214): creating one, its thread's senders, its info
        /// screen. Nil with `-group-chats` off: Messages is DMs only.
        public var groups: (any GroupChatServicing)?
        /// Channels (#2215): their rows in Chats (#2230), creating one,
        /// its thread's reader bar, its info screen, its join requests, and
        /// a profile's Channels tab (#2232). Nil with `-channels` off:
        /// Messages has none of it.
        public var channels: (any ChatConversationServicing)?
        /// The Posts page under a group's or a channel's info header
        /// (#2237): Feed's own grid page. A test's nil page draws the page's
        /// status alone.
        public var postsPage: @MainActor () -> (any PostGridPage)?
        /// The conversation's peer pill (#752): its relation glyph and its
        /// follow, over the app's one copy of where the viewer stands with
        /// each person (#2049).
        public var socialGraph: any SocialGraphWriting
        public var followRelations: any SocialGraphReading
        public var entities: any ProfileEntityReading & ProfileEntityWriting
        /// The people a shared post is forwarded to (#2720): the profile
        /// sheet's. Nil, and a shared post
        /// has no Forward.
        public var shareTargets: (any ShareTargeting)?
        /// The reader a shared post's bubble opens (#2721). Nil, and a tap
        /// takes the post's route.
        public var postReader: SharedPostReader?

        public init(
            repository: any ChatProviding,
            presence: SectionPresenceStore,
            voicePlayed: VoicePlayedStore,
            connections: any SuggestionsProviding & PeerAvatarProviding,
            people: any PeopleDirectoryProviding,
            friends: (any FriendsProviding)?,
            imagePipeline: ImagePipeline,
            router: any Router,
            recentSearches: RecentSearchStore,
            mediaPicker: @escaping ChatMediaPickerFactory,
            localStore: LocalStore?,
            relations: InboxRelations,
            groups: (any GroupChatServicing)?,
            channels: (any ChatConversationServicing)?,
            postsPage: @escaping @MainActor () -> (any PostGridPage)?,
            socialGraph: any SocialGraphWriting,
            followRelations: any SocialGraphReading,
            entities: any ProfileEntityReading & ProfileEntityWriting,
            shareTargets: (any ShareTargeting)?,
            postReader: SharedPostReader?
        ) {
            self.repository = repository
            self.presence = presence
            self.voicePlayed = voicePlayed
            self.connections = connections
            self.people = people
            self.friends = friends
            self.imagePipeline = imagePipeline
            self.router = router
            self.recentSearches = recentSearches
            self.mediaPicker = mediaPicker
            self.localStore = localStore
            self.relations = relations
            self.groups = groups
            self.channels = channels
            self.postsPage = postsPage
            self.socialGraph = socialGraph
            self.followRelations = followRelations
            self.entities = entities
            self.shareTargets = shareTargets
            self.postReader = postReader
        }
    }

    let repository: any ChatProviding
    /// Suggestions, and the avatar source: it already caches the profiles
    /// the rows need, and the two surfaces are one tab apart.
    let connections: any SuggestionsProviding & PeerAvatarProviding
    /// The compose picker's search backing.
    let people: any PeopleDirectoryProviding
    /// The "New message" sheet's Friends (#2411).
    let friends: (any FriendsProviding)?
    let imagePipeline: ImagePipeline
    let router: any Router
    /// The SAME history the global search screen writes to.
    private let recentSearches: RecentSearchStore
    /// Shared list→thread warm-start context (the builder is a long-lived
    /// singleton in the container, so this is one directory app-wide).
    private let directory: ConversationDirectory
    /// The inbox's store, owned here rather than per-inbox so that a thread
    /// pushed later — built by an entirely separate call — can report back
    /// into the same one. Without that, reading a thread has no way to reach
    /// the list it should disappear from.
    let catalog: InboxCatalog
    /// The conversation's peer pill (#752): its relation glyph, "+" follows
    /// through `socialGraph`. `entities` is the app's one copy of where the
    /// viewer stands with each person (#2049).
    private let socialGraph: any SocialGraphWriting
    private let followRelations: any SocialGraphReading
    private let entities: any ProfileEntityReading & ProfileEntityWriting
    /// The thread's camera and library (#681).
    private let mediaPicker: ChatMediaPickerFactory
    /// The inbox and the last conversations on the device (#897).
    private let deviceCache: ChatLocalCache?
    /// The peers' relations, for the rows' mark and its "+" (#2049): the
    /// inbox's and its search's, over the app's `EntityStore`.
    let relations: InboxRelations
    /// Groups (#2214, `-group-chats`): creating one, its thread's senders,
    /// its info screen. Nil — the flag off — and Messages is DMs only, as it
    /// was.
    let groups: (any GroupChatServicing)?
    /// Channels (#2215, `-channels`): their rows in Chats (#2230), creating
    /// one from the "+" menu and the "New message" sheet (#2411), its
    /// thread's reader bar, its info screen, the join requests in Requests,
    /// and a profile's Channels tab (#2232). Nil — the flag off — and
    /// Messages has none of it, as it was.
    let channels: (any ChatConversationServicing)?
    /// "Share as a Post" on a channel's info screen (#2216): with the
    /// channels (`-channels`), which draw showcases.
    private let sharesShowcases: Bool
    /// What this session did to groups that the server doesn't say yet.
    private let groupNotes = GroupSessionNotes()
    /// The Posts page under a group's or a channel's info header (#2237):
    /// Feed's own grid page, the factory the profile and the place use,
    /// handed by the app. A nil page (a test) draws the page's status alone.
    private let postsPage: @MainActor () -> (any PostGridPage)?
    /// The app's one memory of each screen's sections (#1774) and of the
    /// voice messages played (#2104), handed by the app (#2376).
    private let presence: SectionPresenceStore
    private let voicePlayed: VoicePlayedStore
    /// A shared post's Forward (#2720): the post's share sheet, sending
    /// from Messages. Nil without `shareTargets`.
    private let postSharing: (any PostSharing)?
    /// A shared post's reader (#2721).
    private let postReader: SharedPostReader?

    public init(dependencies: Dependencies) {
        let repository = dependencies.repository
        presence = dependencies.presence
        voicePlayed = dependencies.voicePlayed
        postsPage = dependencies.postsPage
        groups = dependencies.groups
        channels = dependencies.channels
        sharesShowcases = dependencies.channels != nil
        socialGraph = dependencies.socialGraph
        followRelations = dependencies.followRelations
        entities = dependencies.entities
        relations = dependencies.relations
        mediaPicker = dependencies.mediaPicker
        let directory = ConversationDirectory()
        self.directory = directory
        let deviceCache = dependencies.localStore.map(ChatLocalCache.init(store:))
        self.deviceCache = deviceCache
        catalog = InboxCatalog(repository: repository, directory: directory, deviceCache: deviceCache)
        self.repository = repository
        connections = dependencies.connections
        people = dependencies.people
        friends = dependencies.friends
        imagePipeline = dependencies.imagePipeline
        router = dependencies.router
        recentSearches = dependencies.recentSearches
        postSharing = dependencies.shareTargets.map { ChatPostSharing(chat: repository, people: $0) }
        postReader = dependencies.postReader
    }

    /// Assembles the inbox: one catalog shared by the two conversation-backed
    /// surfaces (so the inbox loads once, not once per tab), an independent
    /// suggestions surface, and the container that pages between them.
    /// Loads the inbox in the background so the tab bar's badge is right on a
    /// cold launch. See `ChatFeatureBuilding.primeInbox`.
    public func primeInbox() {
        catalog.reload()
    }

    public func forgetViewer() {
        catalog.reset()
        directory.forgetAll()
    }

    /// The showcase card's actions (#2216), with the channels on: over the
    /// same repository Chats reads, reloading its catalog when the viewer's
    /// standing changes. A channel joined from its card joins muted (#2230).
    public func makeChannelEmbedActions() -> (any ChannelEmbedActing)? {
        guard let channels else { return nil }
        return ChannelEmbedActions(
            service: channels, router: router,
            membershipDidChange: { [catalog] in catalog.reload() },
            didSubscribe: { [catalog] id in catalog.setMute(id, muted: true, until: nil) }
        )
    }

    /// A profile's channels (#2232), with the channels on: the read behind
    /// its Channels tab, over the same repository. Nil with them off — no
    /// profile then has the tab.
    public func makeProfileChannels() -> (any ProfileChannelsProviding)? {
        guard let channels else { return nil }
        return ProfileChannels(service: channels)
    }

    public func makeInboxViewController(
        initialCategory: MessagesCategory,
        onUnreadCountChange: ((Int) -> Void)? = nil
    ) -> UIViewController {
        let conversations = ConversationListViewController(
            viewModel: ConversationListViewModel(catalog: catalog, router: router),
            imagePipeline: imagePipeline,
            // The suggestions repository doubles as the avatar source: it
            // already caches the profiles these rows need, and the two
            // surfaces are one tab apart.
            avatars: connections,
            relations: relations
        )
        // Context-menu previews show the real thread screen in `.preview`
        // mode: same transcript construction as the router's `.conversation`
        // push, minus the compose bar (typing is impossible in a peek).
        // One provider, both surfaces: the peek is the real thread screen in
        // `.preview` mode, and Requests earns the same long-press as All.
        // The peek's view model is built WITHOUT the inbox callbacks: a peek
        // is not a read.
        let makeThreadPreview: (ConversationID) -> UIViewController = { [self] id in
            let viewModel = ConversationViewModel(
                conversationID: id,
                repository: repository,
                directory: directory,
                router: router
            )
            viewModel.deviceCache = deviceCache
            return makeThreadScreen(viewModel, mode: .preview, prefill: "")
        }
        conversations.threadPreviewProvider = makeThreadPreview

        // The channels' join requests, Requests' first section (#2230).
        let joinRequests = channels.map { ChannelJoinRequestsDigest(catalog: catalog, service: $0) }
        let requestsModel = MessageRequestsViewModel(catalog: catalog, router: router, joinRequests: joinRequests)
        let requests = MessageRequestsViewController(
            viewModel: requestsModel,
            imagePipeline: imagePipeline,
            avatars: connections,
            // The faces wear the relation mark, as All's (#2088).
            relations: relations
        )
        requests.threadPreviewProvider = makeThreadPreview
        // A channel's join requests, pushed: answered there, its row in
        // Requests counts again (#2230).
        requests.onOpenJoinRequests = { [self, weak requestsModel] presenter, channel in
            let list = makeJoinRequests([channel]) { requestsModel?.refreshJoinRequests() }
            presenter.navigationController?.pushViewController(list, animated: true)
        }
        // The owner who asked to leave a channel from its row: its info
        // screen, where they hand it over (#2230).
        if channels != nil {
            conversations.onOpenChannelInfo = { [self] presenter, id in
                presenter.navigationController?.pushViewController(makeChannelInfo(id, onChange: {}), animated: true)
            }
        }
        // The Hidden requests list (#552): the same screen over the hidden
        // folder of the same catalog, so accepting one there lands in All.
        requests.hiddenRequestsProvider = { [self] in
            let hidden = MessageRequestsViewController(
                viewModel: MessageRequestsViewModel(catalog: catalog, router: router, folder: .hiddenRequests),
                imagePipeline: imagePipeline,
                avatars: connections,
                relations: relations
            )
            hidden.threadPreviewProvider = makeThreadPreview
            return hidden
        }
        let suggestions = SuggestionsViewController(
            viewModel: SuggestionsViewModel(
                repository: connections,
                router: router,
                deviceCache: deviceCache
            ),
            imagePipeline: imagePipeline
        )

        // Global search over the same catalog the surfaces share, so a query
        // costs no fetch for its two conversation sections — the inbox is
        // already in memory and is simply narrowed.
        let searchViewModel = InboxSearchViewModel(
            catalog: catalog,
            viewer: repository,
            people: people,
            recents: recentSearches
        )
        let searchResults = InboxSearchResultsViewController(
            viewModel: searchViewModel,
            imagePipeline: imagePipeline,
            avatars: connections,
            relations: relations
        )
        // A target, not a conversation — the same seam the compose picker rides,
        // so a result opens by exactly the path a picked contact does and neither
        // waits on a round trip.
        searchViewModel.onOpenConversation = { [router] target in
            switch target {
            case .existing(let conversationID):
                router.route(to: .conversation(conversationID))
            case .draft(let peer, let displayName, let handle):
                router.route(to: .messageUser(peer, stub: ProfileIdentityStub(
                    handle: handle, displayName: displayName
                )))
            }
        }

        // Three pages (#2230): the channels are in Chats.
        let inbox = MessagesInboxViewController(
            surfaces: [conversations, requests, suggestions],
            searchResults: searchResults,
            initialCategory: initialCategory
        )
        inbox.onTotalNewCountChange = onUnreadCountChange
        // The compose item (#2411): the "New message" sheet, over the inbox —
        // writing to someone, New group and New channel; the search under
        // the bar only finds.
        inbox.onCompose = { [weak inbox, self] in
            guard let inbox else { return }
            presentNewMessage(from: inbox)
        }
        return inbox
    }

    // MARK: - Channels (#2215, #2230)

    /// Where Create leaves the viewer (#2230).
    nonisolated enum ChannelLanding: Equatable, Sendable {
        /// From the "+" menu: Messages, on Chats, the thread pushed over it —
        /// the app's cross-tab routes (`.messages(.all)`, then
        /// `.conversation`). The back chevron returns to Chats: a native
        /// push closes with a native pop.
        case inMessages
        /// From the "New message" sheet (#2411): the thread pushed on the
        /// stack the inbox is on, as a new group's is.
        case onTheStack
    }

    /// The new channel's screen, for the "+" menu (#2230); nil with the
    /// channels off — the menu then has no entry for it. Presented over the
    /// shell like the menu's other destinations.
    public func makeChannelCreationViewController() -> UIViewController? {
        makeChannelCreationScreen(landing: .inMessages)
    }

    /// The new channel's screen, FULL SCREEN as every screen that makes
    /// something new (#3270): what a channel is, its name, description and
    /// who may join; Create closes it and lands in the channel's thread,
    /// opened by "You created the channel". A channel the viewer creates is
    /// not muted (#2230): they are the one posting.
    func makeChannelCreationScreen(landing: ChannelLanding) -> UINavigationController? {
        let navigation = UINavigationController()
        navigation.modalPresentationStyle = .fullScreen
        guard let screen = makeChannelCreation(landing: landing, in: navigation) else { return nil }
        screen.onCancel = { [weak navigation] in _ = navigation?.closePresentation() }
        // UIKit's own stack dresses nobody, and no sheet gives its ground any more.
        ScreenGroundRule.current.dress(screen)
        navigation.setViewControllers([screen], animated: false)
        PagePullDismissal.install(on: navigation)
        return navigation
    }

    /// The new channel's form, in `sheet`: its root (the "+" menu, full
    /// screen, with a ✕) or pushed in the "New message" sheet (#2411, the chevron back
    /// to it). Create closes `sheet`, then lands.
    func makeChannelCreation(landing: ChannelLanding, in sheet: UINavigationController) -> ChannelCreationViewController? {
        guard let channels else { return nil }
        let creation = ChannelCreationViewModel(service: channels)
        let screen = ChannelCreationViewController(viewModel: creation)
        creation.onCreated = { [weak sheet, weak screen, catalog, groupNotes, router] id in
            groupNotes.created[id] = .init(kind: .channel)
            // Chats, behind the thread, lists it.
            catalog.refresh()
            Self.leave(sheet, from: screen) {
                for route in Self.landingRoutes(for: id, landing: landing) { router.route(to: route) }
            }
        }
        return screen
    }

    /// Closes a creation's sheet, then lands: a route fired under a sheet on
    /// its way out would land behind it.
    ///
    /// ⚠️ ONLY FROM A SCREEN STILL UP (#3270): the answer may come once the
    /// viewer has closed the sheet or gone back, and nothing opens by itself
    /// then. Under a finger that is dragging it away, the finger decides.
    static func leave(
        _ sheet: UINavigationController?, from screen: UIViewController?, then land: @escaping @MainActor () -> Void
    ) {
        guard let sheet, let screen, sheet.presentingViewController != nil else { return }
        guard sheet.isBeingDismissed || sheet.topViewController !== screen else {
            _ = sheet.closePresentation(completion: land)
            return
        }
        sheet.transitionCoordinator?.animate(alongsideTransition: nil) { [weak sheet, weak screen] context in
            guard context.isCancelled else { return }
            // Past this transition: until then the sheet still counts as leaving.
            Task { @MainActor in leave(sheet, from: screen, then: land) }
        }
    }

    /// The routes Create takes to the new channel (#2230). Pure, for tests.
    nonisolated static func landingRoutes(for id: ConversationID, landing: ChannelLanding) -> [AppRoute] {
        switch landing {
        case .inMessages: [.messages(.all), .conversation(id)]
        case .onTheStack: [.conversation(id)]
        }
    }

    /// The join requests of `runChannels` (#2215); `onChange` when some were
    /// answered.
    private func makeJoinRequests(
        _ runChannels: [RunChannel], onChange: @escaping @MainActor () -> Void
    ) -> UIViewController {
        guard let channels else { return UIViewController() }
        let model = ChannelJoinRequestsViewModel(channels: runChannels, service: channels)
        model.onChange = { [catalog] in
            onChange()
            catalog.refresh()
        }
        let screen = ChannelJoinRequestsViewController(viewModel: model, imagePipeline: imagePipeline)
        screen.onOpenProfile = { [router] profileID, name in
            router.route(to: .profile(profileID, stub: ProfileIdentityStub(handle: nil, displayName: name)))
        }
        return screen
    }

    /// A channel's info screen (#2215); `onChange` tells the thread behind
    /// it that the channel changed.
    private func makeChannelInfo(_ id: ConversationID, onChange: @escaping @MainActor () -> Void) -> UIViewController {
        guard let channels else { return UIViewController() }
        let model = ChannelInfoViewModel(
            conversationID: id, service: channels,
            isMuted: { [catalog] in catalog.isMuted(id) },
            setMuted: { [catalog] muted, until, done in catalog.setMute(id, muted: muted, until: until, completion: done) },
            sharesShowcases: sharesShowcases
        )
        model.onChange = { [catalog] in
            onChange()
            catalog.refresh()
        }
        let screen = ChannelInfoViewController(viewModel: model, imagePipeline: imagePipeline, postsPage: postsPage())
        screen.onOpenProfile = { [router] profileID, name in
            router.route(to: .profile(profileID, stub: ProfileIdentityStub(handle: nil, displayName: name)))
        }
        // "Share as a Post" (#2216): the Text Post screen over the info
        // screen, the channel's card attached.
        screen.onShareAsPost = { [router] embed in router.route(to: .composeShowcase(embed)) }
        // Left: the row goes, and the viewer is back in the inbox.
        screen.onLeft = { [weak screen, catalog] in
            catalog.delete([id])
            catalog.refresh()
            screen?.navigationController?.popToRootViewController(animated: true)
        }
        return screen
    }

    // MARK: - Groups (#2214)

    /// A new group, pushed in the "New message" sheet (#2411): pick the
    /// people, then name it, then Create — which closes the sheet and lands
    /// in its thread, opened by "You created the group". Pushed rather than
    /// a second sheet over the first: one sheet, its chevron back to the
    /// people.
    func pushGroupCreation(in sheet: UINavigationController) {
        guard let groups else { return }
        let picker = makeMemberPicker(purpose: .create, excluded: [], title: "New Group", nextTitle: "Next")
        picker.onNext = { [weak sheet, catalog, groupNotes, router, imagePipeline] people in
            let creation = GroupCreationViewModel(members: people, service: groups)
            let screen = GroupNameViewController(viewModel: creation, imagePipeline: imagePipeline, profiles: groups)
            creation.onCreated = { [weak sheet, weak screen] id in
                groupNotes.created[id] = .init(kind: .group)
                // The inbox behind the thread lists it.
                catalog.refresh()
                Self.leave(sheet, from: screen) { router.route(to: .conversation(id)) }
            }
            sheet?.pushViewController(screen, animated: true)
        }
        sheet.pushViewController(picker, animated: true)
    }

    /// The member picker (#2214): the viewer's recent correspondents, the
    /// directory once typed into — never the viewer, nor `excluded`.
    private func makeMemberPicker(
        purpose: GroupMemberPickerViewModel.Purpose, excluded: Set<ProfileID>, title: String, nextTitle: String
    ) -> GroupMemberPickerViewController {
        let recents = catalog.directConversations().compactMap(PersonDisplayModel.init(recent:))
        let model = GroupMemberPickerViewModel(purpose: purpose, recents: recents, directory: people, excluded: excluded)
        if let groups {
            Task { @MainActor [weak model] in
                guard let viewer = try? await groups.viewerProfileID() else { return }
                model?.exclude([viewer])
            }
        }
        return GroupMemberPickerViewController(
            viewModel: model, title: title, nextTitle: nextTitle, imagePipeline: imagePipeline,
            avatars: connections
        )
    }

    /// A group's info screen (#2214); `onChange` tells the thread behind it
    /// that the group changed.
    private func makeGroupInfo(_ id: ConversationID, onChange: @escaping @MainActor () -> Void) -> UIViewController {
        guard let groups else { return UIViewController() }
        let model = GroupInfoViewModel(
            conversationID: id, service: groups,
            isMuted: { [catalog] in catalog.isMuted(id) },
            setMuted: { [catalog] muted, until, done in catalog.setMute(id, muted: muted, until: until, completion: done) }
        )
        model.onChange = onChange
        let screen = GroupInfoViewController(viewModel: model, imagePipeline: imagePipeline, postsPage: postsPage())
        screen.onOpenProfile = { [router] profileID, name in
            router.route(to: .profile(profileID, stub: ProfileIdentityStub(handle: nil, displayName: name)))
        }
        screen.onAddMembers = { [self] presenter, excluded, memberCount, completion in
            let picker = makeMemberPicker(
                purpose: .add(memberCount: memberCount), excluded: excluded, title: "Add Members", nextTitle: "Add"
            )
            let sheet = UINavigationController(rootViewController: picker)
            sheet.adoptSheet()
            picker.onCancel = { [weak sheet] in _ = sheet?.closePresentation() }
            picker.onNext = { [weak sheet] people in
                _ = sheet?.closePresentation()
                completion(people.map(\.id))
            }
            presenter.present(sheet, animated: true)
        }
        // Left: the row goes, and the viewer is back in the inbox.
        screen.onLeft = { [weak screen, catalog] in
            catalog.delete([id])
            catalog.refresh()
            screen?.navigationController?.popToRootViewController(animated: true)
        }
        return screen
    }

    /// What a group's or a channel's thread needs (#2214, #2215); nil with
    /// neither.
    private func groupThreadContext() -> GroupThreadContext? {
        guard let conversationService = groups ?? channels.map({ $0 as any GroupChatServicing }) else { return nil }
        var context = GroupThreadContext(
            service: conversationService,
            makeInfo: { [self] id, onChange in makeGroupInfo(id, onChange: onChange) },
            openProfile: { [router] id, name in
                router.route(to: .profile(id, stub: name.isEmpty ? nil : ProfileIdentityStub(handle: nil, displayName: name)))
            },
            createdAt: { [groupNotes] id in groupNotes.created[id]?.date },
            knownKind: { [directory, groupNotes] id in
                directory.summary(for: id)?.kind ?? groupNotes.created[id]?.kind
            }
        )
        context.kinds = Set((groups == nil ? [] : [.group]) + (channels == nil ? [] : [.channel]))
        // A channel's row (#2215), and a followed public group's (#2217):
        // drawn as such from the push's first frame.
        context.knownIdentity = { [directory] id in directory.summary(for: id)?.identity }
        // A group's row (#2233): the thread's pill wears its picture at once.
        context.knownGroupRow = { [directory] id in
            guard let row = directory.summary(for: id), row.kind == .group else { return nil }
            return (title: row.title, faces: row.memberFaces)
        }
        // Joined, followed or left — a channel (#2215), a public group
        // (#2217): the inbox reads its rows again.
        context.onMembershipChange = { [catalog] id, left in
            if left { catalog.delete([id]) } else { catalog.restore(id) }
            catalog.refresh()
        }
        if channels != nil {
            context.makeChannelInfo = { [self] id, onChange in makeChannelInfo(id, onChange: onChange) }
        }
        return context
    }

    public func makeConversationViewController(for conversationID: ConversationID) -> UIViewController {
        makeConversationViewController(target: .existing(conversationID))
    }

    /// The thread opened at `messageID` (#2722): a message's push.
    public func makeConversationViewController(
        for conversationID: ConversationID, at messageID: String
    ) -> UIViewController {
        makeConversationViewController(target: .existing(conversationID), openingMessageID: messageID)
    }

    /// A channel's thread from a showcase (#3053): the card's channel on the
    /// push's first frame, its history held while the viewer may not read it.
    public func makeChannelViewController(opening: ChannelOpening) -> UIViewController {
        makeConversationViewController(target: .existing(opening.channel.conversationID), channelOpening: opening)
    }

    /// The same thread for the map's hero (#3229): a flight's destination.
    public func makeFlownChannelViewController(opening: ChannelOpening) -> UIViewController {
        let thread = makeConversationViewController(
            target: .existing(opening.channel.conversationID), channelOpening: opening,
            screen: ChannelFlownThreadViewController.self
        )
        thread.hidesBottomBarWhenPushed = false
        return thread
    }

    func makeConversationViewController(
        target: ConversationTarget, prefill: String = "", openingMessageID: String? = nil,
        channelOpening: ChannelOpening? = nil,
        screen: ConversationThreadViewController.Type = ConversationThreadViewController.self
    ) -> UIViewController {
        let viewModel = ConversationViewModel(
            target: target,
            repository: repository,
            directory: directory,
            router: router
        )
        viewModel.deviceCache = deviceCache
        // Reading a thread is an inbox event, not just a thread event: the row
        // has to leave Unread. Applied immediately — before the server write —
        // so the list underneath is already correct during the back swipe,
        // with a rollback if the write turns out to fail.
        viewModel.onDidMarkRead = { [catalog] id in catalog.markRead(id) }
        viewModel.onMarkReadDidFail = { [catalog] id in catalog.markReadDidFail(id) }
        // Sending changes the row's preview, time and position — all of which
        // the list underneath has to show before the viewer swipes back to it.
        viewModel.onDidSendMessage = { [catalog] id, message in
            catalog.recordSentMessage(message, in: id)
        }
        viewModel.onDidUploadMedia = { [imagePipeline] image, url in imagePipeline.store(image, for: url) }
        // A draft that just became real: the inbox has never heard of it, so
        // the viewer would otherwise swipe back from a thread they started to
        // a list without it.
        viewModel.onDidResolveConversation = { [catalog] _ in catalog.refresh() }
        return makeThreadScreen(
            viewModel, mode: .full, prefill: prefill, openingMessageID: openingMessageID, channelOpening: channelOpening,
            screen: screen
        )
    }

    /// A conversation: the text post's screen, built from ThreadKit's pieces
    /// (#2380), driving this view model.
    ///
    /// For a pushed thread it is called AFTER the inbox callbacks are wired on
    /// the view model, so mark-read, sends and draft resolution report back to
    /// the inbox — the driver never touches those four.
    private func makeThreadScreen(
        _ viewModel: ConversationViewModel,
        mode: ConversationThreadMode,
        prefill: String,
        openingMessageID: String? = nil,
        channelOpening: ChannelOpening? = nil,
        screen: ConversationThreadViewController.Type = ConversationThreadViewController.self
    ) -> UIViewController {
        let driver = ConversationThreadDriver(
            viewModel: viewModel,
            viewer: repository,
            avatars: connections,
            // The thread's pin is the inbox's: a peek offers no pinning.
            pins: mode == .full ? catalog : nil,
            mediaPicker: mode == .full ? mediaPicker : nil,
            groupContext: groupThreadContext(),
            postSharing: mode == .full ? postSharing : nil,
            // A peek opens nothing in place: the route, as before (#2721).
            postReader: mode == .full ? postReader : nil
        )
        driver.openingMessageID = openingMessageID
        driver.channelOpening = channelOpening
        return screen.init(
            driver: driver,
            mode: mode,
            prefill: prefill,
            imagePipeline: imagePipeline,
            presence: presence,
            voicePlayed: voicePlayed,
            socialGraph: socialGraph,
            followRelations: followRelations,
            entities: entities
        )
    }

    /// A thread with `profileID`, opened before anyone knows whether one
    /// exists. Synchronous by design — see `ConversationTarget.draft`.
    public func makeDraftConversationViewController(
        with profileID: ProfileID,
        displayName: String,
        prefill: String
    ) -> UIViewController {
        makeConversationViewController(
            target: .draft(peer: profileID, displayName: displayName), prefill: prefill
        )
    }

    /// Suggestions per page. `-new-message-page-size <n>` shrinks it in DEBUG:
    /// the mock social graph yields only a handful of candidates, so at the
    /// shipping page size the first page is also the last and the pagination
    /// path is unreachable in the simulator.
    private static var suggestionPageSize: Int {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let size = LaunchArgument.newMessagePageSize.intValue(in: arguments), size > 0 {
            return size
        }
        #endif
        return 20
    }

}

/// What this session did to groups that chat.v1 doesn't carry yet (#2214):
/// the groups and channels the viewer created, and when — their thread opens
/// with "You created the group". In memory, for the builder's (the app's) life.
@MainActor
final class GroupSessionNotes {
    struct Creation {
        let kind: ConversationKind
        let date = Date()
    }

    var created: [ConversationID: Creation] = [:]
}
