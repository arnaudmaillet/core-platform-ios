import Connect
import CoreContracts
import Foundation

/// Fake of notification.v1.NotificationService over the shared dataset. Emits
/// deterministic activity on the VIEWER's own posts (the fleet seeds none), and
/// honours MarkAllRead: once called, every row reads as read and the unread
/// count is zero — so the drawer's "New" section empties the way it would
/// against a real server. Senders are dataset authors, so profile hydration
/// resolves, and their pictures are the dataset's real photographs (or none —
/// every fourth author has no picture, which exercises the initials).
public final class MockNotificationService: @unchecked Sendable {
    private let dataset: MockSocialDataset
    /// Cleared by MarkAllRead so the badge demo is realistic.
    private let readState = ReadState()

    /// One fixture: who, what, on which of the viewer's posts, how many people
    /// the row stands for, which of them the server names, how long ago, and
    /// whether it was already read.
    private struct Spec {
        let sender: Int
        let kind: Notification_V1_NotificationKind
        /// Index into the viewer's own posts (`post-me-NN`), wrapped.
        let post: Int
        let senderCount: Int32
        /// Other named senders (author indices), for the stacked avatars.
        let samples: [Int]
        let minutesAgo: Int64
        let isRead: Bool
    }

    /// Ten unread rows once the client folds rows 0 and 5 (the same like on
    /// the same post, delivered separately) — six show, "Show 4 more" holds
    /// the rest — then six read ones, then an older read tail
    /// (`olderSpecs`). The viewer's posts cycle video, photo,
    /// text (`post-me-00` video, `-01` photo, `-02` text…), so thumbnails and
    /// excerpts both appear. Authors 3, 7, 11 and 15 have no picture.
    private static let specs: [Spec] = recentSpecs + olderSpecs

    /// Weeks-old read activity, one a day: enough rows that the drawer needs
    /// more than one page to reach the oldest (#608). Kinds rotate so
    /// neighbours rarely fold into one row.
    private static let olderSpecs: [Spec] = (0..<30).map { index in
        let kinds: [Notification_V1_NotificationKind] = [.reaction, .comment, .mention, .reply]
        return Spec(
            sender: (index * 7) % 20, kind: kinds[index % kinds.count], post: index,
            senderCount: 1, samples: [], minutesAgo: 60 * 24 * Int64(10 + index), isRead: true
        )
    }

    private static let recentSpecs: [Spec] = [
        Spec(sender: 0, kind: .reaction, post: 0, senderCount: 1, samples: [], minutesAgo: 2, isRead: false),
        Spec(sender: 5, kind: .comment, post: 1, senderCount: 1, samples: [], minutesAgo: 9, isRead: false),
        Spec(sender: 2, kind: .reaction, post: 2, senderCount: 5, samples: [6, 9], minutesAgo: 25, isRead: false),
        Spec(sender: 7, kind: .mention, post: 4, senderCount: 1, samples: [], minutesAgo: 48, isRead: false),
        Spec(sender: 1, kind: .reply, post: 5, senderCount: 1, samples: [], minutesAgo: 70, isRead: false),
        Spec(sender: 8, kind: .reaction, post: 0, senderCount: 1, samples: [], minutesAgo: 95, isRead: false),
        Spec(sender: 10, kind: .comment, post: 3, senderCount: 1, samples: [], minutesAgo: 60 * 3, isRead: false),
        Spec(sender: 4, kind: .reaction, post: 6, senderCount: 3, samples: [12], minutesAgo: 60 * 5, isRead: false),
        Spec(sender: 11, kind: .mention, post: 7, senderCount: 1, samples: [], minutesAgo: 60 * 8, isRead: false),
        Spec(sender: 13, kind: .comment, post: 2, senderCount: 1, samples: [], minutesAgo: 60 * 11, isRead: false),
        Spec(sender: 14, kind: .reaction, post: 8, senderCount: 1, samples: [], minutesAgo: 60 * 14, isRead: false),
        Spec(sender: 3, kind: .reaction, post: 1, senderCount: 2, samples: [16], minutesAgo: 60 * 26, isRead: true),
        Spec(sender: 6, kind: .comment, post: 4, senderCount: 1, samples: [], minutesAgo: 60 * 29, isRead: true),
        Spec(sender: 9, kind: .mention, post: 5, senderCount: 1, samples: [], minutesAgo: 60 * 50, isRead: true),
        Spec(sender: 12, kind: .reaction, post: 3, senderCount: 7, samples: [17, 18], minutesAgo: 60 * 75, isRead: true),
        Spec(sender: 15, kind: .reply, post: 7, senderCount: 1, samples: [], minutesAgo: 60 * 24 * 5, isRead: true),
        Spec(sender: 16, kind: .reaction, post: 6, senderCount: 1, samples: [], minutesAgo: 60 * 24 * 9, isRead: true)
    ]

