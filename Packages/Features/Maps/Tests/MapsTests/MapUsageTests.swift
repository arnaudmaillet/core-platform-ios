import CoreStorage
import Foundation
import Testing
import TestSupport
@testable import Maps

/// A clock the usage tests move.
private final class Clock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

/// The consent the recorder reads, switchable between sessions.
private final class ConsentSwitch: @unchecked Sendable {
    var given: Bool
    init(_ given: Bool) { self.given = given }
}

/// The map's usage measure (#2935): the consent decides, 13–17 only in
/// counts, the review's numbers, every dimension adding up.
@MainActor
struct MapUsageTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let adult = MapUsageDimensions(teen: false, dark: false, appVersion: "1.0")
    static let teen = MapUsageDimensions(teen: true, dark: true, appVersion: "1.0")

    static func calendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    private func makeRecorder(
        consent: ConsentSwitch, clock: Clock, defaults: UserDefaults,
        writer: DispatchQueue = DispatchQueue(label: "MapUsageTests")
    ) -> MapUsageRecorder {
        MapUsageRecorder(
            consent: { consent.given }, defaults: defaults, scope: StorageScope(), now: { clock.now },
            calendar: Self.calendar(), writer: writer
        )
    }

    func freshDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "MapUsageTests-\(UUID().uuidString)"))
    }

    /// A session start, and the consent read.
    func startSession(_ recorder: MapUsageRecorder, _ dimensions: MapUsageDimensions = adult) async {
        recorder.record(.sessionStarted, dimensions: dimensions)
        _ = await settle { recorder.consentState != .unknown }
    }

    // MARK: - Consent

    @Test func withTheConsentOffNothingIsKept() async throws {
        let defaults = try freshDefaults()
        let recorder = makeRecorder(consent: ConsentSwitch(false), clock: Clock(), defaults: defaults)
        await startSession(recorder)
        recorder.record(.doubleTapped(zoom: 14), dimensions: Self.adult)
        recorder.record(.heard(post: "post-1", seconds: 12), dimensions: Self.adult)
        recorder.record(.sessionEnded, dimensions: Self.adult)
        #expect(recorder.consentState == .refused)
        #expect(recorder.archive == MapUsageArchive())
        #expect(defaults.dictionaryRepresentation().keys.allSatisfy { !$0.contains(MapUsageRecorder.baseKey) })
    }

    @Test func eventsWaitForTheConsentAndGoWhenItIsRefused() async throws {
        let defaults = try freshDefaults()
        let consent = ConsentSwitch(true)
        let recorder = makeRecorder(consent: consent, clock: Clock(), defaults: defaults)
        await startSession(recorder)
        recorder.record(.doubleTapped(zoom: 14), dimensions: Self.adult)
        recorder.record(.sessionEnded, dimensions: Self.adult)
        #expect(recorder.numbers.tally.doubleTaps == 1)
        // Withdrawn in Settings: the next session finds it off, and what was
        // kept goes too.
        consent.given = false
        await startSession(recorder)
        #expect(recorder.consentState == .refused)
        #expect(recorder.archive == MapUsageArchive())
        #expect(defaults.dictionaryRepresentation().keys.allSatisfy { !$0.contains(MapUsageRecorder.baseKey) })
    }

    @Test func withTheConsentOnTheEventsAreKeptWithTheirDimensions() async throws {
        let defaults = try freshDefaults()
        let recorder = makeRecorder(consent: ConsentSwitch(true), clock: Clock(), defaults: defaults)
        await startSession(recorder)
        recorder.record(.heard(post: "post-1", seconds: 4), dimensions: Self.adult)
        recorder.record(.sessionEnded, dimensions: Self.adult)
        #expect(recorder.archive.log.map(\.event) == [
            .sessionStarted, .heard(post: "post-1", seconds: 4), .sessionEnded,
        ])
        #expect(recorder.archive.log.allSatisfy { $0.dimensions == Self.adult })
        // Written at the session's end, read back by the next recorder.
        let again = makeRecorder(consent: ConsentSwitch(true), clock: Clock(), defaults: defaults)
        await startSession(again)
        #expect(again.archive.log.count == 4)
    }

    /// The archive is written during a session without the map waiting for
    /// it (#3128): its queue held, the events are taken all the same.
    @Test func aWriteDuringASessionNeverHoldsTheMap() async throws {
        let defaults = try freshDefaults()
        let writer = DispatchQueue(label: "MapUsageTests.held")
        let recorder = makeRecorder(consent: ConsentSwitch(true), clock: Clock(), defaults: defaults, writer: writer)
        await startSession(recorder)
        writer.suspend()
        for _ in 0..<(2 * MapUsageRecorder.saveEvery) {
            recorder.record(.doubleTapped(zoom: 14), dimensions: Self.adult)
        }
        #expect(recorder.numbers.tally.doubleTaps == 2 * MapUsageRecorder.saveEvery)
        let kept = { defaults.dictionaryRepresentation().keys.contains { $0.contains(MapUsageRecorder.baseKey) } }
        #expect(!kept())
        writer.resume()
        #expect(await settle { kept() })
    }

    // MARK: - 13–17

    @Test func aTeensEventsAreOnlyCounted() async throws {
        let defaults = try freshDefaults()
        let clock = Clock()
        let recorder = makeRecorder(consent: ConsentSwitch(true), clock: clock, defaults: defaults)
        await startSession(recorder, Self.teen)
        recorder.record(.opening(faces: ["post-7", "post-8"]), dimensions: Self.teen)
        recorder.record(.heard(post: "post-7", seconds: 12), dimensions: Self.teen)
        recorder.record(.heardOpened(post: "post-7"), dimensions: Self.teen)
        clock.advance(60)
        recorder.record(.sessionEnded, dimensions: Self.teen)
        #expect(recorder.archive.log.isEmpty)
        #expect(recorder.archive.previousOpening == nil)
        let tally = try #require(recorder.archive.tallies.first { $0.dimensions == Self.teen }?.tally)
        #expect(tally.heard == 1 && tally.heardOpened == 1 && tally.sessions == 1)
        let export = String(decoding: recorder.export(), as: UTF8.self)
        let kept = String(decoding: defaults.dictionaryRepresentation().values.compactMap { $0 as? Data }
            .reduce(Data(), +), as: UTF8.self)
        #expect(!export.contains("post-7") && !kept.contains("post-7"))
    }

    // MARK: - The dimensions

    /// One map since #2945: no flag dimension; the light and the build are
    /// kept apart, and every session's numbers add them all up.
    @Test func everyDimensionAddsUpToOneMap() async throws {
        let recorder = makeRecorder(consent: ConsentSwitch(true), clock: Clock(), defaults: try freshDefaults())
        await startSession(recorder)
        recorder.record(.doubleTapped(zoom: 14), dimensions: Self.adult)
        recorder.record(.doubleTapped(zoom: 14), dimensions: Self.adult)
        var dark = Self.adult
        dark.dark = true
        recorder.record(.doubleTapped(zoom: 14), dimensions: dark)
        recorder.record(.fight, dimensions: dark)
        #expect(recorder.numbers.tally.doubleTaps == 3)
        #expect(recorder.numbers.tally.fights == 1)
        #expect(recorder.archive.tallies.count == 2)
    }

    // MARK: - The fold

    /// A pan of the viewer's: a flick, as the session's end reads it.
    static let pan = MapUsageEvent.cameraMoved(
        cause: .finger, seconds: 1, zoom: 14, unrequestedTilt: false, unrequestedRotation: false
    )

    func record(_ event: MapUsageEvent, at seconds: TimeInterval, _ dimensions: MapUsageDimensions = adult)
        -> MapUsageRecord {
        MapUsageRecord(at: Self.start.addingTimeInterval(seconds), event: event, dimensions: dimensions)
    }

    static func finger(resting zoom: Double) -> MapUsageEvent {
        .cameraMoved(cause: .finger, seconds: 0.4, zoom: zoom, unrequestedTilt: false, unrequestedRotation: false)
    }

    @Test func aDoubleTapIsUndoneOnlyByAFingerBackWithinTenSeconds() {
        var fold = MapUsageFold(calendar: Self.calendar())
        let moves: [(TimeInterval, MapUsageEvent)] = [
            (0, .sessionStarted),
            (1, .doubleTapped(zoom: 12)),
            (1.3, Self.finger(resting: 13)),
            (5, Self.finger(resting: 12.1)),
            (20, .doubleTapped(zoom: 10)),
            (31, Self.finger(resting: 10)),
        ]
        var total = MapUsageTally()
        for (time, event) in moves { total.add(fold.fold(record(event, at: time))) }
        #expect(total.doubleTaps == 2)
        #expect(total.undoneDoubleTaps == 1)
    }

    @Test func aSessionEndsAsItsLastSignificantEventSays() {
        #expect(MapUsageFold.ending(last: (.flick, 1)) == .midFlick)
        #expect(MapUsageFold.ending(last: (.flick, 30)) == .other)
        #expect(MapUsageFold.ending(last: (.fullWatch, 30)) == .afterFullWatch)
        #expect(MapUsageFold.ending(last: (.seam, 2)) == .atSeam)
        #expect(MapUsageFold.ending(last: (.personsLastPost, 2)) == .atPersonsLastPost)
        #expect(MapUsageFold.ending(last: (.watch, 2)) == .other)
        #expect(MapUsageFold.ending(last: nil) == .other)

        var fold = MapUsageFold(calendar: Self.calendar())
        var total = MapUsageTally()
        for (time, event) in [
            (0, MapUsageEvent.sessionStarted), (5, .readerClosed(posts: 2, lastFull: true)),
            (10, .heard(post: "a", seconds: 4)), (11, .sessionEnded),
            (20, .sessionStarted), (21, Self.pan), (22, .sessionEnded),
            (30, .sessionStarted), (31, .rowTapped(ringed: true)), (40, .readerClosed(posts: 3, lastFull: false)),
            (40, .storyEnded(fullWatch: true)), (41, .sessionEnded),
        ] as [(TimeInterval, MapUsageEvent)] {
            total.add(fold.fold(record(event, at: time)))
        }
        #expect(total.ended(.afterFullWatch) == 1)
        #expect(total.ended(.midFlick) == 1)
        #expect(total.ended(.atPersonsLastPost) == 1)
        #expect(total.sessions == 3)
        #expect(total.sessionSeconds == 11 + 2 + 11)
        #expect(MapUsageNumbers(tally: total).cleanEnds.map { abs($0 - 2.0 / 3) < 0.001 } == true)
    }

    @Test func theHeardPostFlushedAtTheEndNeverDecidesHowTheSessionEnded() {
        var fold = MapUsageFold(calendar: Self.calendar())
        var total = MapUsageTally()
        // The screen flushes the heard post right before `sessionEnded`: a
        // long one no longer turns a flick's end into a full watch, nor a
        // person's last post (the pre-check's session) into one.
        for (time, event) in [
            (0, MapUsageEvent.sessionStarted), (20, Self.pan), (21, .heard(post: "a", seconds: 20)),
            (21, .sessionEnded),
            (30, .sessionStarted), (31, .rowTapped(ringed: true)), (40, .readerClosed(posts: 2, lastFull: false)),
            (40, .storyEnded(fullWatch: true)), (90, .heard(post: "b", seconds: 80)), (90, .sessionEnded),
            (100, .sessionStarted), (101, .heard(post: "c", seconds: 1)), (130, .heard(post: "d", seconds: 29)),
            (130, .sessionEnded),
        ] as [(TimeInterval, MapUsageEvent)] {
            total.add(fold.fold(record(event, at: time)))
        }
        #expect(total.ended(.midFlick) == 1)
        #expect(total.ended(.atPersonsLastPost) == 1)
        #expect(total.ended(.afterFullWatch) == 0)
        #expect(total.ended(.other) == 1)
        // Still heard and timed.
        #expect(total.heard == 4 && total.heardSeconds == 130)
    }

    @Test func aRingTapCountsAsAFullWatchOnlyWhenItsStoryEmptiedTheRing() {
        var fold = MapUsageFold(calendar: Self.calendar())
        var total = MapUsageTally()
        for event in [
            MapUsageEvent.sessionStarted,
            .rowTapped(ringed: true), .storyEnded(fullWatch: true),
            .rowTapped(ringed: true), .storyEnded(fullWatch: false),
            .rowTapped(ringed: false), .storyEnded(fullWatch: true),
        ] {
            total.add(fold.fold(record(event, at: 1)))
        }
        #expect(total.rowTaps == 3 && total.ringTaps == 2 && total.ringTapsFullWatch == 1)
        #expect(MapUsageNumbers(tally: total).ringFullWatch == 0.5)
    }

    @Test func anOpeningIsComparedWithThePreviousOne() {
        var fold = MapUsageFold(calendar: Self.calendar())
        var total = MapUsageTally()
        total.add(fold.fold(record(.opening(faces: ["a", "b", "c", "d", "e"]), at: 0)))
        // The first opening has nothing to compare with.
        #expect(total.openings == 0)
        total.add(fold.fold(record(.opening(faces: ["a", "f", "g", "h", "i"]), at: 60)))
        #expect(total.openings == 1 && total.openingFaces == 5 && total.openingFacesSeen == 1)
        #expect(MapUsageNumbers(tally: total).facesSeen == 0.2)
        #expect(MapUsageNumbers(tally: total).targets[3].met == false)
    }

    @Test func dayOneAndDaySevenReturnsAreCountedFromTheFirstDay() {
        var fold = MapUsageFold(calendar: Self.calendar())
        let day: TimeInterval = 24 * 3600
        _ = fold.fold(record(.sessionStarted, at: 0))
        _ = fold.fold(record(.sessionStarted, at: day))
        _ = fold.fold(record(.sessionStarted, at: 2 * day))
        let returns = fold.returns
        #expect(returns?.day1 == true && returns?.day7 == false)
        #expect(returns.flatMap { $0.returned(after: 7, today: $0.firstDay + 3) } == nil)
        #expect(returns.flatMap { $0.returned(after: 7, today: $0.firstDay + 8) } == false)
    }

    // MARK: - The heard clock

    @Test func aHeardPostIsTimedOnlyWhileTheMapShowsIt() {
        var clock = MapUsageHeardClock<String>()
        let first = clock.change(to: "a", at: 0)
        #expect(first == nil)
        // A reader (or the stories, a sheet) covers the map for 60 s: the
        // clock pauses, and resumes when the map shows again.
        clock.cover(true, at: 10)
        clock.cover(true, at: 30)
        clock.cover(false, at: 70)
        let ended = clock.change(to: "b", at: 75)
        #expect(ended?.post == "a" && ended?.seconds == 15)
        // A post that becomes heard while the map is covered starts at the
        // map's return.
        clock.cover(true, at: 80)
        let second = clock.change(to: "c", at: 81)
        #expect(second?.post == "b" && second?.seconds == 5)
        clock.cover(false, at: 90)
        #expect(clock.seconds(at: 94) == 4)
        // The same post again: nothing ends; none: the last one ends.
        let same = clock.change(to: "c", at: 95)
        #expect(same == nil)
        let last = clock.change(to: nil, at: 96)
        #expect(last?.post == "c" && last?.seconds == 6)
        #expect(clock.post == nil)
    }

    // MARK: - The numbers

    @Test func theReviewsNumbersAreReadFromTheCounts() {
        var tally = MapUsageTally()
        tally.sessions = 2
        tally.sessionSeconds = 120
        tally.cameraSeconds = ["finger": 30, "step": 20, "cut": 2, "app": 6]
        tally.heard = 10
        tally.heardOpened = 3
        tally.unrequestedTilts = 1
        let numbers = MapUsageNumbers(tally: tally)
        // Cuts and the app's moves only: a step's glide is the viewer's flick.
        #expect(numbers.notFingerPerMinute == 4)
        #expect(numbers.heardPerMinute == 5)
        #expect(numbers.heardOpenRate == 0.3)
        #expect(numbers.unrequestedTurns == 1)
        #expect(numbers.targets.map(\.met) == [false, false, nil, nil, nil])
        tally.cameraSeconds = ["finger": 30, "step": 40, "app": 6]
        tally.unrequestedTilts = 0
        #expect(MapUsageNumbers(tally: tally).targets.map(\.met) == [true, true, nil, nil, nil])
    }

    // MARK: - The camera

    @Test func aCameraMoveIsTimedByItsCauseAndATakeOverClosesIt() {
        var watch = MapUsageCameraWatch()
        let flat = MapUsageCameraWatch.Camera(pitch: 0, bearing: 0, zoom: 12)
        #expect(watch.began(.app, at: 10, camera: flat) == nil)
        // A finger lands during the app's move: a fight, and the finger's
        // segment takes over.
        #expect(watch.isFight(at: 10.4))
        let closed = watch.began(.finger, at: 10.5, camera: flat)
        #expect(closed == .cameraMoved(
            cause: .app, seconds: 0.5, zoom: 12, unrequestedTilt: false, unrequestedRotation: false
        ))
        let rested = watch.rested(at: 12, camera: MapUsageCameraWatch.Camera(pitch: 0, bearing: 0, zoom: 14),
                                  tilting: MapUsageCameraWatch.Tilting())
        #expect(rested == .cameraMoved(
            cause: .finger, seconds: 1.5, zoom: 14, unrequestedTilt: false, unrequestedRotation: false
        ))
        // Within a second of the app's move, still a fight; later, none.
        #expect(watch.isFight(at: 11.4))
        #expect(!watch.isFight(at: 11.6))
    }

    @Test func aTiltOrTurnTheViewerDidNotAskForIsCounted() {
        var watch = MapUsageCameraWatch()
        let flat = MapUsageCameraWatch.Camera(pitch: 0, bearing: 0, zoom: 12)
        let tilted = MapUsageCameraWatch.Camera(pitch: 30, bearing: 350, zoom: 15)
        let fingers = MapUsageCameraWatch.Tilting(byFingers: true)
        // The app's move tilted and turned the map.
        _ = watch.began(.app, at: 0, camera: flat)
        #expect(watch.rested(at: 1, camera: tilted, tilting: fingers) == .cameraMoved(
            cause: .app, seconds: 1, zoom: 15, unrequestedTilt: true, unrequestedRotation: true
        ))
        // A pinch that tilts where two fingers can't, the zoom tilt off: a
        // tilt not asked for; its turn is the hand's.
        _ = watch.began(.finger, at: 2, camera: flat)
        #expect(watch.rested(at: 3, camera: tilted, tilting: MapUsageCameraWatch.Tilting()) == .cameraMoved(
            cause: .finger, seconds: 1, zoom: 15, unrequestedTilt: true, unrequestedRotation: false
        ))
        // Two fingers tilting where they may: asked for.
        _ = watch.began(.finger, at: 4, camera: flat)
        #expect(watch.rested(at: 5, camera: tilted, tilting: fingers) == .cameraMoved(
            cause: .finger, seconds: 1, zoom: 15, unrequestedTilt: false, unrequestedRotation: false
        ))
        #expect(MapUsageCameraWatch.headingChange(from: 355, to: 5) == 10)
    }

    @Test func aTiltTheZoomTiltExplainsIsTheViewersOwn() {
        var watch = MapUsageCameraWatch()
        let zoomTilt = MapUsageCameraWatch.Tilting(followsZoom: true)
        func onCurve(_ zoom: Double) -> MapUsageCameraWatch.Camera {
            MapUsageCameraWatch.Camera(pitch: MapZoomTilt.pitch(atZoom: zoom), bearing: 0, zoom: zoom)
        }
        // A pinch, a cut and the app's move that change the zoom: the pitch
        // follows the curve (Mapbox reads 45° back a hundredth off).
        var street = onCurve(17)
        street.pitch -= 0.008
        let moves: [(MapUsageEvent.CameraCause, MapUsageCameraWatch.Camera)] = [
            (.finger, onCurve(15)), (.cut, onCurve(12)), (.app, street),
        ]
        for (cause, to) in moves {
            _ = watch.began(cause, at: 0, camera: onCurve(14))
            #expect(watch.rested(at: 1, camera: to, tilting: zoomTilt) == .cameraMoved(
                cause: cause, seconds: 1, zoom: to.zoom, unrequestedTilt: false, unrequestedRotation: false
            ))
        }
        // A pitch off the curve for the new zoom: not the zoom's.
        var off = onCurve(15)
        off.pitch += 10
        _ = watch.began(.app, at: 2, camera: onCurve(14))
        #expect(watch.rested(at: 3, camera: off, tilting: zoomTilt) == .cameraMoved(
            cause: .app, seconds: 1, zoom: 15, unrequestedTilt: true, unrequestedRotation: false
        ))
        // The same pitch change with the zoom tilt off: not asked for.
        _ = watch.began(.app, at: 4, camera: onCurve(14))
        #expect(watch.rested(at: 5, camera: onCurve(15), tilting: MapUsageCameraWatch.Tilting()) == .cameraMoved(
            cause: .app, seconds: 1, zoom: 15, unrequestedTilt: true, unrequestedRotation: false
        ))
    }

    @Test func theCalmCamerasDipIsACut() {
        // A far reach or a far automatic move: the dip, counted as a cut —
        // the caller's step or app cause gives way to it.
        let far = MapCalmCamera.shape(screens: 20, fromZoom: 12, toZoom: 8, asked: 1.2, reducesMotion: false)
        #expect(far == .dip)
        #expect(MapCalmCamera.usageCause(of: far) == .cut)
        #expect(MapCalmCamera.usageCause(of: .pan(duration: 0.3)) == nil)
        #expect(MapCalmCamera.usageCause(of: .arc(duration: 0.9, outZoom: 10)) == nil)
        // A cut is the app's move: a touch on it fights it.
        var watch = MapUsageCameraWatch()
        let camera = MapUsageCameraWatch.Camera(pitch: 0, bearing: 0, zoom: 8)
        _ = watch.began(.cut, at: 0, camera: camera)
        #expect(watch.isFight(at: 0.2))
        #expect(watch.rested(at: 0.4, camera: camera, tilting: MapUsageCameraWatch.Tilting()) == .cameraMoved(
            cause: .cut, seconds: 0.4, zoom: 8, unrequestedTilt: false, unrequestedRotation: false
        ))
    }

    // MARK: - Release

    @Test func theOffRecorderKeepsNothingAndThisBuildRecords() {
        MapUsageOff().record(.sessionStarted, dimensions: Self.adult)
        // Tests build Debug: Release compiles the recorder to record nothing.
        #expect(MapUsageRecorder.recordsInThisBuild)
    }
}
