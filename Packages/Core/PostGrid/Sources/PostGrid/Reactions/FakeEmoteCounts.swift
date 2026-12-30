import CoreModels
import EmoteKit

/// Counts FAKE until the backend sends them (#2651): one number per (post,
/// emote) — a post's reactions (`SimulatedPostReactions`) and the quick
/// composer's emote order (`SnapQuickComment.emotes`) — or per (post, key) — the ☆'s and ↗'s counts on the author line
/// (`SnapPageFooter`) —, the same at every opening, a mix of none, a few and
/// many.
public enum FakeEmoteCounts {
    /// The count `emote` shows on `post`: 0 (hidden) for about a third,
    /// then tens, hundreds, thousands, tens of thousands.
    public static func count(for emote: Emote, on post: PostID) -> Int {
        count(key: emote.id, on: post)
    }

    /// A count for `key` on `post`, by the same rule: an emote's id, or the
    /// author line's "save" and "share" (#3044) until the server sends them.
    // FAKE until backend#1005 (the save count, and what a share counts).
    public static func count(key: String, on post: PostID) -> Int {
        let hash = seed("\(post.rawValue)|\(key)")
        let value = Int(truncatingIfNeeded: (hash >> 8) & 0xFFFF)
        switch hash % 10 {
        case 0...2: return 0
        case 3...5: return 1 + value % 99
        case 6...7: return 100 + value % 900
        case 8: return 1_000 + value % 19_000
        default: return 10_000 + (value * 7) % 90_000
        }
    }

    /// FNV-1a, 64 bits: stable across launches, unlike `Hasher`.
    private static func seed(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}
