import CoreModels
import DesignSystem
import Foundation
import ThreadKit

/// One subtitle cue: a semantic comment reduced to what the subtitle zone
/// renders.
public struct SubtitleCue: Equatable, Sendable, Identifiable {
    public let id: String
    public let text: String
    /// Playback-timeline anchor, in seconds from the media's start. Always
    /// nil today — the comment API carries no timestamp payloads yet; nil
    /// cues are paced evenly from page activation. When the payload lands,
    /// populate this and scheduling moves onto the player clock
    /// (`SnapSubtitleView` keeps rendering "the current cue" either way).
    public let at: TimeInterval?
    /// The comment author's avatar, shown leading the cue pill (its skeleton
    /// while it loads); without one, the author's initials (#1750).
    public let avatarURL: URL?
    public let monogram: String

    public init(id: String, text: String, at: TimeInterval? = nil, avatarURL: URL? = nil, monogram: String = "?") {
        self.id = id
        self.text = text
        self.at = at
        self.avatarURL = avatarURL
        self.monogram = monogram
    }
}

/// Distills a post's comments into the subtitle zone's cue list — the snap
/// page's COMMENT STREAM. Pure and deterministic, like `CommentTickerBuilder`:
/// the same comments always produce the same cues.
///
/// THE ZONE IS NEVER BLANK ON A POST THAT HAS COMMENTS (product rule
/// 2026-08-08). Two things used to empty it, and both are gone:
///
///   • a minimum-cue gate (3) that hid the zone on sparse posts — which is
///     most of them; the "No comments yet" pill then couldn't cover for it
///     either, because the post is not empty. The result was a page that
///     had a conversation and showed no sign of it.
///   • the ticker's claim applied unconditionally: a reaction-shaped body
///     was excluded from the zone even when the band was BELOW its own
///     engagement gate and rendered nothing. Two short comments meant two
///     invisible comments.
///
/// Precedence therefore depends on whether the band is actually on screen.
/// When it renders, it keeps first claim and the zone takes the semantic
/// remainder — one comment, one surface, as before. When it does not, every
/// comment falls through to the zone, and a post whose comments are all
/// reaction-shaped still shows them (`cues(from:requiringSemanticShape:)`
/// runs a second, shape-blind pass rather than returning nothing).
///
/// Note the ticker's `isReactionShaped` cannot be reused as a bare
/// complement — it was designed under the band's 20-grapheme precondition,
/// and applied raw it would misclassify a long emoji-bearing sentence as a
/// reaction.
public struct SubtitleCommentBuilder: Sendable {
    /// Fewest words a body may carry and still read as a thought rather than
    /// a reaction — unless it clears `minCharacterCount` instead.
    public static let minWordCount = 4
    /// Grapheme floor admitting word-sparse but substantial bodies.
    public static let minCharacterCount = 25
    /// Cue cap; the zone wraps around, so it never needs more.
    public static let maxItems = 12

    public init() {}

    /// The cue list for `postID`.
    ///
    /// `tickerIsRendering` is the band's RESOLVED state — whether
    /// `CommentTickerBuilder` actually produced a queue for this post, not
    /// whether the bodies look reaction-shaped. Pass `false` and the zone
    /// speaks for every comment, because nothing else will.
    ///
    /// Empty only when `entries` is (or holds nothing but blank bodies), or
    /// when the band is carrying every comment already.
    public func build(
        _ entries: [CommentEntry],
        postID: PostID,
        tickerIsRendering: Bool = true
    ) -> [SubtitleCue] {
        let candidates = tickerIsRendering
            ? entries.filter { !Self.isClaimedByTicker(Self.line(of: $0)) }
            : entries
        let semantic = cues(from: candidates, requiringSemanticShape: true)
        // The no-blank floor: a post with comments the band isn't showing
        // gets them here whatever their shape. "W" reads oddly in a cue
        // pill, and it reads far better than an empty zone on a post that
        // has a conversation.
        let resolved = semantic.isEmpty
            ? cues(from: candidates, requiringSemanticShape: false)
            : semantic
        // Delivery (recency) order, deliberately unshuffled: the band
        // shuffles to break up look-alike reactions; sentences read best in
        // the order people wrote them.
        return Array(resolved.prefix(Self.maxItems))
    }