    /// Family supervision notices (#1106, backend #848), given when the
    /// viewer starts with supervision links (`-mock-supervision`): the
    /// seeded link starting, and another one ended by its other side.
    private struct SupervisionNotice {
        let senderIndex: Int
        let kind: Notification_V1_NotificationKind
        let minutesAgo: Int64
    }

    private let supervisionNotices: [SupervisionNotice]

    public init(dataset: MockSocialDataset, supervisionSeed: MockSupervisionService.Seed? = nil) {
        self.dataset = dataset
        // The people `MockSupervisionService` seeds: a supervisor for a
        // supervised viewer, a teen for a supervising one; the ended link is
        // someone no longer listed.
        switch supervisionSeed {
        case .supervised, .supervisedFull:
            supervisionNotices = [
                SupervisionNotice(senderIndex: 40, kind: .supervisionStarted, minutesAgo: 5),
                SupervisionNotice(senderIndex: 45, kind: .supervisionEnded, minutesAgo: 60 * 20),
            ]
        case .supervisor:
            supervisionNotices = [
                SupervisionNotice(senderIndex: 13, kind: .supervisionStarted, minutesAgo: 5),
                SupervisionNotice(senderIndex: 20, kind: .supervisionCameOfAge, minutesAgo: 60 * 20),
            ]
        case nil:
            supervisionNotices = []
        }
    }

    /// Push preferences by profile (backend #725): every push on, every
    /// email off, no pause, no quiet hours until set.
    private let preferencesLock = NSLock()
    private var preferences: [String: Notification_V1_NotificationPreferences] = [:]
    /// Push registrations (#651), by profile then device id — what a test reads
    /// back, and what lets the app's launch-time registration succeed in mock
    /// mode rather than fail against an unrouted path.
    private var devices: [String: [String: Notification_V1_RegisterDeviceRequest]] = [:]

    /// Each profile's choices on following a post's new comments (#2715),
    /// by profile then post id: absent where the profile made none. Ahead of
    /// the contract (backend#1002): the app reaches it directly in mock mode.
    private var postFollows: [String: [String: Bool]] = [:]

    /// Turns `profileID`'s following of `postID`'s new comments on or off.
    public func setPostFollow(profileID: String, postID: String, isOn: Bool) {
        preferencesLock.withLock { postFollows[profileID, default: [:]][postID] = isOn }
    }

    /// `profileID`'s choice on `postID`'s new comments; nil: none made.
    public func postFollow(profileID: String, postID: String) -> Bool? {
        preferencesLock.withLock { postFollows[profileID]?[postID] }
    }

    /// A followed post's newest comments by others, newest first, up to its
    /// third commenter (`MockCommentService.newestComments`), for its grouped
    /// row (#2715). Unset: followed posts make no rows.
    public var followedPostComments: (@Sendable (_ postID: String, _ viewer: String) -> [(authorID: String, createdAtMs: Int64)])?
    /// The choices the device keeps for a profile (#2715): the fleet keeps
    /// none yet (backend#1002), so after a relaunch the mock reads them back
    /// from the app; a change made since (`setPostFollow`) wins.
    public var deviceFollows: (@Sendable (_ profileID: String) -> [String: Bool])?
    /// How many people a followed post's row names at most.
    static let followedPostPeople = 3

