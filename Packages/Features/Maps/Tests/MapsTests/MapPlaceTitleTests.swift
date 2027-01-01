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

    /// From a street out to the world: neighbourhood, city, country, world.
    @Test func theLevelIsOneAboveWhatTheMapNames() {
        #expect(MapPlaceTitle.level(zoom: 16, naming: nil) == .neighbourhood)
        #expect(MapPlaceTitle.level(zoom: 12, naming: nil) == .neighbourhood)
        #expect(MapPlaceTitle.level(zoom: 11.9, naming: nil) == .city)
        #expect(MapPlaceTitle.level(zoom: 9, naming: .cities) == .country)
        #expect(MapPlaceTitle.level(zoom: 3, naming: .countries) == nil)
    }

    /// Out over one place, each level is known from the one answer.
    @Test func eachLevelSaysItsName() {
        var title = MapPlaceTitle()
        var asks = title.rest(at: paris, level: .neighbourhood, country: country)
        #expect(asks && title.text == "France", "what the phone knows, until the answer")
        title.answer(montmartre, at: paris)
        #expect(title.text == "Montmartre")
        asks = title.move(at: paris, level: .city, country: country)
        #expect(!asks && title.text == "Paris", "a zoom asks for nothing")
        asks = title.rest(at: paris, level: .country, country: country)
        #expect(!asks && title.text == "France")
        asks = title.rest(at: paris, level: nil, country: country)
        #expect(!asks && title.text == "World")
        _ = title.move(at: paris, level: .neighbourhood, country: country)
        #expect(title.text == "Montmartre", "and back in")
    }

    /// Never empty (the owner, 2027-01-01): before the first rest, offline, at
    /// sea.
    @Test func thereIsAlwaysAName() {
        var title = MapPlaceTitle()
        #expect(title.text == "World")
        _ = title.rest(at: paris, level: .neighbourhood, country: country)
        title.answer(nil, at: paris)
        #expect(title.text == "France")
        _ = title.rest(at: sea, level: .country, country: country)
        #expect(title.text == "World")
        _ = title.rest(at: sea, level: .city, country: country)
        title.answer(nil, at: sea)
        #expect(title.text == "World")
    }

    @Test func aPlaceWithNoNeighbourhoodSaysItsCity() {
        var title = MapPlaceTitle()
        _ = title.rest(at: paris, level: .neighbourhood, country: country)
        title.answer(MapArea(neighbourhood: nil, city: "Amiens"), at: paris)
        #expect(title.text == "Amiens")
        _ = title.rest(at: paris, level: .city, country: country)
        title.answer(MapArea(neighbourhood: "Somewhere", city: nil), at: paris)
        #expect(title.text == "France", "a neighbourhood is no city")
    }

    /// On the move, the last answer stays as far as it reaches; the next is
    /// asked for every step.
    @Test func theNameFollowsTheMap() {
        func north(_ metres: Double) -> CLLocationCoordinate2D {
            CLLocationCoordinate2D(latitude: paris.latitude + metres / 111_195, longitude: paris.longitude)
        }
        var title = MapPlaceTitle()
        var asks = title.move(at: paris, level: .neighbourhood, country: country)
        #expect(asks)
        title.answer(montmartre, at: paris, atRest: false)
        asks = title.move(at: north(200), level: .neighbourhood, country: country)
        #expect(!asks && title.text == "Montmartre")
        asks = title.move(at: north(400), level: .neighbourhood, country: country)
        #expect(asks && title.text == "Montmartre", "the old one until the next")
        // None came: it stays too, no farther than it reaches.
        title.answer(nil, at: north(400), atRest: false)
        #expect(title.text == "Montmartre")
        _ = title.move(at: north(3_500), level: .neighbourhood, country: country)
        #expect(title.text == "France")
        // A city holds over more ground, and another country shows at once.
        title.answer(montmartre, at: paris, atRest: false)
        _ = title.move(at: north(20_000), level: .city, country: country)
        #expect(title.text == "Paris")
        _ = title.move(at: sea, level: .country, country: country)
        #expect(title.text == "World")
    }

    /// At a rest, a name that does not come, or not yet, leaves the last one
    /// where it is still right: within a step of where it was given.
    @Test(arguments: [(MapPlaceTitle.Level.neighbourhood, 300.0, "Montmartre"), (.city, 3_000.0, "Paris")])
    func aRestWithNoAnswerKeepsANameCloseBy(level: MapPlaceTitle.Level, step: Double, name: String) {
        func rest(_ metres: Double) -> MapPlaceTitle {
            var title = MapPlaceTitle()
            _ = title.move(at: paris, level: level, country: country)
            title.answer(montmartre, at: paris, atRest: false)
            let here = CLLocationCoordinate2D(latitude: paris.latitude + metres / 111_195, longitude: paris.longitude)
            _ = title.rest(at: here, level: level, country: country)
            title.answer(nil, at: here)
            return title
        }
        #expect(rest(step * 0.9).text == name)
        #expect(rest(step * 1.1).text == "France")
    }

    /// The usage measure's seam (#2927): another neighbourhood, or another
    /// city, than the last a rest named; what goes by on the way is none.
    @Test func aCrossingIsAnotherPlaceOfTheSameLevel() {
        let croixRousse = MapArea(neighbourhood: "Croix-Rousse", city: "Lyon")
        var title = MapPlaceTitle()
        _ = title.rest(at: paris, level: .neighbourhood, country: country)
        var crossed = title.answer(montmartre, at: paris)
        #expect(!crossed)
        _ = title.rest(at: paris, level: .city, country: country)
        crossed = title.answer(montmartre, at: paris)
        #expect(!crossed, "zooming out is no crossing")
        _ = title.move(at: lyon, level: .city, country: country)
        crossed = title.answer(croixRousse, at: lyon, atRest: false)
        #expect(!crossed && title.text == "Lyon")
        _ = title.rest(at: lyon, level: .city, country: country)
        crossed = title.answer(croixRousse, at: lyon)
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

    /// A drag: the name changes under the finger, one question on its way at
    /// a time, and the rest has the last word.
    @Test func aDragNamesWhatItCrosses() async throws {
        let canvas = FakeMapCanvas(), namer = Namer()
        let map = try MapScreenReturnTests.screen(canvas)
        map.loadViewIfNeeded()
        map.mvp.areaNamer = namer
        look(canvas, zoom: 14, at: MapLoadJourney.home)
        map.placeTitleMoves(now: 100)
        try await wait { await namer.asked == 1 }
        let lyon = CLLocationCoordinate2D(latitude: 45.7772, longitude: 4.8270)
        look(canvas, zoom: 14, at: lyon)
        map.placeTitleMoves(now: 101)
        #expect(await namer.asked == 1, "one at a time")
        await namer.answer(0, nil)
        try await wait { !map.mvp.isAskingOnTheMove }
        map.placeTitleMoves(now: 101.05)
        #expect(!map.mvp.isAskingOnTheMove, "ten looks a second at most")
        map.placeTitleMoves(now: 102)
        try await wait { await namer.asked == 2 }
        await namer.answer(1, MapArea(neighbourhood: "Croix-Rousse", city: "Lyon"))
        try await wait { map.navigationItem.title == "Croix-Rousse" }

        look(canvas, zoom: 14, at: CLLocationCoordinate2D(latitude: 45.79, longitude: 4.83))
        map.placeTitleMoves(now: 103)
        try await wait { await namer.asked == 3 }
        map.placeTitleRested()
        try await wait { await namer.asked == 4 }
        await namer.answer(3, MapArea(neighbourhood: "Caluire", city: "Lyon"))
        try await wait { map.navigationItem.title == "Caluire" }
        await namer.answer(2, MapArea(neighbourhood: "Cuire", city: "Lyon"))
        try await wait { !map.mvp.isAskingOnTheMove }
        #expect(map.navigationItem.title == "Caluire")
    }

    /// It leads the bar, large; a long name is written smaller before it is
    /// cut; over space it is white.
    @Test func theNameLeadsTheBar() throws {
        let map = try MapScreenReturnTests.screen(FakeMapCanvas())
        map.loadViewIfNeeded()
        #expect(map.navigationItem.style == .browser)
        #expect(map.navigationItem.title == "World")
        let size = { (width: CGFloat) in
            MapsViewController.placeTitleFont("Saint-Germain-des-Prés", width: width).pointSize
        }
        #expect(size(400) == 24)
        #expect(size(230) < 24 && size(230) >= 17)
        #expect(size(60) == 17)
        let cut = { (name: String, width: CGFloat) in
            MapsViewController.placeTitleCut(name, font: .systemFont(ofSize: 17, weight: .bold), width: width)
        }
        #expect(cut("France", 80) == "France")
        let short = cut("United Kingdom", 62)
        #expect(short.hasSuffix("…") && short.count > 3 && "United Kingdom".hasPrefix(short.dropLast()), "\(short)")
        let ink = { map.navigationItem.attributedTitle?.foregroundColor as UIColor? }
        #expect(ink() == .label)
        map.placeTitleFollows(.globe(.init(centre: CGPoint(x: 200, y: 500), radius: 100)))
        #expect(ink() == .white)
    }

    /// A guest's "Allow location" stands before it (#1907): the name is
    /// written for the room left, when it comes and when it goes.
    @Test func theNameLeavesRoomForAllowLocation() throws {
        let phone = Phone()
        let map = try MapScreenReturnTests.screen(FakeMapCanvas(), locator: phone, isMember: false)
        map.onGuestLocationOfferChange = { [weak map] offers in
            let item = BarItems.labeled(id: "allow", title: "Allow location", image: nil) {}.item
            map?.navigationItem.leftBarButtonItems = offers ? [item] : nil
        }
        map.loadViewIfNeeded()
        // What the bar leaves, and the name's size in it.
        map.view.frame.size.width = 375
        map.showPlaceTitle()
        #expect(map.offersGuestLocation)
        let item = try #require(map.navigationItem.leftBarButtonItems?.first)
        let taken = try #require(item.customView).intrinsicContentSize.width
        let size = { (map.navigationItem.attributedTitle?.uiKit.font)?.pointSize }
        let beside = map.placeTitleWidth, small = size()
        phone.permission = .allowed
        map.updateGuestLock(animated: false)
        #expect(map.navigationItem.leftBarButtonItems == nil)
        #expect(map.placeTitleWidth >= beside + taken)
        #expect(size() == MapsViewController.placeTitleFont("World", width: map.placeTitleWidth).pointSize)
        #expect(small == MapsViewController.placeTitleFont("World", width: beside).pointSize)
    }

    private final class Phone: CurrentCountryLocating {
        var currentCountry: String?
        var permission = LocationPermission.notAsked
        func requestPermission() {}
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
