import Foundation

/// The map's usage as counts (#2935): what every event adds up to, and the
/// only thing a 13–17 account's events are kept as. Summable, so one tally per
/// set of dimensions reads as one for the flag on or off.
struct MapUsageTally: Codable, Equatable, Sendable {
    var sessions = 0
    var sessionSeconds = 0.0
    /// Camera seconds and moves, by `MapUsageEvent.CameraCause`'s raw value.
    var cameraSeconds: [String: Double] = [:]
    var cameraMoves: [String: Int] = [:]
    var unrequestedTilts = 0
    var unrequestedRotations = 0
    var fights = 0
    var steps = 0
    var scrubs = 0
    var shortScrubs = 0
    var doubleTaps = 0
    var undoneDoubleTaps = 0
    var rebounds = 0
    var edgeZoomGrabs = 0
    var cancelledEdgeZooms = 0
    var heard = 0
    var heardSeconds = 0.0
    var heardOpened = 0
    var readerOpenings = 0
    var readerPosts = 0
    var seams = 0
    var rowTaps = 0
    var ringTaps = 0
    var ringTapsFullWatch = 0
    /// Session ends, by `MapUsageEnding`'s raw value.
    var ends: [String: Int] = [:]
    /// Openings with a previous one to compare with, their faces, and those
    /// already among the previous opening's.
    var openings = 0
    var openingFaces = 0
    var openingFacesSeen = 0

    func seconds(_ cause: MapUsageEvent.CameraCause) -> Double { cameraSeconds[cause.rawValue] ?? 0 }
    func ended(_ ending: MapUsageEnding) -> Int { ends[ending.rawValue] ?? 0 }

    static func + (lhs: MapUsageTally, rhs: MapUsageTally) -> MapUsageTally {
        var sum = lhs
        sum.add(rhs)
        return sum
    }

    mutating func add(_ other: MapUsageTally) {
        sessions += other.sessions
        sessionSeconds += other.sessionSeconds
        cameraSeconds.merge(other.cameraSeconds, uniquingKeysWith: +)
        cameraMoves.merge(other.cameraMoves, uniquingKeysWith: +)
        unrequestedTilts += other.unrequestedTilts
        unrequestedRotations += other.unrequestedRotations
        fights += other.fights
        steps += other.steps
        scrubs += other.scrubs
        shortScrubs += other.shortScrubs
        doubleTaps += other.doubleTaps
        undoneDoubleTaps += other.undoneDoubleTaps
        rebounds += other.rebounds
        edgeZoomGrabs += other.edgeZoomGrabs
        cancelledEdgeZooms += other.cancelledEdgeZooms
        heard += other.heard
        heardSeconds += other.heardSeconds
        heardOpened += other.heardOpened
        readerOpenings += other.readerOpenings
        readerPosts += other.readerPosts
        seams += other.seams
        rowTaps += other.rowTaps
        ringTaps += other.ringTaps
        ringTapsFullWatch += other.ringTapsFullWatch
        ends.merge(other.ends, uniquingKeysWith: +)
        openings += other.openings
        openingFaces += other.openingFaces
        openingFacesSeen += other.openingFacesSeen
    }
}

/// How a session ended (#2935): the viewer's last action before they left —
/// their last gesture, or the last reader or stories event. The heard post
/// flushed as the session ends is no action of theirs and never decides.
/// The first three are clean ends.
enum MapUsageEnding: String, Codable, Sendable, CaseIterable {
    /// After a post watched in full: the last one in front in a reader the
    /// map opened.
    case afterFullWatch
    /// At a seam (#2927): the map or a reader had just come to a new place.
    case atSeam
    /// At a person's last post (#2934): the row's stories, their ring emptied.
    case atPersonsLastPost
    /// Mid-flick: a step, a scrub, a rebound or a finger's move within
    /// `MapUsageFold.midFlickWindow` of the end.
    case midFlick
    /// None of these.
    case other

    var isClean: Bool { self == .afterFullWatch || self == .atSeam || self == .atPersonsLastPost }
}