    /// One row per post `profileID` follows and doesn't own (#2715): "Lena
    /// Klein and 2 others commented on Wes Bramley's post", the newest
    /// commenter first, at the newest comment's time. Replies and comments
    /// on the viewer's own posts keep their own rows (`specs`), bell or not.
    private func followedPostRows(profileID: String) -> [Notification_V1_NotificationView] {
        guard let followedPostComments else { return [] }
        let made = preferencesLock.withLock { postFollows[profileID] ?? [:] }
        let followed = (deviceFollows?(profileID) ?? [:]).merging(made) { _, since in since }
        return followed.filter(\.value).keys.sorted().compactMap { postID in
            guard let author = dataset.post(for: postID)?.authorProfileID, author != profileID else { return nil }
            let comments = followedPostComments(postID, profileID)
            guard let newest = comments.first else { return nil }
            var people: [String] = []
            for comment in comments where !people.contains(comment.authorID) { people.append(comment.authorID) }
            var view = Notification_V1_NotificationView()
            view.notificationID = "notif-follow-\(postID)-\(newest.createdAtMs)"
            view.targetProfileID = profileID
            view.senderProfileID = newest.authorID
            view.sampleSenderIds = people.count > 1 ? people : []
            view.senderCount = Int32(people.count)
            view.kind = .comment
            view.subjectKind = .post
            view.subjectID = postID
            view.createdAtMs = newest.createdAtMs
            view.isRead = readState.isRead(view.notificationID)
            return view
        }
    }

    /// The registration a profile holds for a device, if any.
    public func registeredDevice(profileID: String, deviceID: String) -> Notification_V1_RegisterDeviceRequest? {
        preferencesLock.withLock { devices[profileID]?[deviceID] }
    }

    private static func defaultPreferences() -> Notification_V1_NotificationPreferences {
        var preferences = Notification_V1_NotificationPreferences()
        preferences.categories = Notification_V1_PushCategory.allCases
            .filter { if case .UNRECOGNIZED = $0 { false } else { $0 != .unspecified } }
            .map { category in
                var channels = Notification_V1_CategoryChannels()
                channels.category = category
                channels.push = true
                channels.email = false
                return channels
            }
        return preferences
    }

    /// Deletes `profileID`'s notifications created at or before `throughMs`,
    /// and the one named `newestID` (#1574) — ahead of the contract: the
    /// fleet's clear is backend #971, and the app reaches this directly in
    /// mock mode (`NotificationsClearing`). The rows' times are relative to
    /// now here, so what the bound reaches is resolved once, by id: a row
    /// newer than the bound survives, then and later.
    public func clear(profileID: String, newestID: String, throughMs: Int64) {
        var request = Notification_V1_ListNotificationsRequest()
        request.profileID = profileID
        guard case .success(let shown) = list(request) else { return }
        let reached = shown.notifications
            .filter { $0.notificationID == newestID || $0.createdAtMs <= throughMs }
            .map(\.notificationID)
        readState.clear(reached)
    }

    /// Deletes these notifications of `profileID`'s, and only these (#2730):
    /// the rows the viewer chose, by id — ahead of the contract, as the
    /// clear up to a bound is (backend #1004). An id the profile does not
    /// hold is ignored.
    public func clear(profileID: String, ids: [String]) {
        var request = Notification_V1_ListNotificationsRequest()
        request.profileID = profileID
        guard case .success(let shown) = list(request) else { return }
        let chosen = Set(ids)
        readState.clear(shown.notifications.map(\.notificationID).filter(chosen.contains))
    }

