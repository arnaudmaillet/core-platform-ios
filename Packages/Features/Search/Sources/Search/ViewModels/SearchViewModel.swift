import AuthInterface
import CoreModels
import CoreNavigation
import CoreNetworking
import CoreStorage
import DesignSystem
import Foundation
import LocalStore

@MainActor
public final class SearchViewModel {
    /// The screen has three resting shapes, and which one is showing is
    /// decided here rather than by the view.
    ///
    /// ⚠️ **The flow is submit-driven**, which is the thing to hold on to when
    /// reading the rest of this type. Typing narrows the *history*; it does
    /// not search. Only `submitQuery` reaches the network, and only
    /// `submitQuery` writes to the history — see its doc comment for why the
    /// two go together.
    public nonisolated enum Phase: Equatable, Sendable {
        /// The resting screen: the history, and who is worth looking at.
        case explore(ExploreDisplayModel)
        /// Typing. `rows` is the history filtered by what has been typed,
        /// followed by whatever `search.v1.Suggest` completes it to. Either
        /// half can be empty — most often both are, early in a query — and the
        /// view says so rather than showing a blank list.
        case suggesting(query: String, rows: [SearchRowDisplayModel])
        case loading
        case results([SearchResultDisplayModel])
        /// A submitted query that matched nothing.
        case empty(query: String)
        case failed(message: String)
    }

    public var onPhaseChange: ((Phase) -> Void)?

    /// Fires when the view model changes the query itself — tapping a recent
    /// row — so the search field can follow. Never fires for text the viewer
    /// typed; that would be the field being told what it just said.
    public var onQueryTextChange: ((String) -> Void)?

    private let repository: any SearchProviding
    private let router: (any Router)?
    private let recentSearches: RecentSearchStore?
    private let explore: (any ExploreProviding)?
    private let metadata: (any ProfileMetadataProviding)?
    private let pageSize: Int32
    private let trendingLimit: Int
    private let creatorLimit: Int
    private let suggestLimit: Int32
    private let suggestDebounce: Duration

    private var phase: Phase = .explore(ExploreDisplayModel(recents: [], hiddenRecentCount: 0)) {
        didSet { onPhaseChange?(phase) }
    }
    private var query = ""

    /// What was last SUBMITTED, as opposed to what is in the field.
    ///
    /// ⚠️ THE TWO DIVERGE, and re-running the wrong one is a real answer to a
    /// question nobody asked. `query` follows every keystroke — `queryChanged`
    /// assigns it — so it means "what the field says". A filter change has to
    /// re-run what the viewer actually SEARCHED for.
    ///
    /// It happens to be safe today to re-run `query` instead, because typing
    /// moves the phase to `.suggesting` and a filter change is only a re-run
    /// while results are showing — so the two are equal exactly when it
    /// matters. That is an invariant held by two methods a hundred lines
    /// apart, and it is one edit away from being false. This says it outright.
    private var submittedQuery = ""
    private var postsTask: Task<Void, Never>?

    // MARK: Paging (#612)

    /// Where each answer's next page starts; nil when it has no more.
    private var postsNextToken: String?
    private var peopleNextToken: String?
    /// The page each answer is fetching — one at a time per answer.
    private var postsPageLoad: Task<Void, Never>?
    private var peoplePageLoad: Task<Void, Never>?
    /// A page that adds nothing new (every row already shown) leaves no new
    /// row to ask again, so the next one is asked at once — at most this many
    /// in a row.
    static let maxEmptyPagesInARow = 5
    /// Whether the Recent section is showing everything or just the first
    /// window of it. Sticky for the life of the screen: a viewer who expanded
    /// the list has said they want the long version, and collapsing it again
    /// behind their back on the next keystroke would undo that.
    private var recentsExpanded = false
    private var searchTask: Task<Void, Never>?

    /// The trending section, held across phase changes.
    ///
    /// Fetched once per screen rather than on every return to explore: the
    /// corpus does not change between a viewer typing and clearing the field,
    /// and re-fetching would restart the rows' avatar loads and flash the
    /// skeleton back over people they were already looking at.
    private var trending: TrendingState
    private var trendingTask: Task<Void, Never>?
    /// The trending people on the device (#893): what the screen opens on at
    /// a cold start, offline included. Nil: memory only (tests, previews).
    private let localCache: SearchLocalCache?
    private let now: () -> Date
    /// The stored list is on screen and its age says to ask again: a fetch
    /// that answers replaces it; one that fails keeps it.
    private var trendingRevalidates = false
    /// Whether `trending` came from the device and no answer replaced it.
    private var trendingIsStored = false
    /// Whether this screen fetched the corpus: only then are its rows written
    /// back (their contexts land a moment later). A stored list inside its
    /// window is never rewritten, or its age would never grow.
    private var trendingFetched = false
    /// What was last written, so an unchanged list is not written again.
    private var storedTrending: [ExploreCreator]?
    /// Whose fetched list it is: the viewer captured before the fetch, so a
    /// list landing after a switch is dropped by the store.
    private var trendingWriter: LocalStoreViewer?

    /// The completions last fetched, and what they were for.
    ///
    /// Held so a history edit mid-typing can re-render the local half without
    /// throwing away the remote half — and so a keystroke that narrows a
    /// query does not blank the list while the next fetch is in flight.
    private var cachedSuggestions: (query: String, rows: [SearchRowDisplayModel])?
    private var suggestTask: Task<Void, Never>?

    /// Pictures resolved this session, overlaid onto every list that shows the
    /// person — so someone seen once in Suggestions is already complete when
    /// they turn up in the history or in a result.
    private var resolvedMetadata: [ProfileID: ProfileRowMetadata] = [:]
    private var metadataTask: Task<Void, Never>?
    /// Who `resolvedMetadata` was read for (#2853).
    private var answersViewer = SearchAnswersViewer()
    /// Who the task in flight asks about: a newer ask replaces the task, never these people (#2853).
    private var metadataPending: Set<ProfileID> = []
    /// The app's follow channel (#896): a follow or an unfollow accepted on any
    /// screen re-draws the person's row ("Following", or their followers).
    private var followSubscription: FollowGraphSubscription?
    /// Hears the app's viewer changes for as long as this model lives
    /// (#978, #2376). Nil channel (tests): none is heard.
    private var viewerObservation: ViewerEventSubscription?
    private var activeProfileObservation: ViewerEventSubscription?