/// The first day the map was used with the flag on (or off), and whether
/// the viewer came back the day after and seven days after (#2935).
struct MapUsageReturn: Codable, Equatable, Sendable {
    /// Days in the calendar's era.
    var firstDay: Int
    var day1 = false
    var day7 = false

    /// A session on `day`: the return it is, if any.
    mutating func session(on day: Int) {
        if day - firstDay == 1 { day1 = true }
        if day - firstDay == 7 { day7 = true }
    }

    /// Whether the viewer came back `days` (1 or 7) after the first day: nil
    /// while that day has not passed yet, `today` being the day now.
    func returned(after days: Int, today: Int) -> Bool? {
        let came = days == 1 ? day1 : day7
        if came { return true }
        return today > firstDay + days ? false : nil
    }
}

/// Folds the events into tallies (#2935): pure, the clock in the records.
/// What only a sequence can say lives here — a double tap undone, the ring
/// tap that ends in a full watch, how a session ended, the faces an opening
/// shares with the previous one, the returns.
struct MapUsageFold {
    /// A double tap is undone by a finger's move that rests no deeper than
    /// it started (`undoSlack` levels) within this.
    static let undoWindow: TimeInterval = 10
    static let undoSlack = 0.25
    /// A watch this long is a full one: neither the map's heard face nor the
    /// reader reports a clip's end (`MapSeenPosts`' note, BACKEND_GAPS §19).
    static let fullWatch: TimeInterval = 10
    /// A flick this close to the end: the session ended mid-flick.
    static let midFlickWindow: TimeInterval = 3
    /// An edge-zoom grab let go this soon was cancelled.
    static let edgeZoomCancel: TimeInterval = 0.3

    /// The viewer's last action, for the session's end: a gesture, or a
    /// reader, stories or seam event. A heard post is none (the map plays
    /// it; the one flushed at the end would always come last).
    enum Last: Equatable {
        case flick, fullWatch, seam, personsLastPost, watch
    }

    /// The previous opening's faces: kept across launches (`MapUsageArchive`).
    var previousOpening: [String]?
    /// The returns, by "on" / "off" (the flag).
    var returns: [String: MapUsageReturn] = [:]
    /// The current session's tally, live.
    private(set) var session = MapUsageTally()
    private(set) var sessionStart: Date?
    private var last: (kind: Last, at: Date)?
    private var pendingDoubleTaps: [(at: Date, zoom: Double)] = []
    private var ringTapOpen = false
    let calendar: Calendar

    init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    static func flagKey(_ mvp: Bool) -> String { mvp ? "on" : "off" }

    /// The current session, its seconds counted to `now`.
    func liveSession(now: Date) -> MapUsageTally {
        var tally = session
        if let sessionStart { tally.sessionSeconds += max(0, now.timeIntervalSince(sessionStart)) }
        return tally
    }

