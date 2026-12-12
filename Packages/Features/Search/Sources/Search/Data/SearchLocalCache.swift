import CoreModels
import DesignSystem
import Foundation
import LocalStore
import OSLog

/// Search's resting screen on the device (#893), in the LocalStore: the
/// trending people open on their last list at a cold start, offline included,
/// then revalidate, or not at all inside their freshness window
/// (`LocalStorePolicy.trendingRevalidation`).
///
/// Only the server's half of the screen. The recent searches are the
/// viewer's own typing, kept by `RecentSearchStore` already.
///
/// One list (`search.trending`), one page: the people in their order, each
/// with the context their row last said ("Following", "12 followers"), so the
/// rows are whole on the first frame. A person is a versioned JSON record; a
/// format this build cannot read is a miss. Reads are synchronous (the
/// screen's first frame); writes go to a serial queue, each as the viewer
/// captured BEFORE its network call.
final class SearchLocalCache: Sendable {
    static let listKey = "search.trending"
    static let entityType = "search.creator"
    static let format = 1

    private let store: LocalStore
    private let queue = DispatchQueue(label: "cn.wynn.search-local-cache", qos: .utility)
    private let logger = Logger(subsystem: "cn.wynn.core-platform-ios", category: "search-cache")

    /// The trending creators' list (#2390, `LocalRecordList`).
    private let trendingList: LocalRecordList<Record>

    init(store: LocalStore) {
        self.store = store
        trendingList = LocalRecordList(store: store, entityType: Self.entityType, format: Self.format, name: "search")
    }

    /// Who the trending list is being fetched for, captured before the fetch.
    var viewer: LocalStoreViewer? { store.currentViewer }

    /// The stored trending people, and when their list was fetched.
    struct Trending: Equatable {
        var creators: [ExploreCreator]
        var fetchedAt: Date
    }

    func trending() -> Trending? {
        guard let stored = trendingList.read(Self.listKey) else { return nil }
        return Trending(creators: stored.records.compactMap(\.creator), fetchedAt: stored.fetchedAt)
    }

    /// Replaces the stored list: the screen's `retained` page.
    func storeTrending(_ creators: [ExploreCreator], as viewer: LocalStoreViewer?) {
        trendingList.write(
            creators.map { (id: $0.id.rawValue, record: Record($0)) }, to: Self.listKey, as: viewer,
            lifetime: LocalStorePolicy.profileLifetime, listLifetime: LocalStorePolicy.listLifetime
        )
    }

    // MARK: - What each person's row last said (#2853)

    static let contextType = "search.context"

    /// The context each person's row last said ("Following", "12 followers"),
    /// read on the caller's thread: a person not read yet this session opens
    /// on it.
    ///
    /// ⚠️ **Its line count is the row's height.** A remembered person whose
    /// name is their handle is one line (48 pt) until "Following" lands and
    /// two (56 pt) after: drawn from the network alone, the row grew under
    /// the eye a beat after the list appeared, face down, name up, and every
    /// row below it moved. Viewer-scoped, like the trending people: "Following"
    /// is the viewer's edge, never the history's (`RecentSearchStore` is the
    /// device's, so it keeps no context).
    func contexts(for ids: [ProfileID]) -> [ProfileID: ProfileRowContext] {
        guard !ids.isEmpty else { return [:] }
        let decoder = JSONDecoder()
        // Not a use: it is read on every render of the list, and rewritten on every read.
        let keys = ids.map { LocalEntityKey(type: Self.contextType, id: $0.rawValue) }
        let entities = store.entities(keys, countsAsUse: false)
        return entities.reduce(into: [:]) { found, entry in
            guard entry.value.format == Self.format,
                  let record = try? decoder.decode(ContextRecord.self, from: entry.value.payload) else { return }
            found[ProfileID(entry.key.id)] = record.rowContext
        }
    }

