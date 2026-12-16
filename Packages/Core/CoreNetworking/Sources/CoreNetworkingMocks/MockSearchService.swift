import Connect
import CoreContracts
import Foundation

/// Fake of search.v1.SearchService over the shared dataset. People search is a
/// case-insensitive substring match on handle and display name (friendlier than
/// the real backend's token match, so offline typeahead feels responsive); post
/// search matches captions the same way — the profile gallery's "Tagged"
/// category rides it with `@handle` queries against the seeded mentions.
///
/// A query that is one `#tag` matches the posts carrying that tag, whole,
/// rather than every caption the text appears in; hashtag hits and hashtag
/// completions are answered when asked for by entity type (#524).
///
/// `Suggest` is prefix-matched instead — see the method. `MultiSearch` is still
/// unrouted: nothing calls it, and a fake for an RPC with no caller would be a
/// guess about a shape no screen has had to agree with yet.
public final class MockSearchService: @unchecked Sendable {
    private let dataset: MockSocialDataset
    /// Read for POPULARITY only. Optional so a test can build this fake alone;
    /// without it, popularity falls back to how many posts an author has.
    private let counters: MockCounterStore?
    /// Whether a profile may appear in results — its owner's "Show Up in
    /// Search" (backend #726). Search and Suggest both honour it.
    private let isFindable: @Sendable (String) -> Bool
    /// Viewer-aware (#447, backend #693): whether a profile hit is hidden
    /// from the readers — a block either way, a hidden or suspended profile.
    /// A private profile stays findable by its header, as on its own page.
    private let hidesProfile: @Sendable (_ readers: [String], _ profileID: String) -> Bool
    /// Whether a post hit may be shown to the readers: its author VISIBLE to
    /// them (not a private author they don't follow, no block either way,
    /// not hidden), and the post not taken down (backend #687/#688/#693).
    private let mayShowPost: @Sendable (_ readers: [String], _ postID: String) -> Bool
    /// Whether moderation took a post down (backend #688): the fleet's index
    /// drops it (#687), so no hashtag counts it.
    private let isTakenDown: @Sendable (String) -> Bool

    public init(
        dataset: MockSocialDataset,
        counters: MockCounterStore? = nil,
        isFindable: @escaping @Sendable (String) -> Bool = { _ in true },
        hidesProfile: @escaping @Sendable ([String], String) -> Bool = { _, _ in false },
        mayShowPost: @escaping @Sendable ([String], String) -> Bool = { _, _ in true },
        isTakenDown: @escaping @Sendable (String) -> Bool = { _ in false }
    ) {
        self.dataset = dataset
        self.counters = counters
        self.isFindable = isFindable
        self.hidesProfile = hidesProfile
        self.mayShowPost = mayShowPost
        self.isTakenDown = isTakenDown
    }

    public func register(on bff: MockBFF) {
        bff.register(path: "/search.v1.SearchService/Search") { [self] (request: Search_V1_SearchRequest, headers: Headers) in
            search(request, readers: MockEdgePolicy.readers(from: headers, in: dataset))
        }
        bff.register(path: "/search.v1.SearchService/Suggest") { [self] (request: Search_V1_SuggestRequest, headers: Headers) in
            suggest(request, readers: MockEdgePolicy.readers(from: headers, in: dataset))
        }
        bff.register(path: "/search.v1.SearchService/ListTrendingHashtags") { [self] (request: Search_V1_ListTrendingHashtagsRequest) in
            listTrendingHashtags(request)
        }
    }

    /// Typeahead completions.
    ///
    /// **Prefix, not substring — unlike `Search` above.** The contract's field
    /// is literally `prefix`, and the difference is what makes the two RPCs
    /// worth having separately: half a word should complete to the handles it
    /// starts, not to every handle that contains it. Display names are matched
    /// per WORD, so "whit" finds "Sam Whitfield" without "itfield" doing so.
    ///
    /// Completions are handles rather than display names: the handle is what
    /// the index stores and what a viewer finishing a search means to type.
    private func suggest(_ request: Search_V1_SuggestRequest, readers: [String]) -> Result<Search_V1_SuggestResponse, ConnectError> {
        var response = Search_V1_SuggestResponse()

        let prefix = request.prefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !prefix.isEmpty else { return .success(response) }

        if request.entityTypes.contains(.hashtag) {
            let tag = prefix.hasPrefix("#") ? String(prefix.dropFirst()) : prefix
            let limit = request.limit > 0 ? Int(request.limit) : .max
            response.suggestions += tagCounts()
                .filter { $0.tag.hasPrefix(tag) }
                .prefix(limit)
                .map { entry in
                    var suggestion = Search_V1_Suggestion()
                    suggestion.entityType = .hashtag
                    suggestion.text = entry.tag
                    return suggestion
                }
        }

        let wantsProfiles = request.entityTypes.isEmpty || request.entityTypes.contains(.profile)
        guard wantsProfiles else { return .success(response) }

        // ⚠️ The parentheses matter: `isFindable` gates BOTH matches. It
        // used to bind to the handle alone, so a display-name match skipped
        // the owner's "Show Up in Search".
        let matches = dataset.authors.filter { author in
            isFindable(author.profileID) && !hidesProfile(readers, author.profileID)
                && (author.handle.lowercased().hasPrefix(prefix)
                    || author.displayName.lowercased()
                        .split(separator: " ")
                        .contains { $0.hasPrefix(prefix) })
        }
        let limit = request.limit > 0 ? Int(request.limit) : matches.count
        // Appended: a request for profiles AND tags keeps the tags above.
        response.suggestions += matches.prefix(limit).map { author in
            var suggestion = Search_V1_Suggestion()
            suggestion.entityType = .profile
            suggestion.text = author.handle
            suggestion.id = author.profileID
            return suggestion
        }
        return .success(response)
    }

