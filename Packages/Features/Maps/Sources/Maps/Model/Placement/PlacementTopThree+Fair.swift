import CoreGraphics
import Foundation

// A stable, fair top three (#2939, from the map review's C4): raw likes let
// popularity feed itself — one prolific author held two or three of the
// biggest discs, and an old hit kept its seat for days. So:
//
// - **Likes fade with age**: they halve about every two days (`halfLife`),
//   so today's post with fewer likes can beat last week's hit.
// - **One post per author** among the three: the author's next post is
//   simply not a candidate.
// - **One seat kept** for a fresh post (`freshAge`) or a friend's, when one
//   stands in view with a face large enough: the third, never the first.
//
// The three still change only at rest, through the quiet cross-fade
// (#2922), never while a finger is down (`MapFingerWatch`); the hold
// (`Weighting.holdMargin`) stays.

extension PlacementTopThree {
    /// What the pick knows of a candidate's post besides its likes. Unknown
    /// (the post's author not fetched yet): no author to repeat, no age to
    /// fade by, not a friend's.
    struct Facts: Sendable, Equatable {
        /// Who posted it: two posts of one author never stand among the three.
        var author: String?
        /// How long ago it was posted, in seconds, at the pick.
        var age: TimeInterval?
        /// Whether a friend (a mutual follow) posted it.
        var isFriend = false
    }

    /// How long a post's likes take to halve (#2939: "about every 2 days").
    static let halfLife: TimeInterval = 2 * 24 * 3600
    /// A post this young is fresh: it may take the kept seat.
    static let freshAge: TimeInterval = 24 * 3600

    /// What a post's likes are worth `age` seconds after it was posted: half
    /// every `halfLife`. No age known, or a date ahead of the clock: in full.
    static func fade(age: TimeInterval?) -> Double {
        guard let age, age > 0 else { return 1 }
        return pow(0.5, age / halfLife)
    }

    /// A candidate's likes: a likes-ranked face's score. A class ranked by
    /// recency (a friend's, a recent post) carries a time, not likes.
    static func likes(of candidate: Candidate) -> Double {
        candidate.priority.rank == .rest ? max(candidate.priority.score, 0) : 0
    }

    /// Whether `candidate` may take the kept seat: posted under `freshAge`
    /// ago, or by a friend.
    static func isFreshOrFriend(_ candidate: Candidate) -> Bool {
        if candidate.facts.isFriend || candidate.priority.rank != .rest { return true }
        return candidate.facts.age.map { $0 < freshAge } ?? false
    }

    /// Whether `candidate`'s face is large enough for the kept seat: a medium
    /// face or larger in the resting layout, or as large as this visit lets
    /// it be (#2938's `ceiling`). A small one under its ceiling stands where
    /// faces crowd: grown to the third disc, it would push its neighbours far.
    static func isLargeEnough(_ candidate: Candidate) -> Bool {
        candidate.tier <= .medium || candidate.tier <= candidate.ceiling
    }

    /// Whether `candidate` may follow `above` among the three: clear of
    /// their discs, and not one more post of an author already there.
    static func admits(_ candidate: Candidate, after above: [Candidate], config: PlacementConfig) -> Bool {
        if let author = candidate.facts.author, above.contains(where: { $0.facts.author == author }) { return false }
        return isClear(candidate, of: above, config: config)
    }

    /// `ids` (already ordered: a lead, a focus first) made fair: a post whose
    /// author stands above it gives its place to the next of the ranking that
    /// is admitted, and the third seat is kept (`seated`). An id the
    /// candidates do not hold (a focus drawn only thanks to its boost) keeps
    /// its place. `heard`: `pick`'s. Pure.
    static func settled(
        _ ids: [String], candidates: [Candidate], viewport: CGRect, current: [String],
        config: PlacementConfig = .default, weighting: Weighting = .shipped, heard: [String: Date] = [:]
    ) -> [String] {
        let byID = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ranking = Ranking(candidates, viewport: viewport, current: current, weighting: weighting, heard: heard)
        var kept: [String] = []
        for id in ids where kept.count < count {
            guard let candidate = byID[id] else {
                kept.append(id)
                continue
            }
            // The first stands whatever its author: it is the lead or the focus.
            let above = kept.compactMap { byID[$0] }
            guard kept.isEmpty || admits(candidate, after: above, config: config) else { continue }
            kept.append(id)
        }
        for candidate in ranking.order where kept.count < count && !kept.contains(candidate.id)
            && admits(candidate, after: kept.compactMap { byID[$0] }, config: config) {
            kept.append(candidate.id)
        }
        guard !kept.isEmpty, !kept.contains(where: { byID[$0].map(isFreshOrFriend) ?? false }) else { return kept }
        let above = Array(kept.prefix(count - 1))
        let known = above.compactMap { byID[$0] }
        guard let seat = seat(after: known, taken: Set(kept), ranking: ranking.order, config: config) else {
            return kept
        }
        return above + [seat.id]
    }

    /// `picked` with the kept seat: when none of the three is fresh or a
    /// friend's, the best such candidate in `ranking` with a face large
    /// enough, of another author, clear of the discs above, takes the third
    /// seat — never the first. None: `picked` as it is.
    static func seated(_ picked: [Candidate], ranking: [Candidate], config: PlacementConfig) -> [Candidate] {
        guard !picked.isEmpty, !picked.contains(where: isFreshOrFriend) else { return picked }
        let above = Array(picked.prefix(count - 1))
        guard let seat = seat(after: above, taken: Set(picked.map(\.id)), ranking: ranking, config: config) else {
            return picked
        }
        return above + [seat]
    }

    /// The best fresh or friend's candidate of `ranking` that may follow
    /// `above`: large enough, not `taken`, admitted.
    private static func seat(
        after above: [Candidate], taken: Set<String>, ranking: [Candidate], config: PlacementConfig
    ) -> Candidate? {
        ranking.first { candidate in
            isFreshOrFriend(candidate) && isLargeEnough(candidate) && !taken.contains(candidate.id)
                && admits(candidate, after: above, config: config)
        }
    }
}
