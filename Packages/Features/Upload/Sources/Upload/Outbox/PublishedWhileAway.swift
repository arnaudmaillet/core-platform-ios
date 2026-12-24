import CoreModels
import UploadInterface

/// The posts that went out while the app was not in front (#3108): said once
/// the viewer is back and looking, since a toast played behind the lock screen
/// is one nobody saw, and "View" with it.
///
/// - One word for all of them: the author's first post if it is among them,
///   else the latest.
/// - Not over the way in: there is a shell to say it, and the app has been
///   active and uncovered for `calmLooks` looks in a row, which the unlock's
///   and the launch's own animations are over by.
/// - Kept in memory only. One deleted meanwhile, or whose viewer has gone, is
///   not said.
@MainActor
final class PublishedWhileAway {
    private let surroundings: any OutboxSurroundings
    /// Whether the post is still its author's, and theirs still the profile
    /// in front (`JustPublishedPosts.contains`).
    private let isStillThere: (PostID) -> Bool
    private let say: (PublishedPost) -> Void
    /// Oldest first.
    private var held: [PublishedPost] = []
    private var saying: Task<Void, Never>?
    /// Whether there is a shell to say it: none yet while the app launches.
    var isHeard = false { didSet { sayWhenBack() } }

    /// Whether it is about to say one.
    var isWaiting: Bool { saying != nil }

    static let calmLooks = 4
    static let look: Duration = .milliseconds(200)

    init(
        surroundings: any OutboxSurroundings, isStillThere: @escaping (PostID) -> Bool,
        say: @escaping (PublishedPost) -> Void
    ) {
        self.surroundings = surroundings
        self.isStillThere = isStillThere
        self.say = say
    }

    /// Said at once to a viewer who is there, unless one is about to be said:
    /// the latest then speaks for both.
    func landed(_ post: PublishedPost) {
        guard !surroundings.isActive || !isHeard || !held.isEmpty else { return say(post) }
        held.append(post)
        sayWhenBack()
    }

    /// Called at every change of the surroundings.
    func sayWhenBack() {
        guard !held.isEmpty, saying == nil, isHeard, surroundings.isActive else { return }
        saying = Task { await sayOnceCalm() }
    }

    private func sayOnceCalm() async {
        defer { saying = nil }
        var calm = 0
        while calm < Self.calmLooks {
            // Left again: the next return starts over.
            guard surroundings.isActive else { return }
            calm = surroundings.isCovered ? 0 : calm + 1
            try? await surroundings.pause(Self.look)
        }
        guard surroundings.isActive else { return }
        let posts = held.filter { isStillThere($0.id) }
        held = []
        guard let post = posts.last(where: \.isFirst) ?? posts.last else { return }
        say(post)
    }
}
