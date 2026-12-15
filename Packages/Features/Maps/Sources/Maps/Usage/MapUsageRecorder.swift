import CoreStorage
import Foundation

/// What the map's usage keeps on the device (#2935), one per account
/// (`StorageScope`): the tallies by dimensions, the returns, the previous
/// opening's faces, and — for adults only — the events themselves, the
/// newest `logCapacity`.
struct MapUsageArchive: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var dimensions: MapUsageDimensions
        var tally: MapUsageTally
    }

    static let logCapacity = 3000

    var tallies: [Entry] = []
    var returns: [String: MapUsageReturn] = [:]
    /// The fold's working state, not an event: what the next opening is
    /// compared with (`MapUsageFold.previousOpening`), an adult's only.
    var previousOpening: [String]?
    var log: [MapUsageRecord] = []

    mutating func add(_ delta: MapUsageTally, for dimensions: MapUsageDimensions) {
        guard delta != MapUsageTally() else { return }
        if let index = tallies.firstIndex(where: { $0.dimensions == dimensions }) {
            tallies[index].tally.add(delta)
        } else {
            tallies.append(Entry(dimensions: dimensions, tally: delta))
        }
    }

    /// Every tally with the flag on (or off), whatever the other dimensions.
    func tally(mvp: Bool) -> MapUsageTally {
        tallies.filter { $0.dimensions.mvp == mvp }.reduce(MapUsageTally()) { $0 + $1.tally }
    }
}

/// The map's usage on the device (#2935): consent first, then the fold.
///
/// - **The analytics consent decides** (#395's, Settings → Consents): read
///   at every session's start; until it is known the events wait in memory.
///   Refused, nothing is kept — the waiting events go, and so does
///   everything kept before.
/// - **13–17: aggregates only** (#2933's rule): their events add to the
///   tallies and are never kept as events, nor with a post id.
/// - **Debug builds only**, until the backend's need lands
///   (arnaudmaillet/core-platform-backend#1008): in Release the composition
///   root hands the map `MapUsageOff`, and this records nothing anyway.
@MainActor
public final class MapUsageRecorder: MapUsageRecording {
    public enum Consent: Equatable, Sendable { case unknown, given, refused }

    static let baseKey = "maps.usage"
    /// The most events waiting for the consent.
    static let heldCapacity = 500
    /// Events between two writes; a session's end always writes.
    static let saveEvery = 20

    /// Whether this build records at all.
    static var recordsInThisBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    private let consent: @Sendable () async -> Bool
    private let defaults: UserDefaults
    private let scope: StorageScope
    private let now: @Sendable () -> Date
    private let calendar: Calendar
    public private(set) var consentState: Consent = .unknown
    private var consentAsk = 0
    private var held: [MapUsageRecord] = []
    private(set) var archive = MapUsageArchive()
    private var fold: MapUsageFold
    private var loadedKey: String?
    private var unsaved = 0
    /// Told after every event kept (the debug panel).
    var onChange: (() -> Void)?

    public init(
        consent: @escaping @Sendable () async -> Bool, defaults: UserDefaults, scope: StorageScope,
        now: @escaping @Sendable () -> Date, calendar: Calendar
    ) {
        self.consent = consent
        self.defaults = defaults
        self.scope = scope
        self.now = now
        self.calendar = calendar
        fold = MapUsageFold(calendar: calendar)
    }

    private var key: String { scope.accountKey(Self.baseKey) }

    public func record(_ event: MapUsageEvent, dimensions: MapUsageDimensions) {
        guard Self.recordsInThisBuild else { return }
        let record = MapUsageRecord(at: now(), event: event, dimensions: dimensions)
        if event == .sessionStarted {
            // The consent is read again: it may have changed in Settings.
            // Until it is known, the session's events wait.
            consentState = .unknown
            hold(record)
            Task { await refreshConsent() }
            return
        }
        switch consentState {
        case .given: keep(record)
        case .refused: return
        case .unknown: hold(record)
        }
    }