    public convenience init(
        repository: any SearchProviding,
        router: (any Router)? = nil,
        recentSearches: RecentSearchStore? = nil,
        explore: (any ExploreProviding)? = nil,
        metadata: (any ProfileMetadataProviding)? = nil,
        pageSize: Int32 = 25,
        trendingLimit: Int = 30,
        creatorLimit: Int = 12,
        suggestLimit: Int32 = 8,
        suggestDebounce: Duration = .milliseconds(200),
        followEvents: FollowGraphEvents? = nil,
        viewerEvents: ViewerEvents? = nil
    ) {
        self.init(
            repository: repository, router: router, recentSearches: recentSearches, explore: explore,
            metadata: metadata, pageSize: pageSize, trendingLimit: trendingLimit, creatorLimit: creatorLimit,
            suggestLimit: suggestLimit, suggestDebounce: suggestDebounce, localCache: nil, followEvents: followEvents,
            viewerEvents: viewerEvents
        )
    }

    /// `localCache`: the trending people on the device (#893). `now` is the
    /// clock their freshness is judged by.
    init(
        repository: any SearchProviding,
        router: (any Router)? = nil,
        recentSearches: RecentSearchStore? = nil,
        explore: (any ExploreProviding)? = nil,
        metadata: (any ProfileMetadataProviding)? = nil,
        pageSize: Int32 = 25,
        trendingLimit: Int = 30,
        creatorLimit: Int = 12,
        suggestLimit: Int32 = 8,
        suggestDebounce: Duration = .milliseconds(200),
        localCache: SearchLocalCache?,
        now: @escaping () -> Date = Date.init,
        followEvents: FollowGraphEvents? = nil,
        viewerEvents: ViewerEvents? = nil
    ) {
        self.localCache = localCache
        self.now = now
        self.repository = repository
        self.router = router
        self.recentSearches = recentSearches
        self.explore = explore
        self.metadata = metadata
        self.pageSize = pageSize
        self.trendingLimit = trendingLimit
        self.creatorLimit = creatorLimit
        self.suggestLimit = suggestLimit
        self.suggestDebounce = suggestDebounce
        trending = explore == nil ? .unavailable : .loading
        // The last trending people, on the first frame (#893). Inside their
        // window they are not asked for again; past it, they revalidate.
        if explore != nil, let stored = localCache?.trending() {
            trending = .loaded(creators: stored.creators)
            trendingIsStored = true
            storedTrending = stored.creators
            trendingRevalidates = !LocalStorePolicy.isFresh(
                fetchedAt: stored.fetchedAt, window: LocalStorePolicy.trendingRevalidation, now: now()
            )
        }
        // Weak: the channel holds the handler, the handler must not hold this.
        followSubscription = followEvents?.subscribeOnMain { [weak self] change in
            self?.applyFollowChange(change)
        }
        viewerObservation = viewerEvents?.onViewerChange { [weak self] in
            self?.viewerDidChange()
        }
        activeProfileObservation = viewerEvents?.onActiveProfileChange { [weak self] _ in
            self?.answersViewer.profileSwitched()
        }
    }

    /// A follow the graph accepted elsewhere (a profile pushed from these
    /// results, a feed's "+"): the person's row says so at once, and a
    /// Following scope gains or loses them. A person never resolved stays
    /// unresolved — their read, when it lands, already includes it
    /// (`ProfileMetadataRepository.applyFollowChange`).
    private func applyFollowChange(_ change: FollowChange) {
        guard let known = resolvedMetadata[change.profileID], known.isFollowed != change.isFollowing else { return }
        resolvedMetadata[change.profileID] = known.following(change.isFollowing)
        rerenderWithAvatars()
    }

    /// ⚠️ THE ROWS ARE THE VIEWER'S (#978). A Search screen can stay pushed across a profile switch or a
    /// sign-out and a sign-in, and what it shows about each person — "Following", the Following scope — was
    /// read for the previous viewer. It forgets those answers and asks again for whatever it is showing: the
    /// history and the trending people, the typeahead, or the submitted search, from the top. The metadata
    /// repository has already reset itself for the new viewer (`AppContainer.observeViewerTransitions`).
    /// ⚠️ UNLESS THEY WERE READ FOR THIS VERY VIEWER (#2853, `SearchAnswersViewer`): they hold, and go back
    /// into the device store the cache coordinator emptied just before this runs.
    func viewerDidChange() {
        if answersViewer.holds(for: localCache?.viewer) {
            let known = resolvedMetadata.filter { !$0.value.saysNothing }
            localCache?.storeContexts(known.mapValues(\.rowContext), as: localCache?.viewer)
            storedTrending = nil
            return persistTrending()
        }
        answersViewer = SearchAnswersViewer()
        metadataTask?.cancel()
        metadataTask = nil
        metadataPending = []
        resolvedMetadata = [:]
        switch phase {
        case .explore:
            showExplore()
        case .suggesting:
            queryChanged(query)
        case .loading, .results, .empty, .failed:
            let submitted = submittedQuery
            guard !submitted.isEmpty else { return showExplore() }
            searchTask?.cancel()
            searchTask = Task { [weak self] in
                await self?.runSearch(submitted)
            }
        }
    }

    // MARK: - Inputs

    /// Re-reads the history and shows the resting screen. Called when the
    /// screen appears, and whenever the field is emptied.
    public func showExplore() {
        searchTask?.cancel()
        let model = exploreModel()
        phase = .explore(model)
        loadTrendingIfNeeded()
        // Both lists on this screen, in one pass — the cache makes a person
        // seen in Suggestions free when they turn up in the history too.
        resolveAvatars(for: peopleNeedingAvatars(in: model.recents)
            + model.trending.creators.filter { resolvedMetadata[$0.id] == nil }.map(\.id))
    }

    /// Called on every keystroke.
    ///
    /// Narrows the history immediately, then asks `search.v1.Suggest` for
    /// completions. **It still does not search** — `Suggest` answers with text
    /// to finish typing, not with people, and the results page is still
    /// something the viewer has to ask for.
    ///
    /// The local half lands synchronously and the remote half arrives after a
    /// debounce, in that order, because the history is free and the network is
    /// not: a list that waited for the round trip would show nothing for the
    /// first 200ms of every query it could already have answered.
    public func queryChanged(_ text: String) {
        query = text
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return showExplore() }

        searchTask?.cancel()
        suggestTask?.cancel()
        let rows = suggestionRows(for: trimmed)
        phase = .suggesting(query: trimmed, rows: rows)
        resolveAvatars(for: peopleNeedingAvatars(in: rows))

