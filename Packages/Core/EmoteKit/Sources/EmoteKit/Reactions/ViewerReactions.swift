import DesignSystem
import Foundation

/// What the viewer gave one post (#3216): up to three reactions, all emotes
/// together, the same one up to three times. THE ONE STATE of it, pure: the
/// rail, the library and the post's own button all read it, and nothing else
/// counts the viewer's reactions.
///
/// - **A tap is a switch** (`tapped`, the owner, 2026-12-30: « comme un button
///   on off »): it gives its emote once, and takes back one already given,
///   whole, however many times it was. ❤️ too.
/// - **A long press repeats** (`giving`, `repeats`): ×2, ×3, as far as the
///   other emotes given leave room.
/// - **Three in all.** With three given, a tap on an emote not given yet takes
///   the place of the OLDEST.
/// - **In the order given**, the oldest first: the button draws them so, the
///   first at the back (`ViewerReactionsView`).
///
/// Emotes by id, so it is kept and compared without the catalogue. ❤️ is a
/// reaction as any other here; what makes it the post's like is the owner's of
/// the data.
public struct ViewerReactions: Hashable, Sendable {
    /// The most reactions one viewer gives a post, and the most of one emote.
    public static let limit = 3
    /// ❤️, the like's emote.
    public static let heartID = "noto:2764_fe0f"

    public static let none = ViewerReactions([])
    /// ❤️ once: what a tap on a post's ♥ gives.
    public static let heart = ViewerReactions([heartID])

    /// The emotes' ids, the oldest first, one entry each time.
    public let given: [String]

    /// The first three of `given`.
    public init(_ given: [String]) { self.given = Array(given.prefix(Self.limit)) }

    public var isEmpty: Bool { given.isEmpty }
    /// How many reactions: what they add to the post's total.
    public var count: Int { given.count }
    public var hasHeart: Bool { given.contains(Self.heartID) }
    /// ❤️ once and nothing else: the filled ♥, with its animation (#3179).
    public var isHeartAlone: Bool { self == .heart }

    public func times(_ id: String) -> Int { given.count { $0 == id } }

    /// After a tap on `id`, on the rail or in the library: given once, or taken
    /// back whole.
    public func tapped(_ id: String) -> ViewerReactions {
        guard times(id) == 0 else { return without(id) }
        return ViewerReactions((count == Self.limit ? given.dropFirst() : given[...]) + [id])
    }

    /// The repeats a long press on `id` offers: ×2 and ×3 with no other emote
    /// given, ×2 alone beside one other, none beside two.
    public func repeats(of id: String) -> [Int] {
        let most = Self.limit - (count - times(id))
        return most < 2 ? [] : Array(2...most)
    }

    /// The one of them already chosen as the choice comes up: the next one up,
    /// or the most there is.
    public func nextRepeat(of id: String) -> Int? {
        let repeats = repeats(of: id)
        return repeats.first { $0 > times(id) } ?? repeats.last
    }

    /// `id` given `times`, as far as there is room; its repeats side by side,
    /// where it was given first.
    public func giving(_ id: String, times: Int) -> ViewerReactions {
        let others = given.filter { $0 != id }
        let times = min(max(0, times), Self.limit - others.count)
        var next = others
        next.insert(contentsOf: Array(repeating: id, count: times), at: given.firstIndex(of: id) ?? others.count)
        return ViewerReactions(next)
    }

    /// With no `id` left.
    public func without(_ id: String) -> ViewerReactions { ViewerReactions(given.filter { $0 != id }) }

    /// With ❤️ or without, as the post's like says: the like given or taken
    /// back where these were not asked.
    public func with(heart: Bool) -> ViewerReactions {
        guard heart != hasHeart else { return self }
        return heart ? tapped(Self.heartID) : without(Self.heartID)
    }

    /// Each emote once, in the order first given, and how many times.
    public var byEmote: [(id: String, times: Int)] {
        var seen: Set<String> = []
        return given.filter { seen.insert($0).inserted }.map { ($0, times($0)) }
    }

    /// What VoiceOver says of them: "You reacted with ❤️ and 😆 twice"; nil
    /// for none.
    public func spoken(in catalog: EmoteCatalog) -> String? {
        let parts = byEmote.map { entry in
            let emote = catalog.emote(id: entry.id)
            let name = emote.map { $0.isUnicodeEmoji ? $0.glyph : $0.name } ?? "an emote"
            return entry.times == 1 ? name : "\(name) \(Self.timesSpoken(entry.times))"
        }
        guard !parts.isEmpty else { return nil }
        return "You reacted with " + parts.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
    }

    /// VoiceOver's action for the ♥'s long press, the reaction rail (#3077):
    /// the button itself is "React" now.
    public static let railActionName = "Choose a reaction"

    /// A post's ♥ for VoiceOver, its button being "React": "74 thousand
    /// reactions", then what the viewer gave. Nil: nothing to say.
    public func spoken(total: Int?, in catalog: EmoteCatalog = .shared) -> String? {
        let count = total.flatMap { $0 > 0 ? Int64($0) : nil }.map {
            CountFormatter.spokenString(for: $0) + ($0 == 1 ? " reaction" : " reactions")
        }
        let parts = [count, spoken(in: catalog)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// "twice", "three times".
    static func timesSpoken(_ times: Int) -> String {
        switch times {
        case ...1: "once"
        case 2: "twice"
        default: "three times"
        }
    }
}