    /// Reads the consent; what waited is kept or dropped.
    func refreshConsent() async {
        consentAsk += 1
        let ask = consentAsk
        consentState = .unknown
        let given = await consent()
        guard ask == consentAsk else { return }
        consentState = given ? .given : .refused
        let waiting = held
        held = []
        if given {
            waiting.forEach(keep)
        } else {
            erase()
        }
        onChange?()
    }

    private func hold(_ record: MapUsageRecord) {
        held.append(record)
        if held.count > Self.heldCapacity { held.removeFirst(held.count - Self.heldCapacity) }
    }

    private func keep(_ record: MapUsageRecord) {
        loadIfNeeded()
        let delta = fold.fold(record)
        archive.add(delta, for: record.dimensions)
        archive.returns = fold.returns
        // A 13–17 account's faces stay in memory: nothing of theirs is kept
        // but counts.
        archive.previousOpening = record.dimensions.teen ? nil : fold.previousOpening
        if !record.dimensions.teen {
            archive.log.append(record)
            if archive.log.count > MapUsageArchive.logCapacity {
                archive.log.removeFirst(archive.log.count - MapUsageArchive.logCapacity)
            }
        }
        unsaved += 1
        if record.event == .sessionEnded || unsaved >= Self.saveEvery { save() }
        onChange?()
    }

    /// The account's archive, read once per account.
    private func loadIfNeeded() {
        let key = key
        guard key != loadedKey else { return }
        if loadedKey != nil { save() }
        loadedKey = key
        archive = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(MapUsageArchive.self, from: $0) }
            ?? MapUsageArchive()
        fold = MapUsageFold(calendar: calendar)
        fold.returns = archive.returns
        fold.previousOpening = archive.previousOpening
    }

    private func save() {
        guard let loadedKey, let data = try? JSONEncoder().encode(archive) else { return }
        defaults.set(data, forKey: loadedKey)
        unsaved = 0
    }

    /// Nothing kept: the consent was refused.
    private func erase() {
        defaults.removeObject(forKey: key)
        if let loadedKey { defaults.removeObject(forKey: loadedKey) }
        loadedKey = nil
        archive = MapUsageArchive()
        fold = MapUsageFold(calendar: calendar)
        unsaved = 0
    }

    // MARK: - Reading

    /// The session under way, its seconds to now.
    var currentSession: MapUsageNumbers { MapUsageNumbers(tally: fold.liveSession(now: now())) }

    /// Everything kept with the flag on (or off).
    func numbers(mvp: Bool) -> MapUsageNumbers { MapUsageNumbers(tally: archive.tally(mvp: mvp)) }

    /// Whether the viewer came back `days` after their first day with the
    /// flag on (or off); nil while it can still come.
    func returned(mvp: Bool, after days: Int) -> Bool? {
        archive.returns[MapUsageFold.flagKey(mvp)]?.returned(after: days, today: fold.day(of: now()))
    }

    /// The export (#2935's panel): the numbers by flag, the session's, the
    /// returns, the tallies by dimensions, the adults' events.
    func export() -> Data {
        struct Export: Encodable {
            let exportedAt: Date
            let consent: String
            let currentSession: [MapUsageNumbers.Line]
            let flagOn: [MapUsageNumbers.Line]
            let flagOff: [MapUsageNumbers.Line]
            let returns: [String: [String: String]]
            let tallies: [MapUsageArchive.Entry]
            let events: [MapUsageRecord]
        }
        let returns = Dictionary(uniqueKeysWithValues: [true, false].map { mvp in
            (MapUsageFold.flagKey(mvp), [
                "day1": Self.word(returned(mvp: mvp, after: 1)), "day7": Self.word(returned(mvp: mvp, after: 7)),
            ])
        })
        let export = Export(
            exportedAt: now(), consent: "\(consentState)", currentSession: currentSession.lines,
            flagOn: numbers(mvp: true).lines, flagOff: numbers(mvp: false).lines, returns: returns,
            tallies: archive.tallies, events: archive.log
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(export)) ?? Data()
    }

    static func word(_ returned: Bool?) -> String {
        returned.map { $0 ? "yes" : "no" } ?? "not yet"
    }
}