    public func register(on bff: MockBFF) {
        bff.register(path: "/notification.v1.NotificationService/ListNotifications") { [self] (request: Notification_V1_ListNotificationsRequest) in
            list(request)
        }
        bff.register(path: "/notification.v1.NotificationService/MarkAllRead") { [self] (_: Notification_V1_MarkAllReadRequest) in
            readState.markAllRead()
            var response = Notification_V1_CommandResponse()
            response.success = true
            return .success(response)
        }
        bff.register(path: "/notification.v1.NotificationService/MarkRead") { [self] (request: Notification_V1_MarkReadRequest) in
            readState.markRead(request.notificationID)
            var response = Notification_V1_CommandResponse()
            response.success = true
            return .success(response)
        }
        bff.register(path: "/notification.v1.NotificationService/GetNotificationPreferences") { [self] (request: Notification_V1_GetNotificationPreferencesRequest) in
            .success(preferencesLock.withLock { preferences[request.profileID] } ?? Self.defaultPreferences())
        }
        bff.register(path: "/notification.v1.NotificationService/UpdateNotificationPreferences") { [self] (request: Notification_V1_UpdateNotificationPreferencesRequest) -> Result<Notification_V1_NotificationPreferences, ConnectError> in
            // ⚠️ AHEAD OF THE SERVER (#1575, backend #971): a pause of any
            // length is accepted, and the far-future deadline the client sends
            // for "until I turn it back on" (`PushPause.indefiniteMs`) too.
            // The fleet still caps a pause at 8 h until #971 lands; the client
            // offers the longer choices only where they are accepted.
            // Partial: only what's sent changes.
            let updated = preferencesLock.withLock {
                var current = preferences[request.profileID] ?? Self.defaultPreferences()
                for change in request.categories {
                    if let index = current.categories.firstIndex(where: { $0.category == change.category }) {
                        current.categories[index] = change
                    } else {
                        current.categories.append(change)
                    }
                }
                if request.hasPausedUntilMs { current.pausedUntilMs = request.pausedUntilMs }
                if request.hasQuietHours { current.quietHours = request.quietHours }
                if !request.timezone.isEmpty { current.timezone = request.timezone }
                preferences[request.profileID] = current
                return current
            }
            return .success(updated)
        }
        bff.register(path: "/notification.v1.NotificationService/RegisterDevice") { [self] (request: Notification_V1_RegisterDeviceRequest) -> Result<Notification_V1_CommandResponse, ConnectError> in
            guard !request.deviceID.isEmpty, !request.token.isEmpty else {
                return .failure(ConnectError(code: .invalidArgument, message: "device_id and token are required"))
            }
            preferencesLock.withLock { devices[request.profileID, default: [:]][request.deviceID] = request }
            var response = Notification_V1_CommandResponse()
            response.success = true
            return .success(response)
        }
        bff.register(path: "/notification.v1.NotificationService/UnregisterDevice") { [self] (request: Notification_V1_UnregisterDeviceRequest) in
            _ = preferencesLock.withLock { devices[request.profileID]?.removeValue(forKey: request.deviceID) }
            var response = Notification_V1_CommandResponse()
            response.success = true
            return .success(response)
        }
        bff.register(path: "/notification.v1.NotificationService/GetUnreadCount") { [self] (request: Notification_V1_GetUnreadCountRequest) in
            var response = Notification_V1_GetUnreadCountResponse()
            // The account's other profiles (#2034) — the server answers for
            // any profile the account owns: fixed counts, one at zero, one
            // past 99, so the switcher's badges show every case.
            if let other = Self.otherProfileUnread[request.profileID] {
                response.unreadCount = other
                return .success(response)
            }
            let followed = followedPostRows(profileID: request.profileID)
                .filter { !$0.isRead && !readState.isCleared($0.notificationID) }.count
            response.unreadCount = readState.allRead ? 0 : Int64(followed + Self.specs.enumerated().filter { offset, spec in
                !spec.isRead && !readState.isRead("notif-\(offset)") && !readState.isCleared("notif-\(offset)")
            }.count)
            return .success(response)
        }
    }

    /// The unread counts of the viewer account's other profiles (prof-0 and
    /// prof-2, `MockSocialDataset.accountID(for:)`), for the switcher (#2034).
    public static let otherProfileUnread: [String: Int64] = ["prof-0": 0, "prof-2": 128]

