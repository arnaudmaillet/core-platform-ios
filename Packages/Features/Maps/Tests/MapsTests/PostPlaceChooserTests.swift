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

/// The "On the map" row and its sheet (#3102): what they say, what the
/// author may choose, where the place comes from, and what the preview's map
/// is given.
@MainActor
struct PostPlaceChooserTests {
    // MARK: - Stand-ins

    private final class Device: PostPlaceLocating {
        var permission = LocationPermission.allowed
        var place: PostPlace?
        var exact: PostPlace?
        var onChange: (() -> Void)?
        private(set) var asked = 0
        private(set) var askedExact = 0

        func requestPermission() { asked += 1 }
        func exactPlace() async -> PostPlace? {
            askedExact += 1
            return exact
        }
    }

    private actor Namer: MapAreaNaming {
        private(set) var asked: [CLLocationCoordinate2D] = []
        private let area: MapArea?
        init(_ area: MapArea?) { self.area = area }

        func area(at coordinate: CLLocationCoordinate2D) async -> MapArea? {
            asked.append(coordinate)
            return area
        }
    }

    @MainActor
    private final class Rig {
        let device = Device()
        let namer: Namer
        let canvas = FakeMapCanvas()
        let defaults: PostPlaceDefaultStore
        var rules: PostPlaceRules
        var pins: [MapPin] = []
        var viewports: [MapViewport] = []
        var mediaPlace: PostPlace?
        let viewerEvents = ViewerEvents()

        init(area: MapArea?, rules: PostPlaceRules) throws {
            namer = Namer(area)
            self.rules = rules
            let suite = try #require(UserDefaults(suiteName: "post-place-chooser-\(UUID().uuidString)"))
            defaults = PostPlaceDefaultStore(defaults: suite, scope: StorageScope())
        }

        func chooser(startingAt choice: PostPlaceChoice? = nil) -> PostPlaceChooser {
            PostPlaceChooser(
                subject: PostPlaceSubject(picture: { nil }, mediaPlace: { [weak self] in self?.mediaPlace }),
                choice: choice,
                dependencies: .init(
                    rules: { [weak self] in self?.rules }, firstRules: rules,
                    areas: PostPlaceChooserTests.areas, locator: device,
                    namer: namer, defaults: defaults,
                    preview: PostPlacePreviewSource(
                        makeCanvas: { [canvas] in canvas }, hasTiles: false,
                        pins: { [weak self] viewport in
                            self?.viewports.append(viewport)
                            return self?.pins ?? []
                        },
                        imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
                    ),
                    viewerEvents: viewerEvents,
                    makeLocationSharing: { UIViewController() }, openAppSettings: {}
                )
            )
        }
    }

    nonisolated private static let paris = PostPlaceArea(
        id: "city:paris", kind: .city, name: "Paris", countryCode: "FR", latitude: 48.8566, longitude: 2.3522
    )
    nonisolated fileprivate static let areas = PostPlaceAreas(cities: [paris]) {
        CountryAtlas.shared.postArea(latitude: $0, longitude: $1)
    }
    private static let gate = PostPlace(name: "Skatepark de Bercy", latitude: 48.8349, longitude: 2.3814)
    private static let open = PostPlaceRules(isMinor: false, isCityLevel: false, isGhost: false, serverKeepsLevels: true)

    private func makeRig(
        area: MapArea? = MapArea(neighbourhood: "Bercy", city: "Paris"), rules: PostPlaceRules = open
    ) throws -> Rig { try Rig(area: area, rules: rules) }

