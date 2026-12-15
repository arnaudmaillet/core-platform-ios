import CoreModels
import Foundation

/// The row plays like Stories (#2934, `-map-mvp`): what a tap on a face
/// plays, and how much of the face's ring is left. Pure: the screen hands in
/// each person's map posts (`MapAuthorPostLocating`), when "new" starts for
/// them, and which posts were watched (`MapSeenPosts`).
///
/// - **New** is the row's ring's word (#2922, `MapRowUnseen.hasNew`): a map
///   post published after the later of the viewer's last visit and the last
///   time they saw that person's posts.
/// - **A tap** on a face wearing the ring plays the new posts not watched
///   yet, newest first; a face without the ring selects, as the row always
///   did (the owner 2026-12-14).
/// - **The ring** shows what is left: the new posts not watched, over the
///   new posts — 1 is the closed ring, 0 is none.
enum MapRowStories {
    /// `posts` that are new since `since`, playable (with an id), newest
    /// first.
    static func newPosts(_ posts: [MapAuthorPost], since: Date) -> [MapAuthorPost] {
        newestFirst(posts.filter { $0.postID != nil && $0.publishedAt > since })
    }

    /// What is still to play of a person: their new posts not watched,
    /// newest first.
    static func playable(
        _ posts: [MapAuthorPost], since: Date, watched: (PostID) -> Bool
    ) -> [MapAuthorPost] {
        newPosts(posts, since: since).filter { post in post.postID.map { !watched($0) } ?? false }
    }

    /// How much of the ring is left: the new posts not watched over the new
    /// posts (1: all new, a closed ring; 0: all watched, no ring); nil when
    /// nothing is new — the ring is the row's own rule then.
    static func ringLeft(_ posts: [MapAuthorPost], since: Date, watched: (PostID) -> Bool) -> Double? {
        let new = newPosts(posts, since: since)
        guard !new.isEmpty else { return nil }
        let left = new.filter { post in post.postID.map { !watched($0) } ?? false }.count
        return Double(left) / Double(new.count)
    }

    /// Newest first; a tie by id, so the order never depends on the input's.
    static func newestFirst(_ posts: [MapAuthorPost]) -> [MapAuthorPost] {
        posts.sorted { lhs, rhs in
            if lhs.publishedAt != rhs.publishedAt { return lhs.publishedAt > rhs.publishedAt }
            return (lhs.postID?.rawValue ?? "") < (rhs.postID?.rawValue ?? "")
        }
    }
}

/// The reader opened from a row face (#2934): that person's posts, then the
/// next person in the row with something new, and the next — the seam
/// between two people titled "→ Tom" — until nobody in the row has anything
/// new. Pure: the screen says, person by person, what each still has to play
/// (`MapRowStories.playable`), or nil while it does not know yet.
///
/// One kind of page per reader (#1421, as `MapReaderTrail`): the first
/// post's. A person whose new posts are all of the other kind is passed; the
/// posts of the other kind stay new, and their ring says so.
struct MapRowStoryQueue {
    /// A person of the row, as the queue names them.
    struct Person: Equatable {
        let id: ProfileID
        /// What the seam's title says.
        let firstName: String
    }

    /// One post served, and whose it is.
    struct Item: Equatable {
        let post: MapAuthorPost
        let person: ProfileID
        var id: PostID { post.postID ?? PostID("") }
    }

    /// The reader's kind: the first post's.
    let isText: Bool
    /// Every post served, in order: the tapped person's first.
    private(set) var served: [Item]
    /// The people after the tapped one, in the row's order.
    private let after: [Person]
    /// The next of `after` to ask.
    private var nextPerson = 0
    /// The posts of the person being played, not served yet.
    private var pending: [Item] = []
    /// The seams' titles, on the first post of each person after the first.
    private(set) var seams: [PostID: String] = [:]
    /// The person whose posts the queue waits for (`next`'s `playable`
    /// answered nil): the screen asks for them, then calls `next` again.
    private(set) var waitingFor: ProfileID?

    /// The queue for a tap on `tapped`, who plays `posts` (`MapRowStories
    /// .playable`); nil when there is nothing to play. `row` is the row's people
    /// in order: the ones after `tapped` follow.
    init?(tapped: Person, posts: [MapAuthorPost], row: [Person]) {
        let playable = posts.filter { $0.postID != nil }
        guard let first = playable.first else { return nil }
        isText = first.isText
        served = playable.filter { $0.isText == first.isText }.map { Item(post: $0, person: tapped.id) }
        let index = row.firstIndex(of: tapped) ?? row.firstIndex { $0.id == tapped.id }
        after = index.map { Array(row[(row.index(after: $0))...]) } ?? []
    }

    /// The tapped person's posts: the reader's first page.
    var firstPage: [PostID] { served.map(\.id) }

    /// The next posts, at most `count`: the person being played, then the
    /// next person with something to play of the reader's kind. Stops early
    /// at a person `playable` does not know yet (`waitingFor`); empty at
    /// the end.
    mutating func next(count: Int, playable: (ProfileID) -> [MapAuthorPost]?) -> [PostID] {
        waitingFor = nil
        var taken: [PostID] = []
        while taken.count < count {
            if pending.isEmpty, !advance(playable: playable) { break }
            let item = pending.removeFirst()
            served.append(item)
            taken.append(item.id)
        }
        return taken
    }

    /// Whether the row has anyone left to ask.
    var hasPeopleLeft: Bool { nextPerson < after.count || !pending.isEmpty }

    /// Moves on to the next person with posts of the reader's kind; false
    /// at the end, or while waiting for someone.
    private mutating func advance(playable: (ProfileID) -> [MapAuthorPost]?) -> Bool {
        while nextPerson < after.count {
            let person = after[nextPerson]
            guard let posts = playable(person.id) else {
                waitingFor = person.id
                return false
            }
            nextPerson += 1
            let known = Set(served.map(\.id))
            let items = posts
                .filter { $0.postID != nil && $0.isText == isText }
                .map { Item(post: $0, person: person.id) }
                .filter { !known.contains($0.id) }
            guard let first = items.first else { continue }
            seams[first.id] = Self.seamTitle(person.firstName)
            pending = items
            return true
        }
        return false
    }

    /// The person whose post `post` is.
    func item(of post: PostID) -> Item? {
        served.first { $0.id == post }
    }

    /// The title at the seam onto `name`'s posts: "→ Tom".
    static func seamTitle(_ name: String) -> String { "→ " + name }
}
