import Foundation

/// Where a post's bell goes to the server (#2715): following a post's new
/// comments, or not. The app hands its one to its one store; a store without
/// one (tests, previews) keeps the choice on the device.
public protocol PostCommentFollowSyncing: Sendable {
    /// Turns the viewer's following of `postID`'s new comments on or off.
    /// Throws when the server refused or could not be reached: the store
    /// takes its change back.
    func setFollowing(_ isOn: Bool, postID: String) async throws
}

/// Whether the viewer is notified of a post's new comments (#2715): the text
/// page's bell, and the "Turn on / off notifications" row of every post
/// menu. One state per post, so the bell and every menu read and write the
/// same thing.
///
/// **The rules:**
/// - **The viewer's own post** follows by default.
/// - **A tap** (the bell, a menu row) sets the post's state, on or off. It
///   is the viewer's choice from then on.
/// - **Commenting** on a post turns it on, unless the viewer turned it off on
///   that post before (`didComment`).
///
/// **Optimistic:** a change shows at once, every observer hears it, and it
/// goes to `sync`. A refusal takes it back, unless a later change was made
/// meanwhile, and the caller says so.
///
/// **Per viewer:** the choices are the active profile's (`StorageScope`), in
/// `UserDefaults`, as the saved posts are (`PostBookmarkStore`). One instance
/// in the app, built by the composition root only while `-post-comment-bell`
/// is on: a host handed none shows no bell and no menu row.
public final class PostCommentFollowStore: @unchecked Sendable {
    private static let baseKey = "profile.postCommentFollows"
    private let defaults: UserDefaults
    private let scope: StorageScope
    private let sync: (any PostCommentFollowSyncing)?
    private let lock = NSLock()
    /// Each post's latest write, so a refusal takes back only its own.
    private var writes: [String: Int] = [:]

    /// The post whose state changed, after every change and every rollback,
    /// on the thread that made it.
    public let changes = StoreChanges<String>()

    /// What commenting did to a post's bell (`didComment`).
    public enum CommentOutcome: Equatable, Sendable {
        /// The bell turned on: the toast says so, once, with "Turn off".
        case turnedOn
        /// Nothing changed: the bell was on already, the viewer had turned it
        /// off on this post, or the server refused.
        case unchanged
    }

    public init(defaults: UserDefaults = .standard, scope: StorageScope, sync: (any PostCommentFollowSyncing)?) {
        self.defaults = defaults
        self.scope = scope
        self.sync = sync
    }

    private var key: String { scope.profileKey(Self.baseKey) }

    /// The viewer's own choices, by post id: absent where they made none.
    private func choices(in key: String) -> [String: Bool] {
        defaults.dictionary(forKey: key) as? [String: Bool] ?? [:]
    }

    /// `profileID`'s choices, by post id, while it is the active profile
    /// (#2715): what the device holds until the server keeps them
    /// (backend#1002) — the mock reads them back after a relaunch.
    public func explicitChoices(of profileID: String) -> [String: Bool] {
        guard viewerProfile == profileID else { return [:] }
        return choices(in: key)
    }

    /// Whether the viewer can follow a post at all: a member's profile. A
    /// guest gets no notifications, so no bell and no menu row.
    public var appliesToViewer: Bool { viewerProfile != nil }

    /// The active profile: whose posts follow by default.
    private var viewerProfile: String? {
        guard case .member(_, let profile?) = scope.owner else { return nil }
        return profile
    }

    /// Whether the viewer follows `postID`'s new comments. `authorID`: the
    /// post's author, whose own post follows by default.
    public func isFollowing(_ postID: String, authorID: String?) -> Bool {
        lock.withLock { choices(in: key)[postID] } ?? isViewer(authorID)
    }

    private func isViewer(_ authorID: String?) -> Bool {
        guard let authorID, let viewer = viewerProfile else { return false }
        return authorID == viewer
    }

    /// Sets the post's state, at once, and sends it to the server. Returns
    /// false when the server refused: the change is taken back then, and the
    /// caller says so.
    @discardableResult
    public func setFollowing(_ isOn: Bool, postID: String) async -> Bool {
        let made = write(isOn, for: postID)
        guard let sync else { return true }
        do {
            try await sync.setFollowing(isOn, postID: postID)
            return true
        } catch {
            rollBack(postID, to: made)
            return false
        }
    }

    /// The viewer commented on `postID` (a comment, a reply or a voice
    /// comment): the bell turns on, unless the viewer turned it off on this
    /// post before, or it is on already.
    public func didComment(on postID: String, authorID: String?) async -> CommentOutcome {
        let choice = lock.withLock { choices(in: key)[postID] }
        guard choice == nil, !isViewer(authorID) else { return .unchanged }
        return await setFollowing(true, postID: postID) ? .turnedOn : .unchanged
    }

    /// One write: whose record, the choice it replaced, and its number.
    private struct Write {
        let key: String
        let before: Bool?
        let number: Int
    }

    /// Writes the choice in the active profile's record.
    private func write(_ isOn: Bool, for postID: String) -> Write {
        let write: Write = lock.withLock {
            let key = key
            var all = choices(in: key)
            let before = all[postID]
            all[postID] = isOn
            defaults.set(all, forKey: key)
            let number = (writes[postID] ?? 0) + 1
            writes[postID] = number
            return Write(key: key, before: before, number: number)
        }
        changes.send(postID)
        return write
    }

    /// Puts the choice `write` replaced back in its record, unless a later
    /// change was made meanwhile: the latest tap wins.
    private func rollBack(_ postID: String, to write: Write) {
        let rolled: Bool = lock.withLock {
            guard writes[postID] == write.number else { return false }
            var all = choices(in: write.key)
            all[postID] = write.before
            defaults.set(all, forKey: write.key)
            return true
        }
        if rolled { changes.send(postID) }
    }
}