    private func settle(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<2_000 {
            if await condition() { return true }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(2))
        }
        return await condition()
    }

    // MARK: - What the row says

    @Test func theRowSaysTheResultAtEachLevel() async throws {
        let rig = try makeRig()
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        #expect(await settle { chooser.debugRowValue == "Around Bercy" }, "\(chooser.debugRowValue ?? "")")
        let said: [(PostPlacePrecision, String)] = [
            (.precise, "Skatepark de Bercy"), (.city, "Paris"), (.country, "France"), (.offMap, "Not on the map"),
            (.neighbourhood, "Around Bercy")
        ]
        for (level, words) in said {
            await chooser.choose(level)
            #expect(chooser.debugRowValue == words, "\(level)")
            #expect(chooser.choice == PostPlaceChoice(place: Self.gate, level: level))
        }
    }

    @Test func withNoPlaceTheRowInvitesOne() throws {
        let rig = try makeRig()
        let chooser = rig.chooser()
        #expect(chooser.debugRowValue == "Add a place")
        #expect(chooser.choiceToPublish().place == nil)
        #expect(rig.device.asked == 0, "permission asked before the author reached the row")
    }

    /// Without the provider's names (a build with no token), the known city.
    @Test func withoutNamesTheRowStillSaysWhere() throws {
        let chooser = try makeRig(area: nil).chooser(startingAt: PostPlaceChoice(place: Self.gate))
        #expect(chooser.debugRowValue == "Around Paris")
        #expect(chooser.copy.spokenPreview == "Your post will appear around Paris")
    }

    @Test func aVillageIsNeverNamedAtCityLevel() async throws {
        let village = PostPlace(name: "Saint-Geniez", latitude: 44.2045, longitude: 5.9431)
        let chooser = try makeRig(area: nil).chooser(startingAt: PostPlaceChoice(place: village))
        await chooser.choose(.city)
        #expect(chooser.debugRowValue == "An area of France")
    }

    /// The names' provider is told the neighbourhood's centre, never the
    /// exact place, and nothing while the author stays wider than that.
    @Test func theExactPlaceIsNeverNamedElsewhere() async throws {
        let rig = try makeRig()
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate, level: .precise))
        #expect(await settle { await !rig.namer.asked.isEmpty })
        let centre = NeighbourhoodCell.centre(latitude: 48.8349, longitude: 2.3814)
        let asked = await rig.namer.asked
        #expect(asked.allSatisfy { $0.latitude == centre.latitude && $0.longitude == centre.longitude })
        _ = chooser

        let wide = try makeRig()
        for level in [PostPlacePrecision.city, .country, .offMap] {
            let quiet = wide.chooser(startingAt: PostPlaceChoice(place: Self.gate, level: level))
            #expect(quiet.debugRowValue != nil)
        }
        for _ in 0..<50 { await Task.yield() }
        #expect(await wide.namer.asked.isEmpty)
    }

    /// A City Level profile's neighbourhood is not asked for either, not even
    /// before its ceiling was read.
    @Test func aCappedProfilesNeighbourhoodIsNeverNamed() async throws {
        let rig = try makeRig()
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        rig.rules = PostPlaceRules(isMinor: false, isCityLevel: true, isGhost: false, serverKeepsLevels: true)
        #expect(await settle { chooser.debugRowValue == "Paris" })
        #expect(await rig.namer.asked.isEmpty)
    }

    // MARK: - Where the place comes from

    @Test func thePickComesFirstThenThePicturesThenTheDevice() throws {
        let rig = try makeRig()
        rig.device.place = PostPlace(latitude: 45.76, longitude: 4.83, origin: .device)
        let chooser = rig.chooser()
        #expect(chooser.choice.place?.origin == .device && chooser.choice.level == .neighbourhood)
        rig.mediaPlace = PostPlace(latitude: 43.2965, longitude: 5.3698, origin: .media)
        chooser.postDidChange()
        #expect(chooser.choice.place?.origin == .media)
        chooser.pick(Self.gate)
        chooser.postDidChange()
        #expect(chooser.choice.place == Self.gate)
        #expect(chooser.choice.level == .neighbourhood, "a pick changed the level")
    }

    /// The device's position lands after the permission: the row follows,
    /// until the post went out once.
    @Test func thePlaceFollowsTheDeviceUntilThePostGoesOut() throws {
        let rig = try makeRig()
        let chooser = rig.chooser()
        var told: [PostPlaceChoice] = []
        chooser.onChange = { told.append($0) }
        rig.device.place = PostPlace(latitude: 45.76, longitude: 4.83, origin: .device)
        rig.device.onChange?()
        #expect(told.count == 1 && chooser.choice.place?.latitude == 45.76)

        let late = rig.chooser(startingAt: PostPlaceChoice())
        rig.device.place = nil
        let empty = rig.chooser()
        #expect(empty.choiceToPublish().place == nil)
        rig.device.place = PostPlace(latitude: 45.76, longitude: 4.83, origin: .device)
        rig.device.onChange?()
        #expect(empty.choice.place == nil, "a retry would be another post")
        _ = late
    }

    // MARK: - The level

    @Test func theNextPostStartsAtTheLastLevelButNeverAtAnExactPlace() async throws {
        let rig = try makeRig()
        let first = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        await first.choose(.city)
        #expect(rig.chooser().choice.level == .city)
        await first.choose(.precise)
        #expect(rig.chooser().choice.level == .city)
    }

    /// The device gives a position kilometres wide: an exact place asks for
    /// the exact one, and without it the author sets the point.
    @Test func anExactPlaceIsNeverTheApproximatePosition() async throws {
        let rig = try makeRig()
        rig.device.place = PostPlace(latitude: 48.80, longitude: 2.30, origin: .device)
        let chooser = rig.chooser()
        await chooser.choose(.precise)
        #expect(rig.device.askedExact == 1)
        #expect(chooser.awaitsExactPlace && chooser.choice.level == .neighbourhood)
        chooser.pick(latitude: 48.8349, longitude: 2.3814)
        #expect(chooser.choice.level == .precise && !chooser.awaitsExactPlace)
        #expect(chooser.choice.place?.latitude == 48.8349)

        rig.device.exact = PostPlace(latitude: 48.8001, longitude: 2.3002, origin: .device)
        let granted = rig.chooser()
        await granted.choose(.precise)
        #expect(granted.choice.place == rig.device.exact && granted.choice.level == .precise)

        // A place the author picked, or a picture's, is exact already.
        let picked = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        await picked.choose(.precise)
        #expect(rig.device.askedExact == 2)
    }

    @Test func aServerWithoutLevelsOffersThree() throws {
        let today = PostPlaceRules(isMinor: false, isCityLevel: false, isGhost: false, serverKeepsLevels: false)
        let rig = try makeRig(rules: today)
        rig.defaults.remember(.city)
        let chooser = rig.chooser()
        #expect(chooser.choice.level == .neighbourhood, "a default this server can't hold")
        let sheet = PostPlaceSheetViewController(chooser: chooser, explains: false)
        #expect(sheet.debugLevels == [.neighbourhood, .precise, .offMap])
    }

    // MARK: - After I leave (#3104)

    @Test func anExactPlaceWhereTheAuthorIsWaitsUntilTheyLeft() async throws {
        let rig = try makeRig(area: nil)
        rig.device.place = PostPlace(latitude: 48.85, longitude: 2.37, origin: .device)
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        #expect(!chooser.offersToWait, "nothing exact to hold back")
        await chooser.choose(.precise)
        #expect(chooser.offersToWait && chooser.choice.waitsForDeparture, "on by default")
        #expect(chooser.debugRowValue == "Skatepark de Bercy, in 3 hours")
        #expect(chooser.copy.waitDetail
            == "Appears at the exact place in about 3 hours. Until then, around Paris.")
        chooser.wait(false)
        #expect(!chooser.choice.waitsForDeparture && chooser.debugRowValue == "Skatepark de Bercy")
        await chooser.choose(.neighbourhood)
        await chooser.choose(.precise)
        #expect(!chooser.choice.waitsForDeparture, "switched back on by itself")
    }

    /// The switch only shows once "Exact place" is chosen, so that level says
    /// it exists, wherever the switch would be offered and nowhere else.
    @Test func exactPlaceSaysThatItCanWait() async throws {
        let rig = try makeRig()
        rig.device.place = PostPlace(latitude: 48.85, longitude: 2.37, origin: .device)
        let here = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        let said = "Skatepark de Bercy\nYou can show it only after you leave"
        #expect(here.copy.detail(.precise) == said)
        await here.choose(.precise)
        #expect(here.copy.detail(.precise) == said, "the row changed height as the switch came in")

        let bellecour = PostPlace(name: "Place Bellecour", latitude: 45.764, longitude: 4.8357)
        #expect(rig.chooser(startingAt: PostPlaceChoice(place: bellecour)).copy.detail(.precise) == "Place Bellecour")
        let old = PostPlaceRules(isMinor: false, isCityLevel: false, isGhost: false, serverKeepsLevels: false)
        let onOldServer = try makeRig(rules: old)
        onOldServer.device.place = rig.device.place
        #expect(onOldServer.chooser(startingAt: PostPlaceChoice(place: Self.gate)).copy.detail(.precise)
            == "Skatepark de Bercy")
    }

    /// The owner's recording of 2026-12-23: the row came in with its switch
    /// off, then a second switch, on, was drawn over it.
    @Test func theSwitchIsOnFromTheFirstTimeItIsShown() async throws {
        let rig = try makeRig()
        rig.device.place = PostPlace(latitude: Self.gate.latitude, longitude: Self.gate.longitude, origin: .device)
        rig.device.exact = rig.device.place
        let chooser = rig.chooser()
        var shown: [Bool] = []
        chooser.onRefresh = { [weak chooser] in
            guard let chooser, chooser.offersToWait else { return }
            shown.append(chooser.choice.waitsForDeparture)
        }
        await chooser.choose(.precise)
        #expect(!shown.isEmpty && shown.allSatisfy { $0 }, "the row was shown with its switch off: \(shown)")
    }

    @Test func theRowKeepsItsOneSwitch() async throws {
        let rig = try makeRig()
        rig.device.place = PostPlace(latitude: Self.gate.latitude, longitude: Self.gate.longitude, origin: .device)
        rig.device.exact = rig.device.place
        let chooser = rig.chooser()
        let sheet = PostPlaceSheetViewController(chooser: chooser, explains: false)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = sheet
        window.isHidden = false
        defer { window.isHidden = true }
        #expect(sheet.debugWaitSwitch == nil)
        await chooser.choose(.precise)
        let first = try #require(sheet.debugWaitSwitch)
        #expect(first.isOn && first.bounds.size != .zero)
        chooser.wait(false)
        #expect(sheet.debugWaitSwitch === first && !first.isOn)
    }

    @Test func aPlacePickedElsewhereShowsNoSwitch() async throws {
        let rig = try makeRig()
        rig.device.place = PostPlace(latitude: 45.76, longitude: 4.83, origin: .device)
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        await chooser.choose(.precise)
        #expect(!chooser.offersToWait && !chooser.choice.waitsForDeparture)
        // A draft that waited goes on waiting while nothing says they left.
        rig.device.place = nil
        let waiting = PostPlaceChoice(place: Self.gate, level: .precise, waitsForDeparture: true)
        #expect(rig.chooser(startingAt: waiting).choiceToPublish().waitsForDeparture)
        // Taken up elsewhere, its author has left: it no longer waits.
        rig.device.place = PostPlace(latitude: 45.76, longitude: 4.83, origin: .device)
        #expect(!rig.chooser(startingAt: waiting).choiceToPublish().waitsForDeparture)
        // Nor where the device is unknown.
        rig.device.place = nil
        let unknown = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        await unknown.choose(.precise)
        #expect(!unknown.offersToWait)
    }

    @Test func aServerThatCannotHoldItBackIsNotOfferedTheSwitch() async throws {
        let today = PostPlaceRules(isMinor: false, isCityLevel: false, isGhost: false, serverKeepsLevels: false)
        let rig = try makeRig(rules: today)
        rig.device.place = PostPlace(latitude: 48.85, longitude: 2.37, origin: .device)
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        await chooser.choose(.precise)
        #expect(!chooser.offersToWait && !chooser.choice.waitsForDeparture)
    }

    /// Once the post went out, the device's moves change nothing of it.
    @Test func nothingFollowsTheDeviceOnceThePostIsOut() async throws {
        let rig = try makeRig()
        rig.device.place = PostPlace(latitude: 48.85, longitude: 2.37, origin: .device)
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        await chooser.choose(.precise)
        let sent = chooser.choiceToPublish()
        rig.device.place = PostPlace(latitude: 45.76, longitude: 4.83, origin: .device)
        rig.device.onChange?()
        #expect(chooser.choice == sent && sent.waitsForDeparture)
    }

    /// Exact again after a post that didn't go out: it waits again.
    @Test func aChoiceAfterAFailedPostWaitsAgain() async throws {
        let rig = try makeRig()
        rig.device.place = PostPlace(latitude: 48.85, longitude: 2.37, origin: .device)
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        #expect(!chooser.choiceToPublish().waitsForDeparture)
        await chooser.choose(.precise)
        #expect(chooser.choiceToPublish().waitsForDeparture)
    }

    // MARK: - The ceilings

    @Test func refusedLevelsStayWithTheirReason() async throws {
        let teen = PostPlaceRules(isMinor: true, isCityLevel: false, isGhost: false, serverKeepsLevels: true)
        let young = try makeRig(rules: teen).chooser(startingAt: PostPlaceChoice(place: Self.gate))
        await young.choose(.precise)
        #expect(young.choice.level == .neighbourhood)
        #expect(young.copy.detail(.precise) == "Not available under 18")
        let teenSheet = PostPlaceSheetViewController(chooser: young, explains: false)
        #expect(teenSheet.debugLevels == PostPlaceSheetViewController.order && !teenSheet.debugOffersLocationSharing)

        let cityRules = PostPlaceRules(isMinor: false, isCityLevel: true, isGhost: false, serverKeepsLevels: true)
        let city = try makeRig(rules: cityRules).chooser(startingAt: PostPlaceChoice(place: Self.gate))
        #expect(city.debugRowValue == "Paris", "the row says what is sent")
        #expect(city.copy.detail(.neighbourhood) == "Your profile shows cities only")
        #expect(PostPlaceSheetViewController(chooser: city, explains: false).debugOffersLocationSharing)

        let ghostRules = PostPlaceRules(isMinor: false, isCityLevel: false, isGhost: true, serverKeepsLevels: true)
        let ghost = try makeRig(rules: ghostRules).chooser(startingAt: PostPlaceChoice(place: Self.gate))
        #expect(ghost.debugRowValue == "Not on the map")
        #expect(ghost.copy.detail(.country) == "Ghost Mode is on")
    }

    /// Another profile, or a change in Settings: the row follows.
    @Test func theRowFollowsTheProfilesSettings() async throws {
        let rig = try makeRig(area: nil)
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        #expect(chooser.debugRowValue == "Around Paris")
        rig.rules = PostPlaceRules(isMinor: false, isCityLevel: false, isGhost: true, serverKeepsLevels: true)
        rig.viewerEvents.publishViewerChange()
        #expect(await settle { chooser.debugRowValue == "Not on the map" })
    }

    // MARK: - The sheet

    private func show(_ sheet: PostPlaceSheetViewController) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = sheet.wrappedInSheet()
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    /// Reaching the row is what asks, once, and only without a place.
    @Test func openingTheSheetAsksForTheLocationWhenNoPlaceIsKnown() throws {
        let rig = try makeRig()
        rig.device.permission = .notAsked
        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.isHidden = false
        let chooser = rig.chooser()
        _ = chooser.makeRow(over: host)
        #expect(rig.device.asked == 0)
        chooser.openSheet()
        #expect(rig.device.asked == 1)
        #expect(host.presentedViewController is UINavigationController)
    }

    @Test func aRefusalOffersSettingsAndTheSearch() throws {
        let rig = try makeRig()
        rig.device.permission = .denied
        let sheet = PostPlaceSheetViewController(chooser: rig.chooser(), explains: false)
        let window = show(sheet)
        #expect(sheet.debugOffersAppSettings && sheet.debugFooter == PostPlaceCopy.locationOff)
        _ = window
    }

    /// The preview stands the post at the very point others receive, at the
    /// scale it shows at, among the posts there.
    @Test func thePreviewShowsWhatTheMapWill() async throws {
        let rig = try makeRig()
        rig.pins = [MapPin(postID: PostID("near"), latitude: 48.85, longitude: 2.35, thumbnailURL: nil, kind: .text)]
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        let sheet = PostPlaceSheetViewController(chooser: chooser, explains: true)
        let window = show(sheet)
        let preview = sheet.debugPreview
        for level in PostPlacePrecision.allCases {
            await chooser.choose(level)
            let sent = chooser.rules.sent(chooser.choice, in: Self.areas)
            #expect(await settle {
                let own = preview.debugPins.first { $0.postID == PostPlacePreviewSubject.postID }
                return own?.latitude == sent?.latitude && own?.longitude == sent?.longitude
                    && preview.debugPins.contains { $0.postID == PostID("near") }
            }, "\(level)")
            let scene = try #require(preview.debugScene)
            #expect(scene.point == sent && rig.canvas.region == scene.region)
            if level != .offMap {
                #expect(level.isShown(latitudeSpan: scene.region.span.latitudeDelta), "\(level) out of its scale")
            }
            #expect(preview.takesTouches == [.precise, .neighbourhood].contains(level))
            #expect(preview.accessibilityLabel == chooser.copy.spokenPreview)
        }
        _ = window
    }

    @Test func aTouchOnThePreviewMovesThePlace() async throws {
        let rig = try makeRig()
        let chooser = rig.chooser(startingAt: PostPlaceChoice(place: Self.gate))
        let sheet = PostPlaceSheetViewController(chooser: chooser, explains: false)
        let window = show(sheet)
        await chooser.choose(.precise)
        sheet.debugPreview.debugPick(CLLocationCoordinate2D(latitude: 48.836, longitude: 2.383))
        #expect(chooser.choice.place == PostPlace(latitude: 48.836, longitude: 2.383))
        #expect(chooser.choice.level == .precise)
        _ = window
    }

    @Test func aCountryIsFramedWhole() throws {
        let france = try #require(CountryAtlas.shared.country(code: "FR"))
        let region = PostPlaceScene.region(of: france)
        #expect(region.span.latitudeDelta > 8 && region.span.latitudeDelta < 20, "\(region)")
        let small = try #require(CountryAtlas.shared.country(code: "LU"))
        #expect(PostPlacePrecision.country.isShown(latitudeSpan: PostPlaceScene.region(of: small).span.latitudeDelta))
    }
}
