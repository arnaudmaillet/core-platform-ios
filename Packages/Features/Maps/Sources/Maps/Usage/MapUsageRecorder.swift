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
    var returns: MapUsageReturn?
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

    /// Every tally, whatever its dimensions.
    var tally: MapUsageTally {
        tallies.reduce(MapUsageTally()) { $0 + $1.tally }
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
    /// Where the archive is encoded and written (#3128): thousands of records
    /// every `saveEvery` events, which the map's frames waited for. Serial, so
    /// an older write never lands over a newer one.
    private let writer: DispatchQueue
    /// Told after every event kept (the debug panel).
    var onChange: (() -> Void)?

    public init(
        consent: @escaping @Sendable () async -> Bool, defaults: UserDefaults, scope: StorageScope,
        now: @escaping @Sendable () -> Date, calendar: Calendar,
        writer: DispatchQueue = DispatchQueue(label: "maps.usage", qos: .utility)
    ) {
        self.consent = consent
        self.writer = writer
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
        if record.event == .sessionEnded {
            saveNow()
        } else if unsaved >= Self.saveEvery {
            save()
        }
        onChange?()
    }

    /// The account's archive, read once per account.
    private func loadIfNeeded() {
        let key = key
        guard key != loadedKey else { return }
        if loadedKey != nil { saveNow() }
        loadedKey = key
        archive = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(MapUsageArchive.self, from: $0) }
            ?? MapUsageArchive()
        fold = MapUsageFold(calendar: calendar)
        fold.returns = archive.returns
        fold.previousOpening = archive.previousOpening
    }

    private func save() {
        guard let loadedKey else { return }
        unsaved = 0
        let write = Write(archive: archive, defaults: defaults, key: loadedKey)
        writer.async { write.run() }
    }

    /// Written when it returns: the app may be on its way out.
    private func saveNow() {
        save()
        writer.sync {}
    }

    /// One write of the archive as it was; `UserDefaults` is thread-safe.
    private struct Write: @unchecked Sendable {
        let archive: MapUsageArchive
        let defaults: UserDefaults
        let key: String

        func run() {
            guard let data = try? JSONEncoder().encode(archive) else { return }
            defaults.set(data, forKey: key)
        }
    }

    /// Nothing kept: the consent was refused.
    private func erase() {
        // A write still waiting would put it back.
        writer.sync {}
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

    /// Everything kept.
    var numbers: MapUsageNumbers { MapUsageNumbers(tally: archive.tally) }

    /// Whether the viewer came back `days` after their first day; nil while
    /// it can still come.
    func returned(after days: Int) -> Bool? {
        archive.returns?.returned(after: days, today: fold.day(of: now()))
    }

    /// The export (#2935's panel): every session's numbers, the current
    /// one's, the returns, the tallies by dimensions, the adults' events.
    func export() -> Data {
        struct Export: Encodable {
            let exportedAt: Date
            let consent: String
            let currentSession: [MapUsageNumbers.Line]
            let allSessions: [MapUsageNumbers.Line]
            let returns: [String: String]
            let tallies: [MapUsageArchive.Entry]
            let events: [MapUsageRecord]
        }
        let returns = ["day1": Self.word(returned(after: 1)), "day7": Self.word(returned(after: 7))]
        let export = Export(
            exportedAt: now(), consent: "\(consentState)", currentSession: currentSession.lines,
            allSessions: numbers.lines, returns: returns, tallies: archive.tallies, events: archive.log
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
