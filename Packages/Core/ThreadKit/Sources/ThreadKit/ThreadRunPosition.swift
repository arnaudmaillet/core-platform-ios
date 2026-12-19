/// Where a row stands in a RUN (#3029): consecutive messages from one person,
/// drawn as one block — the face and the `Name · hour` line once, on the
/// first; the messages after it tight under it, at the text's leading edge.
///
/// The host works it out from its list (who wrote, when, what stands
/// between), never from cells, so a reload, a scroll and a test agree. A
/// post's comments are never grouped: each is its own item, and stays
/// `.alone`.
public enum ThreadRunPosition: Equatable, Sendable {
    /// A run of one: the row as it always was.
    case alone
    /// The run's first row, with more under it.
    case first
    /// Inside the run, with more under it.
    case middle
    /// The run's last row.
    case last

    /// The face and the name line: only a run's first row draws them.
    public var drawsHeader: Bool { self == .alone || self == .first }

    /// Whether the next row continues the run: the gap under this one is the
    /// run's, not the one between runs.
    public var isFollowedInRun: Bool { self == .first || self == .middle }

    /// The position of a row that opens a run or not, and is followed in it
    /// or not.
    public init(opensRun: Bool, followedInRun: Bool) {
        switch (opensRun, followedInRun) {
        case (true, false): self = .alone
        case (true, true): self = .first
        case (false, true): self = .middle
        case (false, false): self = .last
        }
    }
}