    private func search(_ request: Search_V1_SearchRequest, readers: [String]) -> Result<Search_V1_SearchResponse, ConnectError> {
        var response = Search_V1_SearchResponse()

        let query = request.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return .success(response) }

        let wantsProfiles = request.entityTypes.isEmpty || request.entityTypes.contains(.profile)
        let wantsPosts = request.entityTypes.isEmpty || request.entityTypes.contains(.post)
        /// Every post that matched, past the page — the estimate.
        var postTotal = 0

        if wantsProfiles {
            let matches = sorted(
                dataset.authors.filter {
                    isFindable($0.profileID) && !hidesProfile(readers, $0.profileID)
                        && ($0.handle.lowercased().contains(query) || $0.displayName.lowercased().contains(query))
                },
                by: request.sort
            )
            // Paged like posts (#612): a people-only request with a page size
            // reads `page_size` people from where `page_token` says, with a
            // token for the rest. A federated one keeps every match.
            let page: ArraySlice<MockSocialDataset.Author>
            if request.pageSize > 0, request.entityTypes == [.profile] {
                let start = min(Self.postOffset(from: request.pageToken), matches.count)
                let end = min(start + Int(request.pageSize), matches.count)
                page = matches[start..<end]
                if end < matches.count { response.nextPageToken = Self.postToken(offset: end) }
            } else {
                page = matches[...]
            }
            response.hits += page.map { author in
                var hit = Search_V1_SearchHit()
                hit.entityType = .profile
                hit.id = author.profileID
                var profile = Search_V1_ProfileHit()
                profile.handle = author.handle
                profile.displayName = author.displayName
                hit.profile = profile
                return hit
            }
        }

        if request.entityTypes.contains(.hashtag) {
            let tag = query.hasPrefix("#") ? String(query.dropFirst()) : query
            response.hits += tagCounts().filter { $0.tag.contains(tag) }.map { entry in
                var hit = Search_V1_SearchHit()
                hit.entityType = .hashtag
                hit.id = entry.tag
                var hashtag = Search_V1_HashtagHit()
                hashtag.tag = entry.tag
                hashtag.postCount = Int64(entry.count)
                hit.hashtag = hashtag
                return hit
            }
        }

        if wantsPosts {
            // One `#tag` is that tag, whole — `#travel` is not `#travelogue`;
            // anything else is the caption substring it always was.
            let isTag = query.hasPrefix("#") && !query.contains(" ")
            let allMatches = sortedPosts(
                dataset.posts.filter { record in
                    let found = isTag ? Self.tags(in: record.caption).contains(String(query.dropFirst()))
                        : record.caption.lowercased().contains(query)
                    return found && mayShowPost(readers, record.postID)
                },
                by: request.sort
            )
            // Paged as the fleet pages (#579): `page_size` posts from where
            // `page_token` says, and a token for the rest. No page size, every
            // match — what the profile's Tagged search sends.
            let start = Self.postOffset(from: request.pageToken)
            let matches: ArraySlice<MockSocialDataset.PostRecord>
            // Posts-only requests page; a federated one keeps every match, so
            // its profiles and posts are not cut against each other.
            if request.pageSize > 0, request.entityTypes == [.post] {
                let end = min(start + Int(request.pageSize), allMatches.count)
                matches = start < end ? allMatches[start..<end] : []
                if end < allMatches.count { response.nextPageToken = Self.postToken(offset: end) }
            } else {
                matches = allMatches[min(start, allMatches.count)...]
            }
            postTotal = allMatches.count
            response.hits += matches.map { record in
                var hit = Search_V1_SearchHit()
                hit.entityType = .post
                hit.id = record.postID
                var post = Search_V1_PostHit()
                post.authorID = record.authorProfileID
                post.authorHandle = handle(forAuthor: record.authorProfileID)
                // ⚠️ THESE TWO WERE LEFT AT THEIR DEFAULTS, which made every
                // post hit dateless and pictureless — `hasCreatedAt == false`
                // and an empty key. Nothing read post hits at the time, so
                // nothing noticed; a screen that renders them would have shown
                // a row with no thumbnail and no date and looked like a broken
                // projection rather than an unfilled fake.
                //
                // `thumbnailKey` is the media URL rather than an object-store
                // key, and that is the same shape `geo_discovery.v1` hands the
                // map: this fake serves URLs its own catalog can resolve, and a
                // reader that expects a key would have nothing to resolve it
                // against offline anyway. Text-only posts keep it empty, which
                // is the same "this post has no picture" signal the map reads.
                post.thumbnailKey = record.media?.url ?? ""
                post.createdAt = .init(
                    seconds: record.publishedAtMS / 1000,
                    nanos: Int32((record.publishedAtMS % 1000) * 1_000_000)
                )
                hit.post = post
                return hit
            }
        }