    private final class ReadState: @unchecked Sendable {
        private let lock = NSLock()
        private var cleared = false
        /// Rows read one by one (`MarkRead`, #1572).
        private var readIDs: Set<String> = []
        var allRead: Bool { lock.withLock { cleared } }
        func markAllRead() { lock.withLock { cleared = true } }
        func markRead(_ id: String) { _ = lock.withLock { readIDs.insert(id) } }
        func isRead(_ id: String) -> Bool { lock.withLock { cleared || readIDs.contains(id) } }
        /// Rows deleted by a clear (#1574).
        private var clearedIDs: Set<String> = []
        func clear(_ ids: [String]) { lock.withLock { clearedIDs.formUnion(ids) } }
        func isCleared(_ id: String) -> Bool { lock.withLock { clearedIDs.contains(id) } }
    }

    private func list(_ request: Notification_V1_ListNotificationsRequest) -> Result<Notification_V1_ListNotificationsResponse, ConnectError> {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let minute: Int64 = 60_000
        let authors = dataset.authors
        let viewerPosts = dataset.posts
            .filter { $0.authorProfileID == MockSocialDataset.viewerProfileID }
            .sorted { $0.postID < $1.postID }
        guard !authors.isEmpty, !viewerPosts.isEmpty else {
            return .success(Notification_V1_ListNotificationsResponse())
        }

        let posts: [Notification_V1_NotificationView] = Self.specs.enumerated().map { offset, spec in
            var view = Notification_V1_NotificationView()
            view.notificationID = "notif-\(offset)"
            view.targetProfileID = request.profileID
            view.senderProfileID = authors[spec.sender % authors.count].profileID
            // The contract's samples lead with the primary sender.
            view.sampleSenderIds = spec.senderCount > 1
                ? [view.senderProfileID] + spec.samples.map { authors[$0 % authors.count].profileID }
                : []
            view.senderCount = spec.senderCount
            view.kind = spec.kind
            view.subjectKind = .post
            view.subjectID = viewerPosts[spec.post % viewerPosts.count].postID
            view.createdAtMs = nowMs - spec.minutesAgo * minute
            view.isRead = spec.isRead || readState.isRead(view.notificationID)
            return view
        }

        // Supervision notices: the subject is the other side's account, the
        // sender its profile (backend #848). Merged in by time.
        let notices: [Notification_V1_NotificationView] = supervisionNotices.enumerated().compactMap { offset, notice in
            guard notice.senderIndex < authors.count else { return nil }
            var view = Notification_V1_NotificationView()
            view.notificationID = "notif-supervision-\(offset)"
            view.targetProfileID = request.profileID
            view.senderProfileID = authors[notice.senderIndex].profileID
            view.senderCount = 1
            view.kind = notice.kind
            view.subjectKind = .account
            view.subjectID = dataset.accountID(for: authors[notice.senderIndex].profileID)
            view.createdAtMs = nowMs - notice.minutesAgo * minute
            view.isRead = readState.isRead(view.notificationID)
            return view
        }
        let others = notices + followedPostRows(profileID: request.profileID)
        let notifications: [Notification_V1_NotificationView] = (others.isEmpty
            ? posts : (posts + others).sorted { $0.createdAtMs > $1.createdAtMs })
            .filter { !readState.isCleared($0.notificationID) }

        // Paged (#608): at most `limit` from where `page_token` left off, with
        // a token while there are more. The token is an offset here — opaque
        // to the client either way.
        var response = Notification_V1_ListNotificationsResponse()
        let limit = request.limit > 0 ? Int(request.limit) : notifications.count
        let start = min(max(Int(request.pageToken) ?? 0, 0), notifications.count)
        let end = min(start + limit, notifications.count)
        response.notifications = Array(notifications[start..<end])
        response.nextPageToken = end < notifications.count ? String(end) : ""
        response.readHorizonMs = nowMs
        return .success(response)
    }
}
