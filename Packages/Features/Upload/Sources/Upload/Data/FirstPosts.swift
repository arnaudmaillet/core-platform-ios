import CoreModels
import Foundation

/// What an author had posted when they were asked about (#3108): the newest
/// posts, and whether there are more behind them.
public struct EarlierPosts: Sendable, Equatable {
    public let newest: Set<PostID>
    public let hasMore: Bool

    public init(newest: Set<PostID>, hasMore: Bool) {
        self.newest = newest
        self.hasMore = hasMore
    }
}

/// Whether a post is its author's first (#3108), for the word said when it
/// lands. Asked while the post goes out, and never waited for: a post whose
/// answer is not there yet is a post like any other.
///
/// The server lists only the posts an author still has: this device keeps
/// whoever has posted from it, so one who deleted every post is not told of a
/// first one again.
@MainActor
final class FirstPosts {
    private static let key = "posts.postedFromHere"

    private let defaults: UserDefaults
    private let ask: @Sendable (ProfileID) async -> EarlierPosts?
    private var answers: [ProfileID: EarlierPosts] = [:]
    private var asking: [ProfileID: Task<Void, Never>] = [:]

    init(defaults: UserDefaults, ask: @escaping @Sendable (ProfileID) async -> EarlierPosts?) {
        self.defaults = defaults
        self.ask = ask
    }

    /// Once an author, for the life of the app; again after a read that failed,
    /// and never for one who has posted from here.
    @discardableResult
    func prepare(_ author: ProfileID) -> Task<Void, Never>? {
        guard !hasPosted(author), answers[author] == nil, asking[author] == nil else { return asking[author] }
        let task = Task { [weak self, ask] in
            let answer = await ask(author)
            self?.answers[author] = answer
            self?.asking[author] = nil
        }
        asking[author] = task
        return task
    }

    /// `post` landed: whether it is `author`'s first.
    func land(_ post: PostID, by author: ProfileID) -> Bool {
        guard !hasPosted(author) else { return false }
        defaults.set((defaults.stringArray(forKey: Self.key) ?? []) + [author.rawValue], forKey: Self.key)
        guard let answer = answers[author], !answer.hasMore else { return false }
        // A post sent twice under one key is listed already: it is not earlier
        // than itself.
        return answer.newest.subtracting([post]).isEmpty
    }

    private func hasPosted(_ author: ProfileID) -> Bool {
        defaults.stringArray(forKey: Self.key)?.contains(author.rawValue) == true
    }
}
