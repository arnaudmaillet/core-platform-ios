import CoreLocation
import DesignSystem
import Testing
import UIKit
@testable import Maps

/// The place's name in the map's bar (#3240): one level above what the map
/// names itself, never a wrong place.
struct MapPlaceTitleTests {
    private let paris = CLLocationCoordinate2D(latitude: 48.8867, longitude: 2.3431)
    private let lyon = CLLocationCoordinate2D(latitude: 45.7772, longitude: 4.8270)
    private let sea = CLLocationCoordinate2D(latitude: 40, longitude: -40)
    private let montmartre = MapArea(neighbourhood: "Montmartre", city: "Paris")

    private func country(_ place: CLLocationCoordinate2D) -> String? { place.longitude > 0 ? "France" : nil }

    /// From a street out to the world: neighbourhood, city, country, nothing.
    @Test func theLevelIsOneAboveWhatTheMapNames() {
        #expect(MapPlaceTitle.level(zoom: 16, naming: nil) == .neighbourhood)
        #expect(MapPlaceTitle.level(zoom: 12, naming: nil) == .neighbourhood)
        #expect(MapPlaceTitle.level(zoom: 11.9, naming: nil) == .city)
        #expect(MapPlaceTitle.level(zoom: 9, naming: .cities) == .country)
        #expect(MapPlaceTitle.level(zoom: 3, naming: .countries) == nil)
    }

    @Test func eachLevelSaysItsName() {
        var title = MapPlaceTitle()
        var asks = title.rest(at: paris, level: .neighbourhood, country: country)
        #expect(asks && title.text == nil)
        title.answer(montmartre, at: paris, level: .neighbourhood)
        #expect(title.text == "Montmartre")
        // Farther out over the same place: the name stays true until the next.
        asks = title.rest(at: paris, level: .city, country: country)
        #expect(asks && title.text == "Montmartre")
        title.answer(montmartre, at: paris, level: .city)
        #expect(title.text == "Paris")
        // The country is known here: nothing to ask.
        asks = title.rest(at: paris, level: .country, country: country)
        #expect(!asks && title.text == "France")
        asks = title.rest(at: paris, level: nil, country: country)
        #expect(!asks && title.text == nil)
        asks = title.rest(at: sea, level: .country, country: country)
        #expect(!asks && title.text == nil)
    }

    @Test func aPlaceWithNoNeighbourhoodSaysItsCity() {
        var title = MapPlaceTitle()
        _ = title.rest(at: paris, level: .neighbourhood, country: country)
        title.answer(MapArea(neighbourhood: nil, city: "Amiens"), at: paris, level: .neighbourhood)
        #expect(title.text == "Amiens")
        title.answer(MapArea(neighbourhood: "Somewhere", city: nil), at: paris, level: .city)
        #expect(title.text == nil, "a neighbourhood is no city")
    }

    /// While the next name is awaited: a step away the old one stays, so the
    /// bar does not blink; farther, or with no answer, it goes.
    @Test func theOldNameStaysOnlyWhereItIsTrue() {
        var title = MapPlaceTitle()
        _ = title.rest(at: paris, level: .neighbourhood, country: country)
        title.answer(montmartre, at: paris, level: .neighbourhood)
        let step = CLLocationCoordinate2D(latitude: paris.latitude + 0.001, longitude: paris.longitude)
        _ = title.rest(at: step, level: .neighbourhood, country: country)
        #expect(title.text == "Montmartre")
        title.answer(nil, at: step, level: .neighbourhood)
        #expect(title.text == nil, "offline")
        title.answer(montmartre, at: paris, level: .neighbourhood)
        _ = title.rest(at: lyon, level: .neighbourhood, country: country)
        #expect(title.text == nil, "Lyon is not Montmartre")
        // A country's name holds all over it, and nowhere else.
        _ = title.rest(at: paris, level: .country, country: country)
        _ = title.rest(at: lyon, level: .city, country: country)
        #expect(title.text == "France")
        _ = title.rest(at: sea, level: .city, country: country)
        #expect(title.text == nil)
    }

