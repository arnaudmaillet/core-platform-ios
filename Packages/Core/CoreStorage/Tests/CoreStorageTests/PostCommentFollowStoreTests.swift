import Foundation
import Testing
@testable import CoreStorage

/// A post's bell (#2715): one state per post, on by default for the viewer's
/// own post, turned on by commenting unless the viewer turned it off there,
/// and optimistic, a refusal taken back.
struct PostCommentFollowStoreTests {
    /// What the server was sent, and whether it refuses.
    private final class Server: PostCommentFollowSyncing, @unchecked Sendable {
        private let lock = NSLock()
        private var _sent: [(String, Bool)] = []
        private var _refuses = false
        var sent: [(String, Bool)] { lock.withLock { _sent } }
        var refuses: Bool {
            get { lock.withLock { _refuses } }
            set { lock.withLock { _refuses = newValue } }
        }

        func setFollowing(_ isOn: Bool, postID: String) async throws {
            lock.withLock { _sent.append((postID, isOn)) }
            if refuses { throw URLError(.notConnectedToInternet) }
        }
    }

    private static func store(
        profile: String? = "prof-me", sync: (any PostCommentFollowSyncing)? = nil, suite: String = #function
    ) -> (PostCommentFollowStore, StorageScope) {
        let defaults = UserDefaults(suiteName: "PostCommentFollowStoreTests.\(suite)")!
        defaults.removePersistentDomain(forName: "PostCommentFollowStoreTests.\(suite)")
        let scope = StorageScope(owner: profile.map { .member(account: "acct-1", profile: $0) } ?? .guest)
        return (PostCommentFollowStore(defaults: defaults, scope: scope, sync: sync), scope)
    }

    @Test func theViewersOwnPostFollowsByDefault() {
        let (store, _) = Self.store()
        #expect(store.isFollowing("p-mine", authorID: "prof-me"))
        #expect(!store.isFollowing("p-theirs", authorID: "prof-lena"))
        #expect(!store.isFollowing("p-unknown", authorID: nil))
    }

    @Test func aTapIsTheViewersChoiceFromThenOn() async {
        let server = Server()
        let (store, _) = Self.store(sync: server)
        #expect(await store.setFollowing(false, postID: "p-mine"))
        #expect(!store.isFollowing("p-mine", authorID: "prof-me"), "turned off on the viewer's own post")
        #expect(await store.setFollowing(true, postID: "p-theirs"))
        #expect(store.isFollowing("p-theirs", authorID: "prof-lena"))
        #expect(server.sent.map(\.0) == ["p-mine", "p-theirs"])
        #expect(server.sent.map(\.1) == [false, true])
    }

    /// The first comment turns it on, once; on a post where the viewer had
    /// turned it off, it stays off.
    @Test func commentingTurnsItOnUnlessTurnedOffBefore() async {
        let (store, _) = Self.store(sync: Server())
        #expect(await store.didComment(on: "p-theirs", authorID: "prof-lena") == .turnedOn)
        #expect(store.isFollowing("p-theirs", authorID: "prof-lena"))
        #expect(await store.didComment(on: "p-theirs", authorID: "prof-lena") == .unchanged, "said once")

        await store.setFollowing(false, postID: "p-quiet")
        #expect(await store.didComment(on: "p-quiet", authorID: "prof-lena") == .unchanged)
        #expect(!store.isFollowing("p-quiet", authorID: "prof-lena"), "it stays off")

        #expect(await store.didComment(on: "p-mine", authorID: "prof-me") == .unchanged, "on already")
    }

    /// Optimistic: the state shows at once; a refusal takes it back, and
    /// every observer hears both.
    @Test func aRefusalTakesTheChangeBack() async {
        let server = Server()
        server.refuses = true
        let (store, _) = Self.store(sync: server)
        let heard = Heard()
        let observation = store.changes.observe { heard.append($0) }
        defer { observation.cancel() }

        #expect(await store.setFollowing(true, postID: "p-theirs") == false)
        #expect(!store.isFollowing("p-theirs", authorID: "prof-lena"))
        #expect(heard.ids == ["p-theirs", "p-theirs"], "the change, then its rollback")

        #expect(await store.didComment(on: "p-theirs", authorID: "prof-lena") == .unchanged)
        #expect(!store.isFollowing("p-theirs", authorID: "prof-lena"))
    }

    /// Each profile has its own choices; a guest can follow nothing.
    @Test func theChoicesAreTheActiveProfiles() async {
        let (store, scope) = Self.store()
        #expect(store.appliesToViewer)
        await store.setFollowing(true, postID: "p-theirs")
        scope.owner = .member(account: "acct-1", profile: "prof-other")
        #expect(!store.isFollowing("p-theirs", authorID: "prof-lena"))
        #expect(store.isFollowing("p-other", authorID: "prof-other"), "the new profile's own post")
        #expect(store.explicitChoices(of: "prof-me").isEmpty, "another profile's choices: none while it isn't active")
        #expect(store.explicitChoices(of: "prof-other").isEmpty)
        scope.owner = .member(account: "acct-1", profile: "prof-me")
        #expect(store.explicitChoices(of: "prof-me") == ["p-theirs": true])
        scope.owner = .guest
        #expect(!store.appliesToViewer)
    }
}

private final class Heard: @unchecked Sendable {
    private let lock = NSLock()
    private var _ids: [String] = []
    var ids: [String] { lock.withLock { _ids } }
    func append(_ id: String) { lock.withLock { _ids.append(id) } }
}
