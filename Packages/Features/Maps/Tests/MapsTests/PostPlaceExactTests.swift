import CoreLocation
import CoreModels
import CoreStorage
import Foundation
import MapsInterface
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps

/// "Exact place" while the device looks for it (#3104, the owner's recording
/// of 2026-12-24: about ten seconds with a line of small print): its row wears
/// the loader at once, any other tap drops the search, and the first good
/// position is taken.
@MainActor
struct PostPlaceExactTests {
    /// A device that answers when it is told to.
    private final class SlowDevice: PostPlaceLocating {
        var permission = LocationPermission.allowed
        var place: PostPlace? = PostPlaceExactTests.here
        var onChange: (() -> Void)?
        private(set) var asked = 0
        private var waiting: [CheckedContinuation<PostPlace?, Never>] = []

        func requestPermission() {}
        func exactPlace() async -> PostPlace? {
            asked += 1
            return await withCheckedContinuation { waiting.append($0) }
        }

        func answer(_ place: PostPlace?) {
            let all = waiting
            waiting = []
            all.forEach { $0.resume(returning: place) }
        }
    }

    private struct NoNames: MapAreaNaming {
        func area(at coordinate: CLLocationCoordinate2D) async -> MapArea? { nil }
    }

    nonisolated private static let here = PostPlace(latitude: 48.85, longitude: 2.37, origin: .device)
    nonisolated private static let exact = PostPlace(latitude: 48.8349, longitude: 2.3814, origin: .device)

    private func makeChooser(_ device: SlowDevice) throws -> PostPlaceChooser {
        let suite = try #require(UserDefaults(suiteName: "post-place-exact-\(UUID().uuidString)"))
        let rules = PostPlaceRules(isMinor: false, isCityLevel: false, isGhost: false, serverKeepsLevels: true)
        return PostPlaceChooser(
            subject: PostPlaceSubject(picture: { nil }, mediaPlace: { nil }),
            choice: nil,
            dependencies: .init(
                rules: { rules }, firstRules: rules,
                areas: PostPlaceAreas(cities: []) { CountryAtlas.shared.postArea(latitude: $0, longitude: $1) },
                locator: device, namer: NoNames(),
                defaults: PostPlaceDefaultStore(defaults: suite, scope: StorageScope()),
                preview: PostPlacePreviewSource(
                    makeCanvas: { FakeMapCanvas() }, hasTiles: false, pins: { _ in [] },
                    imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
                ),
                viewerEvents: ViewerEvents(),
                makeLocationSharing: { UIViewController() }, openAppSettings: {}
            )
        )
    }

    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<2_000 where !condition() {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(2))
        }
        return condition()
    }

    // MARK: - The row

    @Test func theLoaderStandsOnTheRowUntilThePlaceIsFound() async throws {
        let device = SlowDevice()
        let chooser = try makeChooser(device)
        let sheet = PostPlaceSheetViewController(chooser: chooser, explains: false)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = sheet
        window.isHidden = false
        defer { window.isHidden = true }
        #expect(sheet.debugMarks.checked == [.neighbourhood] && sheet.debugMarks.busy.isEmpty)

        sheet.debugTap(.precise)
        #expect(await settle { device.asked == 1 })
        #expect(sheet.debugMarks.busy == [.precise] && sheet.debugMarks.checked.isEmpty, "one mark, where the author tapped")
        #expect(chooser.choice.level == .neighbourhood, "nothing exact goes out before it is known")

        device.answer(Self.exact)
        #expect(await settle { chooser.choice.level == .precise })
        #expect(await settle { sheet.debugMarks.checked == [.precise] && sheet.debugMarks.busy.isEmpty })
    }

    /// The level it had is a choice too: the search used to win over it.
    @Test func theFormerLevelTappedMeanwhileWins() async throws {
        let device = SlowDevice()
        let chooser = try makeChooser(device)
        let sheet = PostPlaceSheetViewController(chooser: chooser, explains: false)
        sheet.loadViewIfNeeded()
        sheet.debugTap(.precise)
        #expect(await settle { device.asked == 1 })
        sheet.debugTap(.neighbourhood)
        #expect(await settle { !chooser.isFindingExactPlace })
        device.answer(Self.exact)
        try await Task.sleep(for: .milliseconds(50))
        #expect(chooser.choice.level == .neighbourhood && chooser.choice.place == Self.here)
    }

    @Test func aPostSentMeanwhileKeepsWhatItWasSentWith() async throws {
        let device = SlowDevice()
        let chooser = try makeChooser(device)
        let search = Task { await chooser.choose(.precise) }
        #expect(await settle { device.asked == 1 })
        let sent = chooser.choiceToPublish()
        device.answer(Self.exact)
        await search.value
        #expect(chooser.choice == sent && sent.level == .neighbourhood)
    }

    @Test func aPlaceTouchedMeanwhileIsTheExactOne() async throws {
        let device = SlowDevice()
        let chooser = try makeChooser(device)
        let search = Task { await chooser.choose(.precise) }
        #expect(await settle { device.asked == 1 })
        chooser.pick(latitude: 48.86, longitude: 2.34)
        device.answer(Self.exact)
        await search.value
        #expect(chooser.choice.level == .precise)
        #expect(chooser.choice.place?.latitude == 48.86 && chooser.choice.place?.origin == .picked)
    }

    @Test func aPlaceNotFoundLeavesTheLevelAndSaysWhatToDo() async throws {
        let device = SlowDevice()
        let chooser = try makeChooser(device)
        let search = Task { await chooser.choose(.precise) }
        #expect(await settle { device.asked == 1 })
        device.answer(nil)
        await search.value
        #expect(!chooser.isFindingExactPlace && chooser.awaitsExactPlace)
        #expect(chooser.choice.level == .neighbourhood)
    }

    // MARK: - Which position is taken

    private func position(within metres: CLLocationAccuracy, secondsAgo: TimeInterval = 0) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 48.8349, longitude: 2.3814), altitude: 0,
            horizontalAccuracy: metres, verticalAccuracy: -1, timestamp: .now.addingTimeInterval(-secondsAgo)
        )
    }

    @Test func aGoodPositionIsTakenAtOnce() {
        var rule = ExactPositionRule()
        #expect(rule.take(position(within: 1_500), elapsed: 0.2) == nil)
        #expect(rule.take(position(within: 12), elapsed: 0.4)?.horizontalAccuracy == 12)
    }

    @Test func aFairOneIsTakenOncePatienceRunsOut() {
        var rule = ExactPositionRule()
        #expect(rule.take(position(within: 65), elapsed: 0.5) == nil)
        #expect(rule.take(nil, elapsed: ExactPositionRule.patience)?.horizontalAccuracy == 65)
    }

    @Test func aWideOrOldOrInvalidOneIsNeverTaken() {
        var rule = ExactPositionRule()
        #expect(rule.take(position(within: 2_000), elapsed: 9) == nil, "a district is not a place")
        #expect(rule.take(position(within: 5, secondsAgo: 300), elapsed: 9) == nil, "where the author was")
        #expect(rule.take(position(within: -1), elapsed: 9) == nil)
    }
}