    /// The stream as the page's ONE surface (#2759): every comment, whatever
    /// its shape — reactions included, since nothing else shows them — in
    /// delivery order, capped like any cue list.
    public func buildEvery(_ entries: [CommentEntry], postID: PostID) -> [SubtitleCue] {
        Array(cues(from: entries, requiringSemanticShape: false).prefix(Self.maxItems))
    }

    /// Whether `preview` — the first page's first TOP-LEVEL comments, without
    /// the replies the page threads in after them (`ListPreviews`, #2003) —
    /// picks the same first cue the page will, whether the band renders or
    /// not. It does when it reaches a thought before any comment with
    /// replies (those could come first on the page), or when it is the
    /// page's whole top level, with no replies at all.
    ///
    /// ⚠️ A preview that cannot decide is no seed: its zone would open on a
    /// cue the page replaces after the landing. A post whose comments open
    /// on a train of reactions is the common case.
    public static func previewDecidesFirstCue(_ preview: [CommentEntry], isWholeTopLevel: Bool) -> Bool {
        func decides(tickerIsRendering: Bool) -> Bool {
            for entry in preview {
                let body = line(of: entry)
                let candidate = !tickerIsRendering || !isClaimedByTicker(body)
                if candidate, !body.isEmpty, isSemanticShaped(body) { return true }
                if (entry.replyCount ?? 0) > 0 { return false }
            }
            return isWholeTopLevel
        }
        return decides(tickerIsRendering: true) && decides(tickerIsRendering: false)
    }

    private func cues(from entries: [CommentEntry], requiringSemanticShape: Bool) -> [SubtitleCue] {
        var seenBodies = Set<String>()
        var cues: [SubtitleCue] = []
        for entry in entries {
            // One line of words (#2309): a voice alone speaks as "🎙 12″".
            let body = Self.line(of: entry)
            guard !body.isEmpty,
                  !requiringSemanticShape || Self.isSemanticShaped(body),
                  seenBodies.insert(CommentTickerBuilder.dedupKey(body, of: entry)).inserted else { continue }
            cues.append(SubtitleCue(
                id: entry.id, text: body, avatarURL: entry.authorAvatarURL,
                monogram: MonogramAvatarView.monogram(name: entry.authorName, handle: entry.authorHandle)
            ))
        }
        return cues
    }

    /// A comment's line in the zone: its one line of words (#2309 — "🎙
    /// 12″" for a voice alone), flattened.
    static func line(of entry: CommentEntry) -> String {
        flattened(entry.oneLineText)
    }

    /// Subtitles render one visual block, so embedded newlines collapse
    /// instead of disqualifying (the band rejects them because a conveyor
    /// bubble is strictly single-line).
    static func flattened(_ body: String) -> String {
        body.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// The ticker's admission, verbatim: within its grapheme cap and
    /// reaction-shaped. Runs first so the two surfaces partition cleanly.
    static func isClaimedByTicker(_ body: String) -> Bool {
        body.count <= CommentTickerBuilder.maxCharacterCount
            && CommentTickerBuilder.isReactionShaped(body)
    }

    /// Semantic shape: enough words to be a thought, or enough substance to
    /// clear the grapheme floor. Emoji *presence* never disqualifies — only
    /// the ticker's claim (which owns emoji-dominant shorts) does.
    static func isSemanticShaped(_ body: String) -> Bool {
        body.split(whereSeparator: \.isWhitespace).count >= Self.minWordCount
            || body.count >= Self.minCharacterCount
    }
}
