import CoreLocation
import CoreModels
import Foundation
import Testing
import UIKit
@testable import Maps

/// VoiceOver on the Mapbox engine (#2614): the elements built from the
/// layers' data, read from the centre, each activated as its tap. None of it
/// needs a map view or a token.
struct MapboxAccessibilityOrderTests {
    typealias Spec = MapboxAccessibilitySpec

    private func item(_ id: String, _ x: CGFloat, _ y: CGFloat) -> Spec.Item {
        Spec.Item(target: .marker(id), center: CGPoint(x: x, y: y), size: CGSize(width: 40, height: 40), label: id)
    }

    @Test func theNearestTheCentreIsReadFirst() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 800)
        let items = [item("far", 20, 40), item("near", 210, 390), item("middle", 300, 600)]
        let order = Spec.readingOrder(items, in: bounds).map(\.label)
        #expect(order == ["near", "middle", "far"])
    }

    @Test func whatIsOffScreenIsNotRead() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 800)
        let items = [item("on", 100, 100), item("left", -30, 400), item("below", 200, 820)]
        #expect(Spec.readingOrder(items, in: bounds).map(\.label) == ["on"])
    }

    @Test func twoAsNearAreReadTopFirstThenLeadingFirst() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 400)
        let items = [item("below", 200, 250), item("above", 200, 150), item("right", 250, 200), item("left", 150, 200)]
        #expect(Spec.readingOrder(items, in: bounds).map(\.label) == ["above", "left", "right", "below"])
    }

    @Test func anItemsFrameIsCentredOnItsPoint() {
        let frame = item("m", 100, 200).frame
        #expect(frame == CGRect(x: 80, y: 180, width: 40, height: 40))
    }
}

struct MapboxAccessibilityLabelTests {
    typealias Spec = MapboxAccessibilitySpec

    private func pin(_ id: String, kind: MapPin.Kind, places: [MapPlace] = []) -> MapPin {
        MapPin(postID: PostID(id), latitude: 41.39, longitude: 2.17, thumbnailURL: nil, kind: kind, places: places)
    }

    @Test func aLonePinSaysWhatItShowsAndWhere() {
        let barcelona = MapPlace(id: "city:barcelona", name: "Barcelona", kind: .city)
        #expect(Spec.markerLabel(for: MapAnnotation(pin: pin("v", kind: .video, places: [barcelona])))
            == "Video post, Barcelona")
        #expect(Spec.markerLabel(for: MapAnnotation(pin: pin("p", kind: .photo))) == "Photo post")
        #expect(Spec.markerLabel(for: MapAnnotation(pin: pin("t", kind: .text))) == "Text post")
    }

    @Test func aBandsGroupOfOneSpeaksForItsPlace() {
        let spain = MapPlace(id: "country:spain", name: "Spain", kind: .country)
        let single = MapAnnotation(pin: pin("p", kind: .photo), hierarchyPlace: spain)
        #expect(Spec.markerLabel(for: single) == "Photo post, Spain")
    }

    @Test func aGroupSaysHowManyPostsItOpens() {
        let paris = MapPlace(id: "city:paris", name: "Paris", kind: .city)
        let group = MapComputedCluster(MapClusterEngine.Item(
            representative: pin("v", kind: .video), memberIDs: [PostID("v"), PostID("t"), PostID("p")],
            latitude: 48.85, longitude: 2.35, place: paris
        ))
        #expect(Spec.markerLabel(for: group) == "3 posts, Paris")
    }
}

@MainActor
struct MapboxAccessibilityFlagTests {
    typealias Spec = MapboxAccessibilitySpec

    /// The flag is read back from the very feature the flags' layer is fed:
    /// its code and its lock.
    @Test func aFlagIsReadFromItsFeature() throws {
        let france = try #require(CountryAtlas.shared.country(code: "FR"))
        let locked = MapboxCountryFlagSpec.feature(
            code: "FR", coordinate: france.label, choice: CountryFlagChoice(isLocked: true, rank: 3), populationRank: 20
        )
        let flag = try #require(Spec.flag(from: locked))
        #expect(flag.code == "FR")
        #expect(flag.isLocked)
        let open = MapboxCountryFlagSpec.feature(
            code: "FR", coordinate: france.label, choice: CountryFlagChoice(isLocked: false, rank: 3), populationRank: 20
        )
        #expect(Spec.flag(from: open)?.isLocked == false)
    }

    @Test func aFeatureWithoutACodeIsNoFlag() {
        let feature = MapboxMarkerLayerSpec.feature(
            id: "m1", coordinate: CLLocationCoordinate2D(latitude: 1, longitude: 2), sortKey: 1
        )
        #expect(Spec.flag(from: feature) == nil)
    }

    /// The Mapbox disc says what MapKit's disc says.
    @Test func aFlagSaysWhatMapKitsDiscSays() throws {
        let france = try #require(CountryAtlas.shared.country(code: "FR"))
        let view = CountryFlagAnnotationView(annotation: nil, reuseIdentifier: nil)
        view.annotation = CountryFlagAnnotation(country: france, isLocked: true, rank: 3)
        let item = Spec.flagItem(code: "FR", name: france.name, isLocked: true, center: CGPoint(x: 10, y: 10))
        #expect(item.label == view.accessibilityLabel)
        #expect(item.hint == view.accessibilityHint)
        #expect(item.label == "\(france.name), locked")
        #expect(item.target == .flag("FR"))
        let open = Spec.flagItem(code: "FR", name: france.name, isLocked: false, center: .zero)
        #expect(open.label == france.name)
        #expect(open.hint == "Shows the country")
    }
}