        // Every match, not this page's: a paged answer still says how many.
        let postHits = response.hits.filter { $0.entityType == .post }.count
        response.estimatedTotal = Int64(response.hits.count - postHits + postTotal)
        return .success(response)
    }

    /// Where a posts page starts: `post:<offset>`, else the top.
    static func postOffset(from token: String) -> Int {
        guard token.hasPrefix("post:"), let offset = Int(token.dropFirst("post:".count)), offset >= 0 else { return 0 }
        return offset
    }

    static func postToken(offset: Int) -> String { "post:\(offset)" }

    /// The author's handle, INCLUDING the viewer's own.
    ///
    /// ⚠️ `dataset.author(for:)` searches `authors`, and the viewer is not in
    /// it — `prof-demo-viewer` is a profile the dataset owns separately. So the
    /// viewer's own posts came back with an EMPTY handle, which nothing noticed
    /// while nothing rendered post hits. Measured, on the query "harbour":
    ///
    ///     id=post-new-04 author=sofia.reyes ...
    ///     id=post-me-06  author=            ...   ← the viewer's own post
    ///
    /// "you" is the handle every other mock answers with for that profile (see
    /// `MockSocialServices`' account-profiles route), so this agrees with them
    /// rather than inventing a second name for the same person.
    private func handle(forAuthor profileID: String) -> String {
        if profileID == MockSocialDataset.viewerProfileID { return "you" }
        return dataset.author(for: profileID)?.handle ?? ""
    }

    /// Orders people the way `request.sort` asks for.
    ///
    /// ⚠️ THIS EXISTED AS A NO-OP AND THAT WAS WORSE THAN MISSING. The mock
    /// accepted `sort` and ignored it, so the search screen's filter tray —
    /// which puts the order on the wire correctly — changed nothing at all in
    /// the mode the app is developed and demoed in. A control that does nothing
    /// offline is indistinguishable from a control that is broken.
    ///
    /// ⚠️ WHAT THE STAND-INS ARE, so nobody reads them as the fleet's ranking:
    ///
    ///   - `relevance` (and unspecified): dataset order, which is what this
    ///     fake has always answered with. The real engine scores text; there is
    ///     no scorer here and inventing one would fake a signal.
    ///   - `recency`: the author's most recent post, newest first. `Author`
    ///     carries no date of its own, so the freshest thing they published is
    ///     the honest stand-in for how fresh THEY are.
    ///
    ///     ⚠️ THIS LOOKS LIKE A NO-OP ON THE SEEDED DATASET AND IS NOT. The
    ///     fixture publishes authors in descending time order, so "newest
    ///     first" and "dataset order" are the same list — measured, keys
    ///     descending: ava.moreau 1788941307181 > kenji.dev 1788941247181 >
    ///     lena_klein 1788941187181. Relevance and recency agreeing here is a
    ///     property of the fixture, not a sort that failed to run.
    ///   - `popularity`: the author's total received likes, from
    ///     `MockCounterStore.totalLikes(forAuthor:)` — the same figure
    ///     `counter.v1` projects for a profile, so the fake and the screens
    ///     that read counters agree. Falling back to post COUNT when no store
    ///     is injected.
    ///
    /// ⚠️ THE FALLBACK IS NOT ENOUGH ON ITS OWN, and that is why the store is
    /// wired in. Post count was the first stand-in, and it ranked every author
    /// identically: the seeded dataset gives all of them exactly four posts, so
    /// the sort ran, honoured the request, and returned the input order. A
    /// filter that provably works and visibly does nothing is the thing this
    /// whole change exists to avoid.
    ///
    /// Ties keep dataset order — `sorted(by:)` is not stable, so the key
    /// includes the author's index to make the answer reproducible run to run.
    private func sorted(
        _ authors: [MockSocialDataset.Author], by sort: Search_V1_SearchSort
    ) -> [MockSocialDataset.Author] {
        switch sort {
        case .recency:
            rank(authors) { posts in posts.map(\.publishedAtMS).max() ?? .min }
        case .popularity:
            if let counters {
                rank(authors) { posts in
                    posts.reduce(0) { $0 + counters.likeCount(for: $1.postID) }
                }
            } else {
                rank(authors) { posts in Int64(posts.count) }
            }
        case .relevance, .unspecified, .UNRECOGNIZED:
            authors
        }
    }

    /// Posts in the order the request asks for: newest first, or most liked
    /// first; dataset order otherwise. Ties keep dataset order.
    private func sortedPosts(
        _ posts: [MockSocialDataset.PostRecord], by sort: Search_V1_SearchSort
    ) -> [MockSocialDataset.PostRecord] {
        let key: (MockSocialDataset.PostRecord) -> Int64
        switch sort {
        case .recency: key = \.publishedAtMS
        case .popularity: key = { [counters] in counters?.likeCount(for: $0.postID) ?? 0 }
        case .relevance, .unspecified, .UNRECOGNIZED: return posts
        }
        return posts.enumerated()
            .sorted { (key($0.element), -$0.offset) > (key($1.element), -$1.offset) }
            .map(\.element)
    }

    /// Every tag the corpus carries and how many posts carry it, most used
    /// first, then alphabetical.
    /// `ListTrendingHashtags` (backend #900): the tags rising now. The fleet's
    /// rule: the last day's posts count three times the rest of the week's,
    /// and a tag unused this week is left out; each carries its whole
    /// `post_count`. The mock's "now" is its newest TAGGED post, so a corpus
    /// seeded over the last week (`MockSocialDataset.Ages`) has a week to trend in.
    private func listTrendingHashtags(
        _ request: Search_V1_ListTrendingHashtagsRequest
    ) -> Result<Search_V1_ListTrendingHashtagsResponse, ConnectError> {
        let day: Int64 = 86_400_000
        let now = dataset.posts.filter { !Self.tags(in: $0.caption).isEmpty }.map(\.publishedAtMS).max() ?? 0
        var weights: [String: Int] = [:]
        for post in dataset.posts where now - post.publishedAtMS < 7 * day {
            let weight = now - post.publishedAtMS < day ? 3 : 1
            for tag in Self.tags(in: post.caption) { weights[tag, default: 0] += weight }
        }
        let counts = Dictionary(uniqueKeysWithValues: tagCounts().map { ($0.tag, $0.count) })
        var response = Search_V1_ListTrendingHashtagsResponse()
        response.hashtags = weights
            .sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(request.limit > 0 ? Int(request.limit) : 20)
            .map { entry in
                var hashtag = Search_V1_HashtagHit()
                hashtag.tag = entry.key
                hashtag.postCount = Int64(counts[entry.key] ?? 0)
                return hashtag
            }
        return .success(response)
    }

    private func tagCounts() -> [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for post in dataset.posts where !isTakenDown(post.postID) {
            for tag in Self.tags(in: post.caption) { counts[tag, default: 0] += 1 }
        }
        return counts.map { (tag: $0.key, count: $0.value) }
            .sorted { ($0.count, $1.tag) > ($1.count, $0.tag) }
    }

    /// The tags in a caption, lowercased and without their `#`: words that
    /// start with one, cut at the first character a tag cannot hold.
    static func tags(in caption: String) -> Set<String> {
        Set(caption.split(whereSeparator: \.isWhitespace).compactMap { word in
            guard word.hasPrefix("#") else { return nil }
            let tag = word.dropFirst().prefix { $0.isLetter || $0.isNumber || $0 == "_" }
            return tag.contains(where: \.isLetter) ? tag.lowercased() : nil
        })
    }

    /// Orders by a key derived from each author's posts, descending, with the
    /// author's original position breaking ties.
    private func rank(
        _ authors: [MockSocialDataset.Author],
        by key: ([MockSocialDataset.PostRecord]) -> Int64
    ) -> [MockSocialDataset.Author] {
        let postsByAuthor = Dictionary(grouping: dataset.posts, by: \.authorProfileID)
        let keyed = authors.enumerated().map { index, author in
            (author: author, key: key(postsByAuthor[author.profileID] ?? []), index: index)
        }
        return keyed
            .sorted { ($0.key, -$0.index) > ($1.key, -$1.index) }
            .map(\.author)
    }
}