    /// Keeps what each person's row says now, as `viewer`'s, captured before
    /// the read.
    func storeContexts(_ contexts: [ProfileID: ProfileRowContext], as viewer: LocalStoreViewer?) {
        guard !contexts.isEmpty else { return }
        let store = store
        let logger = logger
        queue.async {
            let encoder = JSONEncoder()
            let writes = contexts.compactMap { id, context -> LocalEntityWrite? in
                guard let payload = try? encoder.encode(ContextRecord(context)) else { return nil }
                return LocalEntityWrite(
                    key: LocalEntityKey(type: Self.contextType, id: id.rawValue), payload: payload,
                    format: Self.format, lifetime: LocalStorePolicy.profileLifetime
                )
            }
            do {
                try store.write(writes, as: viewer)
            } catch {
                logger.error("search cache write failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    // MARK: - Hashtags (#1776)

    static let hashtagType = "search.hashtag"

    /// A hashtag page's first pages as last read: the posts of Top and
    /// Recent, where each continues, and the tag's count. The page opens on
    /// them, then asks again.
    struct StoredHashtag: Equatable {
        var top: [PostID]
        var topCursor: String?
        var recent: [PostID]
        var recentCursor: String?
        var postCount: Int?
    }

    func hashtag(_ tag: String) -> StoredHashtag? {
        guard let entity = store.entity(LocalEntityKey(type: Self.hashtagType, id: tag)), entity.format == Self.format,
              let record = try? JSONDecoder().decode(HashtagRecord.self, from: entity.payload) else { return nil }
        return record.stored
    }

    func storeHashtag(_ stored: StoredHashtag, tag: String, as viewer: LocalStoreViewer?) {
        let store = store
        let logger = logger
        queue.async {
            guard let payload = try? JSONEncoder().encode(HashtagRecord(stored)) else { return }
            let write = LocalEntityWrite(
                key: LocalEntityKey(type: Self.hashtagType, id: tag), payload: payload, format: Self.format,
                lifetime: LocalStorePolicy.listLifetime
            )
            do {
                try store.write([write], as: viewer)
            } catch {
                logger.error("search cache write failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    struct HashtagRecord: Codable, Equatable {
        var top: [String]
        var topCursor: String?
        var recent: [String]
        var recentCursor: String?
        var postCount: Int?

        init(_ stored: StoredHashtag) {
            top = stored.top.map(\.rawValue)
            topCursor = stored.topCursor
            recent = stored.recent.map(\.rawValue)
            recentCursor = stored.recentCursor
            postCount = stored.postCount
        }

        var stored: StoredHashtag {
            StoredHashtag(
                top: top.map { PostID($0) }, topCursor: topCursor,
                recent: recent.map { PostID($0) }, recentCursor: recentCursor, postCount: postCount
            )
        }
    }

    /// Waits for every write queued so far. Tests only.
    func waitForPendingWrites() {
        trendingList.waitForPendingWrites()
        queue.sync {}
        store.waitForPendingWrites()
    }

    // MARK: - Record

    /// One person as stored. The context is a fixed word, never the case
    /// order: the file outlives the code.
    struct Record: Codable, Equatable {
        var id: String
        var displayName: String
        var handle: String
        var monogram: String
        var avatarURL: URL?
        /// "following", "followers" (with `followerCount`), or absent.
        var context: String?
        var followerCount: Int?

        init(_ creator: ExploreCreator) {
            id = creator.id.rawValue
            displayName = creator.displayName
            handle = creator.handle
            monogram = creator.monogram
            avatarURL = creator.avatarURL
            let stored = ContextRecord(creator.context)
            context = stored.context
            followerCount = stored.followerCount
        }

        var creator: ExploreCreator {
            var creator = ExploreCreator(
                id: ProfileID(id), displayName: displayName, handle: handle, monogram: monogram, avatarURL: avatarURL
            )
            creator.context = ContextRecord(context: context, followerCount: followerCount).rowContext
            return creator
        }
    }

    /// One row's context as stored: a fixed word, never the case order.
    struct ContextRecord: Codable, Equatable {
        /// "following", "followers" (with `followerCount`), or absent.
        var context: String?
        var followerCount: Int?

        var rowContext: ProfileRowContext {
            switch (context, followerCount) {
            case ("following", _): .following
            case ("followers", let count?): .followerCount(count)
            default: .none
            }
        }
    }
}

extension SearchLocalCache.ContextRecord {
    init(_ context: ProfileRowContext) {
        switch context {
        case .following: self.init(context: "following", followerCount: nil)
        case .followerCount(let count): self.init(context: "followers", followerCount: count)
        case .none, .newPostsCount: self.init(context: nil, followerCount: nil)
        }
    }
}