    /// The usage measure's seam (#2927): another neighbourhood, or another
    /// city, than the last named.
    @Test func aCrossingIsAnotherPlaceOfTheSameLevel() {
        var title = MapPlaceTitle()
        var crossed = title.answer(montmartre, at: paris, level: .neighbourhood)
        #expect(!crossed)
        crossed = title.answer(montmartre, at: paris, level: .city)
        #expect(!crossed, "zooming out is no crossing")
        _ = title.rest(at: lyon, level: .city, country: country)
        crossed = title.answer(MapArea(neighbourhood: "Croix-Rousse", city: "Lyon"), at: lyon, level: .city)
        #expect(crossed)
    }
}

/// The name on the screen: the bar's own title on UIKit's edge, or the
/// outlined text behind its flag.
@MainActor
struct MapPlaceTitleScreenTests {
    /// Answers when told to.
    private actor Namer: MapAreaNaming {
        private var waiting: [CheckedContinuation<MapArea?, Never>] = []
        func area(at coordinate: CLLocationCoordinate2D) async -> MapArea? {
            await withCheckedContinuation { waiting.append($0) }
        }
        var asked: Int { waiting.count }
        func answer(_ index: Int, _ area: MapArea?) { waiting[index].resume(returning: area) }
    }

    private func look(_ canvas: FakeMapCanvas, zoom: Double, at place: CLLocationCoordinate2D) {
        canvas.visibleRect = MapboxCameraMath.visibleRect(center: place, zoom: zoom, size: canvas.view.bounds.size)
        let span = canvas.visibleRect.height / MapRect.world.height * 180
        canvas.region = MapRegion(center: place, span: MapSpan(latitudeDelta: span, longitudeDelta: span))
    }

    private func wait(_ until: () async -> Bool) async throws {
        for _ in 0..<2_000 {
            if await until() { return }
            await Task.yield()
            try await Task.sleep(for: .milliseconds(1))
        }
        Issue.record("it never came")
    }

    /// Two rests, the first one's answer last: the bar says where the map is.
    @Test func aLateAnswerNamesNothing() async throws {
        let canvas = FakeMapCanvas(), namer = Namer()
        let map = try MapScreenReturnTests.screen(canvas)
        map.loadViewIfNeeded()
        map.mvp.areaNamer = namer
        look(canvas, zoom: 14, at: MapLoadJourney.home)
        map.placeTitleRested()
        try await wait { await namer.asked == 1 }
        look(canvas, zoom: 14, at: CLLocationCoordinate2D(latitude: 45.7772, longitude: 4.8270))
        map.placeTitleRested()
        try await wait { await namer.asked == 2 }
        await namer.answer(1, MapArea(neighbourhood: "Croix-Rousse", city: "Lyon"))
        try await wait { map.navigationItem.title == "Croix-Rousse" }
        await namer.answer(0, MapArea(neighbourhood: "Montmartre", city: "Paris"))
        for _ in 0..<20 { try await Task.sleep(for: .milliseconds(1)) }
        #expect(map.navigationItem.title == "Croix-Rousse")
        #expect(map.navigationItem.titleView == nil, "the bar's own title")
    }

    /// UIKit draws the edge for an empty scroll view, declared, touched by no
    /// one, under the map's own bars.
    @Test func theTitleStandsOnUIKitsEdge() throws {
        let canvas = FakeMapCanvas()
        let map = try MapScreenReturnTests.screen(canvas)
        map.loadViewIfNeeded()
        let edge = try #require(map.mvp.barEdge)
        let scroll = try #require(map.contentScrollView(for: .top))
        #expect(scroll.isDescendant(of: edge) && !scroll.scrollsToTop && !edge.isUserInteractionEnabled)
        let order = try #require(edge.superview?.subviews)
        let place = try #require(order.firstIndex(of: edge)), bars = try #require(order.firstIndex(of: map.barsStack))
        #expect(place < bars)
        map.showPlaceTitle()
        #expect(map.mvp.barEdge === edge, "one edge, laid once")
    }
}
