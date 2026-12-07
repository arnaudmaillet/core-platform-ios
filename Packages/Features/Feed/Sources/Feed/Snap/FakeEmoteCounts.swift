import CoreModels
import EmoteKit

/// The counts under the footer's emote strip (#2651),
/// FAKE until the backend counts reactions: one number per (post, emote),
/// the same at every opening, a mix of none, a few and many. The one place
/// a real source replaces (`SnapFooterEmoteStrip.setPost(_:counts:)` takes
/// any `(Emote) -> Int`).
enum FakeEmoteCounts {
    /// The count `emote` shows on `post`: 0 (hidden) for about a third,
    /// then tens, hundreds, thousands, tens of thousands.
    static func count(for emote: Emote, on post: PostID) -> Int {
        count(key: emote.id, on: post)
    }

    /// A count for `key` on `post`, by the same rule: an emote's id, or the
    /// bottom bar's "save" and "share" (#2779) until the server sends them.
    // FAKE until backend#1005 (the save count, and what a share counts).
    static func count(key: String, on post: PostID) -> Int {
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
