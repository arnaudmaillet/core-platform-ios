import Foundation

// When the mock's posts were published (#2938, the owner, 2026-12-16): over
// the last week, measured back from this launch. They sat on a fixed epoch
// (2026-05-28), so a few months on every post was ~28 weeks old — and the
// map's "age shows by size" drew every face outside the top three at the
// smallest size. Spread over the week, the map shows the rule as the fleet
// would: some posts from today at full size, some from the last three days a
// tier smaller, some older two tiers smaller.
//
// Deterministic: an age is a pure function of the post's place in the
// timeline, so every launch shows the same mix, and the timeline stays
// newest first end to end (it is served in ARRAY order): the arrivals ahead
// of the clock, the corpus, the viewer's own posts, then the world.

extension MockSocialDataset {
    /// The moment every seeded age is measured back from: this launch,
    /// pinned once per process, so the datasets a process builds agree.
    static let launchMS = Int64(Date().timeIntervalSince1970 * 1000)

    /// The seeded posts' ages, in milliseconds before `launchMS`.
    enum Ages {
        static let minute: Int64 = 60_000
        static let hour: Int64 = 60 * minute
        static let day: Int64 = 24 * hour

        /// The corpus's bands, newest first: each a share of the corpus and
        /// the ages it runs over, clear of the map's age bounds (1 and 3
        /// days, `MapVisitOpening.ageTier`) so a session's hours never move
        /// a post across one.
        static let corpusBands: [(share: Double, from: Int64, to: Int64)] = [
            (0.35, 2 * minute, 22 * hour), // today
            (0.35, 25 * hour, 71 * hour), // one to three days
            (0.30, 73 * hour, 5 * day) // older
        ]

        /// The corpus's `index`-th post of `count`, newest first. The map's
        /// scatter places posts by id, not by index, so every area of it
        /// draws from every band.
        static func corpus(_ index: Int, of count: Int) -> Int64 {
            let fraction = Double(index) / Double(max(count, 1))
            var start = 0.0
            for (position, band) in corpusBands.enumerated() {
                let end = start + band.share
                if fraction < end || position == corpusBands.count - 1 {
                    let within = min(max((fraction - start) / band.share, 0), 1)
                    return band.from + Int64(Double(band.to - band.from) * within)
                }
                start = end
            }
            return corpusBands[0].from
        }

        /// The viewer's own `index`-th post: just older than the corpus.
        static func viewer(_ index: Int) -> Int64 {
            5 * day + 2 * hour + Int64(index) * 10 * minute
        }

        /// The world's `index`-th post of `count` (`MockWorldSeed`): the
        /// timeline's oldest tail, up to a week.
        static func world(_ index: Int, of count: Int) -> Int64 {
            let span = 2 * day - 5 * hour
            return 5 * day + 4 * hour + span * Int64(index) / Int64(max(count, 1))
        }
    }
}