@MainActor
struct MapboxAccessibilityElementTests {
    /// VoiceOver's double tap is the tap: the element runs its activation
    /// and reports what it answered.
    @Test func activatingAnElementTakesItsTapsPath() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        var taps = 0
        let item = MapboxAccessibilitySpec.Item(
            target: .marker("m3"), center: CGPoint(x: 100, y: 200), size: CGSize(width: 56, height: 56),
            label: "Video post, Paris", hint: "Locked country. Shows how to unlock it", value: nil
        )
        let element = MapboxAccessibilityElement(container: container, item: item) {
            taps += 1
            return true
        }
        #expect(element.accessibilityLabel == "Video post, Paris")
        #expect(element.accessibilityHint == "Locked country. Shows how to unlock it")
        #expect(element.accessibilityTraits.contains(.button))
        #expect(element.accessibilityFrameInContainerSpace == CGRect(x: 72, y: 172, width: 56, height: 56))
        #expect(element.target == .marker("m3"))
        #expect(element.accessibilityActivate())
        #expect(taps == 1)
    }

    @Test func anElementWhoseMarkerLeftAnswersNotHandled() {
        let item = MapboxAccessibilitySpec.Item(
            target: .flag("FR"), center: .zero, size: CGSize(width: 40, height: 40), label: "France"
        )
        let element = MapboxAccessibilityElement(container: UIView(), item: item) { false }
        #expect(!element.accessibilityActivate())
    }

    /// The featured post's view takes VoiceOver's activation as its tap.
    @Test func theFeaturedViewIsActivatedAsItsTap() {
        let marker = MapAnnotationView(annotation: nil, reuseIdentifier: nil)
        let host = MapboxFeaturedHost(marker: marker)
        #expect(!host.accessibilityActivate(), "no tap wired yet")
        var taps = 0
        host.onAccessibilityActivate = {
            taps += 1
            return true
        }
        #expect(host.accessibilityActivate())
        #expect(taps == 1)
    }
}

/// Mapbox's telemetry follows the analytics consent (#2614), and the (i)
/// sheet's switch stays the viewer's.
struct MapboxTelemetryTests {
    typealias Telemetry = MapboxTelemetry

    /// A store of this test's own, so no suite sees another's keys.
    private func defaults() throws -> UserDefaults {
        let name = "MapboxTelemetryTests-\(UUID().uuidString)"
        return try #require(UserDefaults(suiteName: name))
    }

    private func metrics(_ defaults: UserDefaults) -> Bool? {
        defaults.object(forKey: Telemetry.metricsKey) as? Bool
    }

    @Test func onlyAGivenConsentTurnsItOn() {
        #expect(Telemetry.isEnabled(consent: true, viewerSwitchedOff: false))
        #expect(!Telemetry.isEnabled(consent: false, viewerSwitchedOff: false))
        #expect(!Telemetry.isEnabled(consent: true, viewerSwitchedOff: true))
    }

    @Test func itIsOffBeforeTheConsentIsKnown() throws {
        let store = try defaults()
        Telemetry.prepare(defaults: store)
        #expect(metrics(store) == false)
    }

    @Test func itFollowsTheConsentOnceRead() throws {
        let store = try defaults()
        Telemetry.prepare(defaults: store)
        Telemetry.apply(consent: true, defaults: store)
        #expect(metrics(store) == true)
        Telemetry.prepare(defaults: store)
        Telemetry.apply(consent: false, defaults: store)
        #expect(metrics(store) == false, "a withdrawn consent turns it off")
    }

    /// The viewer switched it off in the (i) sheet: a consent given does not
    /// turn it back on — until they switch it on there again.
    @Test func theViewersOwnSwitchOffStays() throws {
        let store = try defaults()
        Telemetry.prepare(defaults: store)
        Telemetry.apply(consent: true, defaults: store)
        store.set(false, forKey: Telemetry.metricsKey)
        Telemetry.prepare(defaults: store)
        Telemetry.apply(consent: true, defaults: store)
        #expect(metrics(store) == false)
        Telemetry.prepare(defaults: store)
        Telemetry.apply(consent: true, defaults: store)
        #expect(metrics(store) == false, "remembered past the next launch")
        // On again in the sheet (the SDK writes the key at once): the
        // consent rules again.
        store.set(true, forKey: Telemetry.metricsKey)
        Telemetry.apply(consent: true, defaults: store)
        #expect(metrics(store) == true)
    }

    /// A switch on in the sheet never outranks a consent not given.
    @Test func theSheetsSwitchOnDoesNotOutrankNoConsent() throws {
        let store = try defaults()
        Telemetry.prepare(defaults: store)
        store.set(true, forKey: Telemetry.metricsKey)
        Telemetry.apply(consent: false, defaults: store)
        #expect(metrics(store) == false)
    }
}