        suggestTask = Task { [weak self] in
            guard let self else { return }
            // Debounced, so a fast typist spends one round trip rather than
            // one per letter.
            try? await Task.sleep(for: self.suggestDebounce)
            guard !Task.isCancelled else { return }
            await self.loadSuggestions(for: trimmed)
        }
    }

    /// How the engine is asked to order results. Owned here rather than by the view controller because it is part of
    /// the REQUEST, not of the bar: the screen can be rebuilt around it and the pick has to survive.
    /// ⚠️ `.popularity`, NOT `.relevance`, AND THAT IS A PRODUCT DECISION RATHER THAN A DEFAULT LEFT ALONE.
    ///
    /// `search.v1` defaults to RELEVANCE — best text match — and that was this screen's default until the filter tray
    /// got its ranking dimension. The tray's four segments are Trending / Newest / Most liked / Most commented:
    /// relevance is not one of them, so leaving it in effect meant the sheet opened showing "Trending" selected while
    /// the engine was ranking by something else. A control that misreports the state it controls is worse than a
    /// coarser default.
    ///
    /// So the first segment is true: Trending is POPULARITY, and it is what runs until the viewer picks otherwise.
    /// Relevance is unreachable from the tray by design — if best-text-match should be offered, it needs a fifth
    /// segment, not a silent default.
    public private(set) var sortOrder: SearchSortOrder = .popularity

    /// The POSTS the last submitted search matched, as ids.
    ///
    /// ⚠️ ALONGSIDE THE PHASE, NOT INSIDE IT. The phase describes the PEOPLE
    /// answer, which is what the search screen has always rendered; folding a
    /// second answer into it would mean every existing `case .results` had to
    /// learn about posts. The results screen reads both, and the two searches
    /// can legitimately disagree — people found, no posts, or the reverse.
    public private(set) var postResults: [PostID] = [] {
        didSet { onPostResultsChange?(postResults) }
    }


    /// ⚠️ ITS OWN CHANNEL, and it earned one the hard way. The post answer
    /// used to ride the phase: the screen read `postResults` whenever a phase
    /// arrived. Two searches, one notification — so a post answer landing after
    /// the people answer was never announced, and worse, when the people search
    /// matched NOBODY the phase went `.empty` and stayed there, so a query with
    /// posts and no people showed an empty Posts tab. Filmed on "harbour",
    /// which is exactly that query.
    public var onPostResultsChange: (([PostID]) -> Void)?

    /// The POST search of the last submitted query failed (#798).
    ///
    /// ⚠️ A FAILURE IS NOT "NO POSTS". The post answer used to be read through
    /// `try?`, so a request that never came back published `[]` — the same
    /// value as a query that matched nothing, and the Posts tab said "No
    /// results" about a search it never ran. Kept alongside `postResults`, like
    /// it, and announced through `onPostResultsChange`, which is the one
    /// channel the Posts tab re-reads on.
    public private(set) var postsFailed = false
    /// The post search is out and nothing of its answer is shown yet — what
    /// the Posts tab shows as loading, whatever the people answer is doing
    /// (a Try Again after the people answer has landed, #798).
    public private(set) var isSearchingPosts = false
    /// What the Posts tab says when its search failed.
    nonisolated static let postsFailureMessage = "Couldn't search posts."
    /// What the Posts tab says about ITS failure: `postsFailureMessage`, or
    /// "You're offline" when that is why (#794). Read while `postsFailed`.
    public private(set) var postsFailureText = SearchViewModel.postsFailureMessage

    /// A next page of POSTS starting (true) and landing (false) — the Posts
    /// tab's footer spinner (#612).
    public var onPostsPagingChange: ((Bool) -> Void)?
    /// The same for PEOPLE — the Users tab's footer spinner (#612).
    public var onPeoplePagingChange: ((Bool) -> Void)?
    /// Whether the posts answer has another page.
    public var hasMorePosts: Bool { postsNextToken != nil }
    /// Whether the people answer has another page.
    public var hasMorePeople: Bool { peopleNextToken != nil }

    /// What the screen is showing right now, for a view that arrives AFTER the
    /// phase it needs. The results screen is pushed once the answer is already
    /// in flight, so it has to ask rather than wait to be told.
    public var currentPhase: Phase { phase }

    /// The text that was actually searched for, for a header that has to show
    /// it. Not `query`, which follows the field — see `submittedQuery`.
    public var submittedQueryText: String { submittedQuery }

    /// Whose results are shown. See `SearchScope` — this filters the answer on
    /// screen, never the query.
    public private(set) var scope: SearchScope = .everyone

    /// The answer as it came back, before the scope narrowed it.
    ///
    /// ⚠️ KEPT SEPARATELY BECAUSE THE FILTER IS NOT DESTRUCTIVE. Narrowing to
    /// Following and back has to give the same list, and the follow state each
    /// row is judged on ARRIVES LATE — `search.v1` says nothing about the
    /// viewer's relationship to a hit, so it is a second read. Filtering the
    /// published list in place would have thrown away the rows that had not
    /// been judged yet.
    private var unfilteredResults: [SearchResultDisplayModel] = []

    // ⚠️ THERE IS NO `onSortOrderChange`, AND THERE WAS. It existed so the
    // bar could redraw a menu's checkmark when the order changed from
    // elsewhere. The tray is a sheet now: it is built at PRESENTATION from
    // `sortOrder`, and it is the only thing that changes the order while it is
    // open — so it already knows. An unread callback is a subscription nobody
    // holds, and this file kept firing it.

    /// Picks an order and, if there is a search on screen, runs it again.
    ///
    /// ⚠️ RE-RUNS RATHER THAN RE-SORTS. The engine ranks the whole index and answers with a page of it; re-ordering
    /// the page the client happens to hold would show the viewer the *same* people in a different order and call it
    /// "most recent", which is a different and wrong answer.
    ///
    /// ⚠️ AND IT DOES NOT RE-RECORD THE QUERY. Going through `submitQuery` would write the same text to the recent
    /// searches once per filter change; the search is re-run directly for that reason. Narrows what is on screen. No
    /// round trip: the scope is not on the wire.
    ///
    /// ⚠️ RE-PUBLISHES RATHER THAN RE-SEARCHES, which is the opposite of `setSortOrder`. An order is a question for
    /// the engine — it ranks the whole index and answers with a page. A scope is a question about the page already
    /// held, and asking the server again would return the same rows in the same order to filter identically.
    public func setScope(_ scope: SearchScope) {
        guard scope != self.scope else { return }
        self.scope = scope
        guard case .results = phase else { return }
        publishResults()
    }

    /// Re-emits the last SUBMITTED answer, discarding whatever the typeahead
    /// left behind.
    ///
    /// ⚠️ THIS EXISTS BECAUSE ONE VIEW MODEL NOW SERVES TWO SCREENS. A refine
    /// screen is pushed over the answer and shares this instance, so typing in
    /// it drives the phase to `.suggesting` — which is right for the screen
    /// being typed in and wrong for the one underneath, whose whole content is
    /// an answer. Cancelling has to put back what the answer was, or the screen
    /// it returns to renders a typeahead it never asked for.
    ///
    /// ⚠️ NOT THE SAME AS RE-RUNNING. Nothing is fetched: the answer is still
    /// held, and asking the engine again for a question already answered would
    /// spend a round trip to arrive at the same rows.
    public func restoreSubmittedAnswer() {
        guard !submittedQuery.isEmpty else { return showExplore() }
        publishResults()
    }

    /// Publishes `unfilteredResults` through the current scope.
    ///
    /// ⚠️ AN EMPTY SCOPE IS NOT AN EMPTY SEARCH. "Following" matching nobody
    /// still means the search found people — so it keeps the `.results` phase
    /// with no rows rather than falling into `.empty`, whose copy says nothing
    /// matched the query. The screen tells the two apart; conflating them would
    /// blame the query for a filter.
    private func publishResults() {
        phase = .results(filtered(unfilteredResults))
    }

    private func filtered(_ models: [SearchResultDisplayModel]) -> [SearchResultDisplayModel] {
        switch scope {
        case .everyone:
            models
        case .following:
            // ⚠️ Unresolved metadata is NOT "not followed". A row whose second
            // read has not landed is unjudged, and dropping it would make the
            // list shrink and grow as answers trickle in.
            models.filter { resolvedMetadata[$0.id]?.isFollowed ?? false }
        }
    }

    public func setSortOrder(_ order: SearchSortOrder) {
        guard order != sortOrder else { return }
        sortOrder = order

        // Nothing has been searched for yet — the pick is remembered and takes
        // effect on the next submit. Re-running here would search for "".
        let trimmed = submittedQuery
        guard !trimmed.isEmpty, isShowingSearchResults else { return }
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            await self?.runSearch(trimmed)
        }
    }

    /// Whether the screen is showing (or fetching) the answer to a submitted
    /// search, as opposed to the history or the typeahead. A filter change is
    /// only a re-run when there is an answer for it to change.
    private var isShowingSearchResults: Bool {
        switch phase {
        case .loading, .results, .empty, .failed: true
        case .explore, .suggesting: false
        }
    }

    /// The viewer pressed Search — the one input that searches, and the one
    /// that writes to the history.
    ///
    /// **The two are the same event on purpose.** Submission is what makes a
    /// search a *recent* search: recording as the viewer typed would leave
    /// "g", "gr", "gra" and "grac" behind every search for "grace" — four rows
    /// nobody searched for, each one a thing to delete.
    public func submitQuery(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // One `#tag` and nothing else is a place, not a query (#524): it
        // opens the tag's posts, and is remembered like any search.
        if let tag = Self.hashtag(in: trimmed) {
            query = trimmed
            recentSearches?.recordQuery(trimmed)
            router?.route(to: .hashtag(tag))
            return
        }
        query = trimmed
        submittedQuery = trimmed
        recentSearches?.recordQuery(trimmed)

        searchTask?.cancel()
        searchTask = Task { [weak self] in
            await self?.runSearch(trimmed)
        }
    }

    /// The tag when `text` is exactly one `#tag`, lowercased, without its `#`.
    static func hashtag(in text: String) -> String? {
        let entities = TextEntityScanner.entities(in: text)
        guard entities.count == 1, let entity = entities.first, entity.kind == .hashtag,
              entity.range.location == 0, entity.range.length == (text as NSString).length
        else { return nil }
        return entity.value
    }

    /// A text row was tapped — a remembered search, a remembered person, or a
    /// live completion.
    ///
    /// **A row that names a PERSON opens that person, in one tap.** It used to
    /// run their name as a search, which landed on a results list where the
    /// viewer had to tap the same person a second time; the row already knows
    /// the id, so the search was a detour through a screen nobody asked for.
    /// Rows that name a *query* still search — see `SearchRowDisplayModel.Action`.
    ///
    /// Read from the phase rather than the store, because a completion is not
    /// in the store — the rows on screen are the only place all three kinds
    /// exist together.
    public func didSelectRow(_ id: String) {
        let row: SearchRowDisplayModel? = switch phase {
        case .explore(let model): model.recents.first { $0.id == id }
        case .suggesting(_, let rows): rows.first { $0.id == id }
        case .loading, .results, .empty, .failed: nil
        }
        guard let row else { return }

        switch row.action {
        case .search:
            // The field has to follow, or the screen would show results for a
            // query the search bar is not displaying.
            onQueryTextChange?(row.text)
            submitQuery(row.text)
        case .openHashtag(let tag):
            onQueryTextChange?(row.text)
            recentSearches?.recordQuery(row.text)
            router?.route(to: .hashtag(tag))
        case .openProfile(let profileID, let handle, let displayName, let avatarURL):
            openProfile(
                id: profileID, handle: handle, displayName: displayName,
                // Whatever the row was drawn with, plus anything resolved
                // since — so the history keeps the picture rather than
                // re-recording the person with less than is known.
                avatarURL: avatarURL ?? resolvedMetadata[profileID]?.avatarURL
            )
        }
    }

    /// Opens a person and remembers that it happened.
    ///
    /// **Recording is what keeps the history honest now that tapping a person
    /// no longer runs a search.** The search used to be the thing that got
    /// written down; without this, opening someone from Suggestions would
    /// leave no trace and the Recent list would only ever know about typed
    /// queries.
    private func openProfile(
        id: ProfileID, handle: String, displayName: String?, avatarURL: URL? = nil
    ) {
        recentSearches?.recordProfile(
            id: id.rawValue, displayName: displayName ?? handle, handle: handle,
            avatarURL: avatarURL?.absoluteString
        )
        // Only a name we actually have becomes a stub — see `SearchRowDisplayModel.Action.openProfile`.
        //
        // ⚠️ THE FOLLOW STATE TRAVELS WITH IT, and leaving it out was a visible defect rather than a missing nicety.
        // The stub's own note says why: without it "the router can only build the stranger variant, which then
        // relabels itself when the relationship read comes back — a visible flicker".
        //
        // Measured with `-profile-navbar-audit`, opening a person from the results screen:
        //
        //     rebuild items=3 custom=1 state=edit   idle
        //     rebuild items=1 custom=0 state=follow DURING-TRANSITION
        //
        // Two builds, the second one mid-push — and a bar rebuilt during a transition cannot interpolate, so the
        // header's bubbles appeared instead of arriving. Opening the viewer's own profile, which needs no
        // relationship read, logs one idle build and animates correctly.
        //
        // This screen has known the answer the whole time: it is the same `isFollowed` the row draws its "Following"
        // context from.
        let stub = displayName.map {
            ProfileIdentityStub(
                handle: handle,
                displayName: $0,
                isFollowing: resolvedMetadata[id]?.isFollowed
            )
        }
        router?.route(to: .profile(id, stub: stub))
        // The resting screen is what they come back to, and it now has one
        // more row in it.
        refreshRecentsIfShowing()
    }

    /// The ✕ on a remembered row.
    public func didDeleteRecent(_ id: RecentSearch.ID) {
        recentSearches?.remove(id: id)
        refreshRecentsIfShowing()
    }

    /// "Clear all" in the section header.
    public func didClearRecents() {
        recentSearches?.clear()
        // Nothing is being held back from an empty history, so the expansion
        // is meaningless now and would otherwise silently apply to whatever
        // the viewer searches next.
        recentsExpanded = false
        refreshRecentsIfShowing()
    }

    /// The "See more" row. One-way: the list has no second page, because the
    /// store's own cap is what bounds it.
    public func didRequestMoreRecents() {
        recentsExpanded = true
        refreshRecentsIfShowing()
    }

    /// Result tapped — hand off to cross-feature routing. Search never imports
    /// Profile; it only emits a route. The identity slice the row already
    /// renders rides along so the profile screen composes its navigation
    /// chrome before the push animates.
    public func didSelectResult(_ id: ProfileID) {
        guard case .results(let models) = phase, let hit = models.first(where: { $0.id == id }) else {
            return router?.route(to: .profile(id, stub: nil)) ?? ()
        }
        // The display model's handle carries the "@" sigil; the stub is raw.
        openProfile(
            id: id,
            handle: String(hit.handle.dropFirst(hit.handle.hasPrefix("@") ? 1 : 0)),
            displayName: hit.displayName,
            avatarURL: hit.avatarURL ?? resolvedMetadata[id]?.avatarURL
        )
    }

    // MARK: - Recents

    private func exploreModel() -> ExploreDisplayModel {
        let model = ExploreDisplayModel(
            window: RecentSearchStore.window(
                over: recentSearches?.recents ?? [],
                expanded: recentsExpanded
            ),
            trending: trending
        )
        return ExploreDisplayModel(
            recents: withResolvedAvatars(model.recents),
            hiddenRecentCount: model.hiddenRecentCount,
            trending: withResolvedContext(model.trending)
        )
    }

    // MARK: - Avatars

    /// Fills in pictures already known for the people in `rows`.
    ///
    /// A persisted URL wins over a resolved one — it is what the row was
    /// recorded with, and re-resolving is for filling gaps and replacing links
    /// that have gone stale, not for overruling.
    ///
    /// ⚠️ Unread (or a failed read), a person wears what their row LAST said, from the device (#2853):
    /// a late "Following" grew the row 48 → 56 pt under the eye, and moved every row below it.
    private func withResolvedAvatars(_ rows: [SearchRowDisplayModel]) -> [SearchRowDisplayModel] {
        let unread = rows.compactMap(\.profileID).filter { resolvedMetadata[$0]?.saysNothing ?? true }
        let stored = localCache?.contexts(for: unread) ?? [:]
        return rows.map { row in
            guard let id = row.profileID else { return row }
            var filled = row
            if filled.avatarURL == nil { filled.avatarURL = resolvedMetadata[id]?.avatarURL }
            if let known = resolvedMetadata[id], !known.saysNothing {
                filled.context = known.rowContext
            } else if let last = stored[id] {
                filled.context = last
            }
            return filled
        }
    }

    /// Fills the Suggestions rows in from what came back about those people.
    private func withResolvedContext(_ state: TrendingState) -> TrendingState {
        guard case .loaded(let creators) = state else { return state }
        return .loaded(creators: creators.map { creator in
            // A failed read leaves what the row already said (the device's context, #893).
            guard let known = resolvedMetadata[creator.id], !known.saysNothing else { return creator }
            var filled = creator
            filled.context = known.rowContext
            return filled
        })
    }

    /// The people on screen who still have no picture.
    private func peopleNeedingAvatars(in rows: [SearchRowDisplayModel]) -> [ProfileID] {
        rows.compactMap(\.profileID).filter { resolvedMetadata[$0] == nil }
    }

    /// Resolves the pictures for `ids` and re-renders whatever is showing.
    ///
    /// ⚠️ **Only for what is on screen.** This is an N+1 read — `profile.v1`
    /// has no batch — so the input is always the visible rows and never a
    /// speculative prefetch. `ProfileAvatarRepository` then makes the second
    /// sighting of the same person free.
    private func resolveAvatars(for ids: [ProfileID]) {
        guard let metadata, !ids.isEmpty else { return }
        metadataTask?.cancel()
        // ⚠️ The ask it replaces is carried (#2853): Suggestions' used to drop the history's people.
        let asked = metadataPending.union(ids).filter { resolvedMetadata[$0] == nil }
        metadataPending = asked
        metadataTask = Task { [weak self, writer = localCache?.viewer] in
            let found = await metadata.metadata(for: Array(asked))
            guard let self, !Task.isCancelled else { return }
            self.metadataPending = []
            guard !found.isEmpty else { return }
            self.answersViewer.read(as: writer, hadAnswers: !self.resolvedMetadata.isEmpty)
            self.resolvedMetadata.merge(found) { current, _ in current }
            // What each row says now, for its first frame next time (#2853).
            self.localCache?.storeContexts(found.filter { !$0.value.saysNothing }.mapValues(\.rowContext), as: writer)
            self.rerenderWithAvatars()
            // The trending rows' contexts, kept with them for the next launch.
            self.persistTrending()
        }
    }

    /// Fills a result row in from whatever came back about that person.
    private func withResolvedMetadata(_ model: SearchResultDisplayModel) -> SearchResultDisplayModel {
        guard let known = resolvedMetadata[model.id] else { return model }
        var filled = model
        if filled.avatarURL == nil { filled.avatarURL = known.avatarURL }
        filled.context = known.rowContext
        return filled
    }

    /// Re-emits the current phase with the pictures that just landed. Only the
    /// phase that is actually showing — a resolution arriving after the viewer
    /// has moved on must not drag them back.
    private func rerenderWithAvatars() {
        switch phase {
        case .explore:
            phase = .explore(exploreModel())
        case .suggesting(let query, let rows):
            phase = .suggesting(query: query, rows: withResolvedAvatars(rows))
        case .results:
            // ⚠️ Re-filtered, not just re-decorated. Under a Following scope the
            // metadata that just landed is what DECIDES whether a row belongs
            // on screen at all, so re-publishing through the scope is what lets
            // the list fill in as the second reads answer.
            unfilteredResults = unfilteredResults.map(withResolvedMetadata)
            publishResults()
        case .loading, .empty, .failed:
            break
        }
    }

    // MARK: - Trending

    /// A creator row was tapped. The identity the card already renders rides
    /// along, so the profile screen composes its chrome before the push.
    public func didSelectCreator(_ id: ProfileID) {
        guard let creator = trending.creators.first(where: { $0.id == id }) else {
            // Nothing on screen describes them, so there is nothing to
            // remember — but the tap still has to go somewhere.
            router?.route(to: .profile(id, stub: nil))
            return
        }
        openProfile(
            id: id, handle: creator.handle,
            displayName: creator.displayName, avatarURL: creator.avatarURL
        )
    }

    /// Fetches the corpus once. Subsequent calls are no-ops while a fetch is
    /// in flight or once one has landed — see `trending`.
    private func loadTrendingIfNeeded() {
        guard let explore, trendingTask == nil, trending.isLoading || trendingRevalidates else { return }
        trendingRevalidates = false
        // Whose list this is, asked before the fetch (#893).
        let writer = localCache?.viewer
        trendingTask = Task { [weak self] in
            guard let self else { return }
            let limit = self.trendingLimit
            do {
                let ranked = ExploreRanking.ranked(try await explore.corpus(limit: limit))
                guard !Task.isCancelled else { return }
                self.trending = .loaded(
                    creators: ExploreRanking.creators(from: ranked, limit: self.creatorLimit)
                )
                self.trendingIsStored = false
                self.trendingFetched = true
                self.trendingWriter = writer
                // Written even when unchanged: the answer is the list's new age.
                self.storedTrending = nil
                self.persistTrending()
            } catch {
                guard !Task.isCancelled else { return }
                // The section disappears; the history does not. A screen whose
                // main job still works should not wear someone else's error.
                // A list from the device stays: the last true answer beats
                // none, offline above all (#893).
                if !self.trendingIsStored {
                    self.trending = .failed
                }
            }
            // Only if the resting screen is still what is showing. A fetch
            // that lands while the viewer is reading results must not throw
            // them back to explore.
            if case .explore = self.phase {
                let model = self.exploreModel()
                self.phase = .explore(model)
                // The corpus just named people nothing is known about yet.
                self.resolveAvatars(
                    for: model.trending.creators.filter { self.resolvedMetadata[$0.id] == nil }.map(\.id)
                )
            }
        }
    }

    /// Writes the fetched trending people to the device, with what their
    /// rows say by now (#893). Only a list this screen fetched: one read
    /// from the device inside its window is left as it is, so its age grows.
    private func persistTrending() {
        guard trendingFetched, let localCache, case .loaded = trending else { return }
        let creators = withResolvedContext(trending).creators
        guard creators != storedTrending else { return }
        storedTrending = creators
        localCache.storeTrending(creators, as: trendingWriter)
    }

    /// How many history matches the typeahead shows above the completions.
    ///
    /// Its OWN number rather than the Recent section's `collapsedLimit`: that
    /// one governs a section the viewer came to read, and it is now ten. Ten
    /// history rows plus eight completions is a screenful of list for a
    /// half-typed word, and the completions — the half that actually answers
    /// what is being typed — would start below the fold.
    private static let historyMatchLimit = 5

    private func matchingRecents(for trimmed: String) -> [SearchRowDisplayModel] {
        (recentSearches?.recents ?? [])
            .filter { $0.text.localizedCaseInsensitiveContains(trimmed) }
            .prefix(Self.historyMatchLimit)
            .map(SearchRowDisplayModel.init)
    }

    // MARK: - Suggestions

    /// The typeahead list: history matches first, then completions that are
    /// not already among them.
    ///
    /// **History first, always.** A row the viewer has searched before is a
    /// better bet than one the index merely completes to, and it is also the
    /// only one they can delete — putting them in one run keeps the ✕ column
    /// from appearing partway down the list.
    ///
    /// Cached completions are used only while they still belong to this query,
    /// so narrowing "sof" to "sofi" shows the local half immediately and the
    /// stale remote half not at all.
    private func suggestionRows(for trimmed: String) -> [SearchRowDisplayModel] {
        let history = matchingRecents(for: trimmed)
        guard let cached = cachedSuggestions, cached.query == trimmed else {
            return withResolvedAvatars(history)
        }
        var seen = Set(history.map(\.id))
        return withResolvedAvatars(history + cached.rows.filter { seen.insert($0.id).inserted })
    }

    /// Fetches completions and folds them in.
    ///
    /// ⚠️ **A failed suggest is silent.** The viewer is mid-word; the local
    /// matches are already on screen, and an error message under a half-typed
    /// query would be the screen complaining about something nobody asked it
    /// to do. It also fails routinely by design — `Suggest` may be unrouted on
    /// a given backend (the mock only grew it in Phase 4), and the screen has
    /// to stay usable when it is.
    private func loadSuggestions(for trimmed: String) async {
        guard let remote = try? await repository.suggestions(forPrefix: trimmed, limit: suggestLimit)
        else { return }
        // A late answer for a superseded query must not overwrite newer state.
        guard !Task.isCancelled, query.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed
        else { return }
        cachedSuggestions = (trimmed, remote.map(SearchRowDisplayModel.init))
        // Only if typing is still what is showing. Completions that land after
        // the viewer has pressed Search must not replace their results.
        guard case .suggesting = phase else { return }
        let rows = suggestionRows(for: trimmed)
        phase = .suggesting(query: trimmed, rows: rows)
        // The completions that just landed are people this has never seen.
        resolveAvatars(for: peopleNeedingAvatars(in: rows))
    }

    /// Re-renders whichever of the two history-bearing phases is showing, and
    /// leaves the others alone.
    ///
    /// ⚠️ Deleting a row while a *results* page is up must not throw the
    /// viewer back to the history — the swipe happens on the suggestions list
    /// on the way to a search, and the results that arrive after it are what
    /// they asked for.
    private func refreshRecentsIfShowing() {
        switch phase {
        case .explore:
            phase = .explore(exploreModel())
        case .suggesting(let query, _):
            phase = .suggesting(query: query, rows: suggestionRows(for: query))
        case .loading, .results, .empty, .failed:
            break
        }
    }


    // MARK: - The filter tray's vocabulary
    //
    // ⚠️ HERE RATHER THAN ON A SCREEN, because two screens read it now: the
    // search screen used to own both the tray and the answer, and the answer
    // moved to `SearchResultsViewController`. State and the words describing
    // it belong together, and this way the tray is testable without a view.

    /// The results screen's two tabs (#630), for what their filter sheet offers.
    public enum ResultsTab: Sendable {
        case posts
        case users
    }

    /// What the filter sheet shows on `tab` (#630): only the dimensions that change THAT tab, in the order they were
    /// asked for.
    ///
    /// ⚠️ FEW SEGMENTS CAN ACT. `search.v1.SearchRequest` carries six fields — query, entity_types, sort, page_size,
    /// page_token, exclude_author_ids — and `SearchSort` has three values. There is no like or comment sort, no date
    /// bound, and no viewer scope. Asked for in `dev/BACKEND_GAPS.md` §19.
    ///
    /// "Scope" narrows the people list alone — it was offered on Posts too, under a footer saying it narrowed the
    /// results, and did nothing there. "Published" is gone until the request carries a date bound
    /// (`dev/issues/BACKEND_SEARCH_FILTERS.md`): only "All time" could be picked, so the whole group changed nothing.
    ///
    /// Within a group that acts, segments nothing can honour yet stay drawn and disabled, with the reason in the
    /// footer: a segmented control showing two of four options makes the dimension itself unreadable.
    func filterGroups(for tab: ResultsTab, isMember: Bool = true) -> [SearchFilterSheetViewController.Group] {
        switch tab {
        case .posts: [rankingGroup]
        case .users: [rankingGroup, scopeGroup(isMember: isMember)]
        }
    }

    private var rankingGroup: SearchFilterSheetViewController.Group {
        .init(
            id: Self.rankingGroupID,
            title: "Rank by",
            // ⚠️ "TOP", NOT "TRENDING": `SearchSort.POPULARITY` "reads the
            // periodically-refreshed popularity signal, never a real-time
            // count", and on the fleet that signal is not wired yet
            // (core-platform-backend#830). The owner's call for the hashtag
            // page (#629), and the same sort here.
            footer: "Top reads a periodically-refreshed popularity signal, "
                + "not a live count. Likes and comments need a sort search.v1 "
                + "does not have yet.",
            segments: [
                .init(SearchSortOrder.popularity.rawValue, "Top"),
                .init(SearchSortOrder.recency.rawValue, "Newest"),
                .init("mostLiked", "Liked", isEnabled: false),
                .init("mostCommented", "Commented", isEnabled: false)
            ],
            selectedID: sortOrder.rawValue
        )
    }

    /// `isMember` false (a guest) disables Following: someone who follows no
    /// one has nothing to narrow the people to.
    private func scopeGroup(isMember: Bool) -> SearchFilterSheetViewController.Group {
        .init(
            id: Self.scopeGroupID,
            title: "Scope",
            footer: "Following narrows the people to those you follow. Nothing "
                + "records which of them you have already seen, so those two "
                + "cannot be offered yet.",
            segments: [
                .init(SearchScope.everyone.rawValue, "Everyone"),
                .init("seen", "Seen", isEnabled: false),
                .init("unseen", "Unseen", isEnabled: false),
                .init(SearchScope.following.rawValue, "Following", isEnabled: isMember)
            ],
            selectedID: scope.rawValue
        )
    }

    static let rankingGroupID = "ranking"
    static let scopeGroupID = "scope"

    func applyFilter(group: String, option: String) {
        switch group {
        case Self.rankingGroupID:
            guard let order = SearchSortOrder(rawValue: option) else { return }
            setSortOrder(order)
        case Self.scopeGroupID:
            guard let scope = SearchScope(rawValue: option) else { return }
            setScope(scope)
        default:
            // A disabled segment picked programmatically, which the sheet
            // already refuses.
            break
        }
    }

    /// The failed state's Try Again, from either tab, and a pull on the Posts
    /// tab (#798).
    ///
    /// The PEOPLE search failing fails the whole answer (`.failed`), so the
    /// whole search runs again. Otherwise only the POSTS are asked for again —
    /// the people answer on the other tab is fine, and running it again would
    /// flash its rows back to a spinner for nothing. Posts on screen stay
    /// there until the new first page replaces them, and stay if it fails: a
    /// pull over a good answer is a refresh, not a reset.
    public func retryFailedSearch() {
        let trimmed = submittedQuery
        guard !trimmed.isEmpty, isShowingSearchResults else { return }
        if case .failed = phase {
            searchTask?.cancel()
            searchTask = Task { [weak self] in
                await self?.runSearch(trimmed)
            }
            return
        }
        guard !isSearchingPosts else { return }
        // A next page of the answer being replaced would land on the new one.
        if postsPageLoad != nil {
            postsPageLoad?.cancel()
            postsPageLoad = nil
            onPostsPagingChange?(false)
        }
        loadPosts(trimmed)
    }

    // MARK: - Search

    /// The POST half of a search: its own task, its own failure (#798).
    ///
    /// ⚠️ ITS OWN TASK, deliberately unawaited by the people search. The two
    /// are separate round trips (see `SearchProviding.searchPosts` for why they cannot be one
    /// federated page), and making the list of people wait for the list of
    /// posts would spend the slower of the two on a tab the viewer is probably
    /// not looking at.
    private func loadPosts(_ trimmed: String) {
        postsTask?.cancel()
        postsFailed = false
        isSearchingPosts = true
        // Announced: a tab with nothing on it goes back to loading (a Try
        // Again, or a new question) before anything has come back; one with
        // posts keeps them (`postState`).
        onPostResultsChange?(postResults)
        postsTask = Task { [weak self] in
            guard let self else { return }
            let page: PostSearchPage?
            let failure: (any Error)?
            do {
                page = try await self.repository.searchPostsPage(
                    matching: trimmed, sort: self.sortOrder, limit: self.pageSize, pageToken: nil
                )
                failure = nil
            } catch {
                page = nil
                failure = error
            }
            guard !Task.isCancelled, self.submittedQuery == trimmed else { return }
            self.isSearchingPosts = false
            guard let page else {
                // ⚠️ Worded only past the guard above: a superseded search's
                // failure must not rewrite the words of the current one (#794).
                if let failure {
                    self.postsFailureText = FailureCopy.message(for: failure, fallback: Self.postsFailureMessage)
                }
                // A refresh over posts on screen keeps them: the failure only
                // reads as one where there is nothing else to show.
                self.postsFailed = self.postResults.isEmpty
                self.onPostResultsChange?(self.postResults)
                return
            }
            self.postsNextToken = page.nextPageToken
            self.postResults = page.hits.map(\.id)
        }
    }

    private func runSearch(_ trimmed: String) async {
        phase = .loading
        // A new question: the pages of the old answer are no longer wanted,
        // and its cursors no longer mean anything (#612).
        cancelPageLoads()
        postsNextToken = nil
        peopleNextToken = nil
        postResults = []
        loadPosts(trimmed)
        do {
            let page = try await repository.searchProfilesPage(
                matching: trimmed, sort: sortOrder, limit: pageSize, pageToken: nil
            )
            let results = page.results
            // A late response for a superseded query must not overwrite newer
            // state. ⚠️ Against `submittedQuery`, not `query`: `query` follows
            // the field, so a re-run triggered by a filter change while the
            // viewer had typed something new would be discarded here — the
            // spinner would stay up forever, on a screen with no error.
            guard !Task.isCancelled, submittedQuery == trimmed else { return }
            peopleNextToken = page.nextPageToken
            if results.isEmpty {
                phase = .empty(query: trimmed)
            } else {
                // `search.v1` gives a storage key, never a URL, and says
                // nothing about the viewer's relationship — so a result starts
                // bare and is completed by `ProfileMetadataProviding`.
                let models = results.map { withResolvedMetadata(SearchResultDisplayModel(result: $0)) }
                unfilteredResults = models
                publishResults()
                resolveAvatars(for: models.filter { resolvedMetadata[$0.id] == nil }.map(\.id))
            }
        } catch {
            guard !Task.isCancelled else { return }
            // "You're offline" when that is why (#794).
            phase = .failed(message: FailureCopy.message(for: error, fallback: "Couldn't search. Please try again."))
        }
    }

    // MARK: - Paging (#612)

    /// The viewer neared the end of the Posts tab: the next page of posts, if
    /// there is one and none is on its way. Appended, never reordering what is
    /// shown; a failure is retried on the next approach. A page that brings
    /// only posts already shown (one can sit on both sides of a boundary)
    /// reads on, a few pages at most.
    ///
    /// The Media tab and its "read on until a picture" are gone (#630): the
    /// one Posts tab draws text posts as cards and tiles media itself.
    public func loadMorePosts() {
        guard postsPageLoad == nil, let token = postsNextToken, !submittedQuery.isEmpty else { return }
        let query = submittedQuery
        let sort = sortOrder
        postsPageLoad = Task { [weak self] in
            guard let self else { return }
            var token = token
            var fresh: [PostSearchHit] = []
            for _ in 0..<Self.maxEmptyPagesInARow {
                guard let page = try? await self.repository.searchPostsPage(
                    matching: query, sort: sort, limit: self.pageSize, pageToken: token
                ), !Task.isCancelled, self.submittedQuery == query else {
                    // Superseded: the new search already freed the slot.
                    guard !Task.isCancelled, self.submittedQuery == query else { return }
                    self.postsPageLoad = nil
                    self.onPostsPagingChange?(false)
                    return
                }
                self.postsNextToken = page.nextPageToken
                // A post can sit on both sides of a page boundary.
                var known = Set(self.postResults + fresh.map(\.id))
                for hit in page.hits where known.insert(hit.id).inserted { fresh.append(hit) }
                guard fresh.isEmpty, let next = page.nextPageToken else { break }
                token = next
            }
            // ⚠️ The slot frees BEFORE the rows announce: showing them can
            // bring the end back into view, and that ask must find it free.
            self.postsPageLoad = nil
            self.onPostsPagingChange?(false)
            guard !fresh.isEmpty else { return }
            self.postResults += fresh.map(\.id)
        }
        // Announced after the slot is taken: the spinner's layout pass can ask
        // again, and that ask must find the slot taken.
        onPostsPagingChange?(true)
    }

    /// The viewer neared the end of the Users tab: the next page of people,
    /// if there is one and none is on its way. The new rows go through the
    /// same scope and the same metadata resolution as the first page.
    public func loadMorePeople() {
        guard peoplePageLoad == nil, let token = peopleNextToken, !submittedQuery.isEmpty else { return }
        let query = submittedQuery
        let sort = sortOrder
        peoplePageLoad = Task { [weak self] in
            guard let self else { return }
            var token = token
            var fresh: [ProfileSearchResult] = []
            for _ in 0..<Self.maxEmptyPagesInARow {
                guard let page = try? await self.repository.searchProfilesPage(
                    matching: query, sort: sort, limit: self.pageSize, pageToken: token
                ), !Task.isCancelled, self.submittedQuery == query else {
                    guard !Task.isCancelled, self.submittedQuery == query else { return }
                    self.peoplePageLoad = nil
                    self.onPeoplePagingChange?(false)
                    return
                }
                self.peopleNextToken = page.nextPageToken
                var known = Set(self.unfilteredResults.map(\.id) + fresh.map(\.id))
                for result in page.results where known.insert(result.id).inserted { fresh.append(result) }
                guard fresh.isEmpty, let next = page.nextPageToken else { break }
                token = next
            }
            self.peoplePageLoad = nil
            self.onPeoplePagingChange?(false)
            guard !fresh.isEmpty else { return }
            let models = fresh.map { self.withResolvedMetadata(SearchResultDisplayModel(result: $0)) }
            self.unfilteredResults += models
            // Only onto an answer that is showing: a refine screen typing over
            // it has the phase, and `restoreSubmittedAnswer` publishes these
            // rows when it hands the answer back.
            if case .results = self.phase { self.publishResults() }
            self.resolveAvatars(for: self.unfilteredResults.filter { self.resolvedMetadata[$0.id] == nil }.map(\.id))
        }
        onPeoplePagingChange?(true)
    }

    /// Drops both answers' pages in flight, and their spinners.
    private func cancelPageLoads() {
        if postsPageLoad != nil {
            postsPageLoad?.cancel()
            postsPageLoad = nil
            onPostsPagingChange?(false)
        }
        if peoplePageLoad != nil {
            peoplePageLoad?.cancel()
            peoplePageLoad = nil
            onPeoplePagingChange?(false)
        }
    }
}
