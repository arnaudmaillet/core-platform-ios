import Foundation

/// The review's numbers (#2935, the UX review's "In the product, track"),
/// read from a tally: the owner's three fears — overload, feeling trapped,
/// repetition — as figures, each against its target where the review set
/// one. Pure. Nil where nothing was measured yet.
struct MapUsageNumbers: Equatable {
    let tally: MapUsageTally

    /// The review's targets.
    static let notFingerSecondsPerMinute = 3.0
    static let ringFullWatchShare = 0.7
    static let facesSeenShare = 0.2
    /// Above this share of accidental edge-zoom starts, the owner decides
    /// whether the edge zoom goes (#2941).
    static let accidentalEdgeZoomShare = 0.05

    var minutes: Double { tally.sessionSeconds / 60 }

    /// Seconds a minute of camera motion the finger didn't drive: cuts and
    /// the app's own moves (target ≤ 3). A step's glide is the viewer's own
    /// flick: the finger's.
    var notFingerPerMinute: Double? {
        guard minutes > 0 else { return nil }
        let seconds = tally.seconds(.cut) + tally.seconds(.app)
        return seconds / minutes
    }

    /// Tilts and rotations the viewer didn't ask for (target 0).
    var unrequestedTurns: Int { tally.unrequestedTilts + tally.unrequestedRotations }

    /// Ring taps that end in a full watch (target ≥ 70 %).
    var ringFullWatch: Double? { Self.share(tally.ringTapsFullWatch, of: tally.ringTaps) }

    /// Faces at an opening already seen at the previous one (target < 20 %).
    var facesSeen: Double? { Self.share(tally.openingFacesSeen, of: tally.openingFaces) }

    /// Edge-zoom starts let go within 300 ms, accidental (#2941, target
    /// ≤ 5 %).
    var accidentalEdgeZooms: Double? { Self.share(tally.cancelledEdgeZooms, of: tally.edgeZoomGrabs) }

    var heardPerMinute: Double? { minutes > 0 ? Double(tally.heard) / minutes : nil }
    var heardOpenRate: Double? { Self.share(tally.heardOpened, of: tally.heard) }
    var postsPerReader: Double? {
        tally.readerOpenings > 0 ? Double(tally.readerPosts) / Double(tally.readerOpenings) : nil
    }

    /// The share of ended sessions that ended cleanly (`MapUsageEnding`).
    var cleanEnds: Double? {
        let ended = MapUsageEnding.allCases.reduce(0) { $0 + tally.ended($1) }
        let clean = MapUsageEnding.allCases.filter(\.isClean).reduce(0) { $0 + tally.ended($1) }
        return Self.share(clean, of: ended)
    }

    static func share(_ part: Int, of whole: Int) -> Double? {
        whole > 0 ? Double(part) / Double(whole) : nil
    }

    /// One line of the panel and the export: a figure, its target, met or not.
    struct Line: Codable, Equatable {
        let title: String
        let value: String
        /// Its target, if the review set one.
        let target: String?
        /// Whether it is met; nil without a target or a value.
        let met: Bool?
    }

    /// The targets first, then the other figures, then the counts.
    var lines: [Line] {
        targets + [
            Line(title: "Posts heard per minute", value: Self.decimal(heardPerMinute), target: nil, met: nil),
            Line(title: "Heard posts opened", value: Self.percent(heardOpenRate), target: nil, met: nil),
            Line(title: "Sessions ending cleanly", value: Self.percent(cleanEnds), target: nil, met: nil),
            Line(title: "Posts per reader", value: Self.decimal(postsPerReader), target: nil, met: nil),
        ] + counts
    }

    var targets: [Line] {
        let notFinger = notFingerPerMinute
        let ring = ringFullWatch, seen = facesSeen, accidental = accidentalEdgeZooms
        return [
            Line(
                title: "Camera not driven by the finger (cuts, app)",
                value: notFinger.map { "\(Self.decimal($0)) s/min" } ?? "—",
                target: "≤ 3 s/min", met: notFinger.map { $0 <= Self.notFingerSecondsPerMinute }
            ),
            Line(
                title: "Tilt or rotation not asked for", value: "\(unrequestedTurns)", target: "0",
                met: tally.sessions > 0 ? unrequestedTurns == 0 : nil
            ),
            Line(
                title: "Ring taps ending in a full watch", value: Self.percent(ring), target: "≥ 70 %",
                met: ring.map { $0 >= Self.ringFullWatchShare }
            ),
            Line(
                title: "Faces already seen at the last opening", value: Self.percent(seen), target: "< 20 %",
                met: seen.map { $0 < Self.facesSeenShare }
            ),
            Line(
                title: "Edge zooms let go ≤ 300 ms (accidental)", value: Self.percent(accidental), target: "≤ 5 %",
                met: accidental.map { $0 <= Self.accidentalEdgeZoomShare }
            ),
        ]
    }

    private var counts: [Line] {
        let causes = MapUsageEvent.CameraCause.allCases.map { cause in
            "\(cause.rawValue) \(Self.decimal(tally.seconds(cause))) s"
        }.joined(separator: " · ")
        let ends = MapUsageEnding.allCases.map { "\($0.rawValue) \(tally.ended($0))" }.joined(separator: " · ")
        let rows: [(String, String)] = [
            ("Minutes", Self.decimal(minutes)),
            ("Sessions", "\(tally.sessions)"),
            ("Camera seconds", causes),
            ("Fights (touch ≤ 1 s of an app move)", "\(tally.fights)"),
            ("Steps", "\(tally.steps)"),
            ("Scrubs released short", "\(tally.shortScrubs) of \(tally.scrubs)"),
            ("Double taps undone ≤ 10 s", "\(tally.undoneDoubleTaps) of \(tally.doubleTaps)"),
            ("Rebounds (an empty map)", "\(tally.rebounds)"),
            ("Edge zooms cancelled ≤ 300 ms", "\(tally.cancelledEdgeZooms) of \(tally.edgeZoomGrabs)"),
            ("Posts heard", "\(tally.heard) · \(Self.decimal(tally.heardSeconds)) s"),
            ("Seams crossed", "\(tally.seams)"),
            ("Row taps (ringed)", "\(tally.rowTaps) (\(tally.ringTaps))"),
            ("Session ends", ends),
        ]
        return rows.map { Line(title: $0.0, value: $0.1, target: nil, met: nil) }
    }

    static func percent(_ share: Double?) -> String {
        share.map { "\(Int(($0 * 100).rounded())) %" } ?? "—"
    }

    static func decimal(_ value: Double?) -> String {
        value.map { String(format: "%.1f", $0) } ?? "—"
    }
}