    /// Folds `record`; what it adds to its dimensions' tally.
    mutating func fold(_ record: MapUsageRecord) -> MapUsageTally {
        var delta = MapUsageTally()
        let now = record.at
        switch record.event {
        case .sessionStarted:
            if sessionStart != nil { delta.add(endSession(at: now)) }
            sessionStart = now
            session = MapUsageTally()
            last = nil
            pendingDoubleTaps = []
            ringTapOpen = false
            delta.sessions = 1
            noteReturn(mvp: record.dimensions.mvp, at: now)
            session.add(delta)
            return delta
        case .sessionEnded:
            return endSession(at: now)
        default:
            delta = count(record.event, at: now)
        }
        session.add(delta)
        return delta
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private mutating func count(_ event: MapUsageEvent, at now: Date) -> MapUsageTally {
        var delta = MapUsageTally()
        switch event {
        case .sessionStarted, .sessionEnded:
            break
        case .cameraMoved(let cause, let seconds, let zoom, let tilt, let rotation):
            delta.cameraSeconds[cause.rawValue] = seconds
            delta.cameraMoves[cause.rawValue] = 1
            delta.unrequestedTilts = tilt ? 1 : 0
            delta.unrequestedRotations = rotation ? 1 : 0
            if cause == .finger {
                delta.undoneDoubleTaps = undoDoubleTaps(restingAt: zoom, at: now)
                last = (.flick, now)
            }
        case .fight:
            delta.fights = 1
        case .doubleTapped(let zoom):
            delta.doubleTaps = 1
            pendingDoubleTaps.append((now, zoom))
        case .stepped:
            delta.steps = 1
            last = (.flick, now)
        case .scrubReleased(let short):
            delta.scrubs = 1
            delta.shortScrubs = short ? 1 : 0
            last = (.flick, now)
        case .rebounded:
            delta.rebounds = 1
            last = (.flick, now)
        case .edgeZoomGrabbed(let seconds):
            delta.edgeZoomGrabs = 1
            delta.cancelledEdgeZooms = seconds < Self.edgeZoomCancel ? 1 : 0
        case .heard(_, let seconds):
            delta.heard = 1
            delta.heardSeconds = seconds
        case .heardOpened:
            delta.heardOpened = 1
        case .readerClosed(let posts, let lastFull):
            delta.readerOpenings = 1
            delta.readerPosts = posts
            // The row's stories' end, if theirs, comes after (`storyEnded`).
            last = (lastFull ? .fullWatch : .watch, now)
        case .seamCrossed:
            delta.seams = 1
            last = (.seam, now)
        case .rowTapped(let ringed):
            delta.rowTaps = 1
            delta.ringTaps = ringed ? 1 : 0
            ringTapOpen = ringed
        case .storyEnded(let fullWatch):
            if ringTapOpen, fullWatch { delta.ringTapsFullWatch = 1 }
            ringTapOpen = false
            if fullWatch { last = (.personsLastPost, now) }
        case .opening(let faces):
            delta.add(openingCounted(faces))
        }
        return delta
    }

    /// The pending double taps a finger's move resting at `zoom` undoes.
    private mutating func undoDoubleTaps(restingAt zoom: Double, at now: Date) -> Int {
        pendingDoubleTaps.removeAll { now.timeIntervalSince($0.at) > Self.undoWindow }
        let before = pendingDoubleTaps.count
        pendingDoubleTaps.removeAll { zoom <= $0.zoom + Self.undoSlack }
        return before - pendingDoubleTaps.count
    }

    /// An opening's faces against the previous opening's.
    private mutating func openingCounted(_ faces: [String]) -> MapUsageTally {
        var delta = MapUsageTally()
        let now = Set(faces)
        guard !now.isEmpty else { return delta }
        defer { previousOpening = Array(now).sorted() }
        guard let previous = previousOpening.map(Set.init) else { return delta }
        delta.openings = 1
        delta.openingFaces = now.count
        delta.openingFacesSeen = now.intersection(previous).count
        return delta
    }

    private mutating func endSession(at now: Date) -> MapUsageTally {
        guard let start = sessionStart else { return MapUsageTally() }
        var delta = MapUsageTally()
        delta.sessionSeconds = max(0, now.timeIntervalSince(start))
        delta.ends[Self.ending(last: last.map { ($0.kind, now.timeIntervalSince($0.at)) }).rawValue] = 1
        session.add(delta)
        sessionStart = nil
        return delta
    }

    /// How a session ended, from the viewer's last action and how long
    /// before the end it came. Pure.
    static func ending(last: (kind: Last, ago: TimeInterval)?) -> MapUsageEnding {
        guard let last else { return .other }
        switch last.kind {
        case .flick: return last.ago <= midFlickWindow ? .midFlick : .other
        case .fullWatch: return .afterFullWatch
        case .seam: return .atSeam
        case .personsLastPost: return .atPersonsLastPost
        case .watch: return .other
        }
    }

    /// `date`'s day, as the returns count them.
    func day(of date: Date) -> Int { calendar.ordinality(of: .day, in: .era, for: date) ?? 0 }

    private mutating func noteReturn(mvp: Bool, at now: Date) {
        let day = day(of: now)
        let key = Self.flagKey(mvp)
        guard var entry = returns[key] else {
            returns[key] = MapUsageReturn(firstDay: day)
            return
        }
        entry.session(on: day)
        returns[key] = entry
    }
}
