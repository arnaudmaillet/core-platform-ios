import CoreLocation
import CoreModels
import Foundation
import Testing
import UIKit
@testable import Maps

/// The camera follows a person's selection (#2703 §3): no move with 3 or
/// more posts in view, else one flight to their most active group — never
/// a frame of all of them — between the city and the street.
struct MapAuthorFlightTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day: TimeInterval = 24 * 3600
    private static let size = CGSize(width: 402, height: 874)
    private static let insets = UIEdgeInsets(top: 120, left: 16, bottom: 150, right: 16)

    private static func post(_ lat: Double, _ lng: Double, daysAgo: Double = 1) -> MapAuthorPost {
        MapAuthorPost(latitude: lat, longitude: lng, publishedAt: now.addingTimeInterval(-daysAgo * day))
    }

    private static let tokyo = post(35.6762, 139.6503, daysAgo: 0)
    /// Ten posts around Paris, a few km apart.
    private static let paris = (0..<10).map { post(48.85 + Double($0) * 0.01, 2.35 + Double($0) * 0.01, daysAgo: Double($0) + 2) }

    /// What a rect's centre is, as a coordinate.
    private static func centre(_ rect: MapRect, insets: UIEdgeInsets = insets) -> CLLocationCoordinate2D {
        let scale = rect.width / size.width
        let band = MapPoint(
            x: rect.x + (insets.left + (size.width - insets.left - insets.right) / 2) * scale,
            y: rect.y + (insets.top + (size.height - insets.top - insets.bottom) / 2) * scale
        )
        return band.coordinate
    }

    private static let world = MapRect.world

    // MARK: - The zoom out (#2813, the owner 2026-12-10)

    /// The view on central Paris at a neighbourhood's zoom, and its band.
    private static func parisView(zoom: Double = 14) -> (view: MapRect, band: MapRect) {
        let scale = MapAuthorFlight.scale(atZoom: zoom)
        let centre = MapPoint(CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522))
        let view = MapRect(
            x: centre.x - (insets.left + (size.width - insets.left - insets.right) / 2) * scale,
            y: centre.y - (insets.top + (size.height - insets.top - insets.bottom) / 2) * scale,
            width: size.width * scale, height: size.height * scale
        )
        return (view, MapAuthorFlight.band(of: view, size: size, insets: insets))
    }

    /// Posts a little outside the view: the camera zooms out from where it
    /// is — its centre kept — just far enough to take 3 of them in, instead
    /// of flying to their most active group.
    @Test func postsAroundTheViewZoomOutFromHere() throws {
        let (view, band) = Self.parisView()
        let around = [Self.post(48.90, 2.35), Self.post(48.82, 2.30), Self.post(48.86, 2.42), Self.tokyo]
        let decision = MapAuthorFlight.decide(
            posts: around, visible: band, size: Self.size, insets: Self.insets, now: Self.now,
            view: view
        )
        guard case .fly(let rect) = decision else {
            Issue.record("expected a zoom out, got \(decision)")
            return
        }
        let wider = MapAuthorFlight.band(of: rect, size: Self.size, insets: Self.insets)
        #expect(abs(wider.midX - band.midX) < 1 && abs(wider.midY - band.midY) < 1, "the centre stays")
        #expect(rect.width > view.width && rect.width <= view.width * MapAuthorFlight.maxZoomOut)
        #expect(around.prefix(3).allSatisfy { wider.contains(MapPoint($0.coordinate)) }, "3 of them in")
        #expect(!wider.contains(MapPoint(Self.tokyo.coordinate)))
    }

    /// Too far for a zoom out (past 4 levels): the flight to their most
    /// active group, as before.
    @Test func postsFarAwayStillFly() throws {
        let (view, band) = Self.parisView()
        let decision = MapAuthorFlight.decide(
            posts: [Self.tokyo, Self.post(35.70, 139.70), Self.post(35.65, 139.75)], visible: band,
            size: Self.size, insets: Self.insets, now: Self.now, view: view
        )
        guard case .fly(let rect) = decision else {
            Issue.record("expected a flight, got \(decision)")
            return
        }
        #expect(abs(Self.centre(rect).latitude - 35.68) < 0.1, "flown to Tokyo")
        #expect(MapAuthorFlight.zoomedOut([Self.tokyo], band: band, view: view) == nil)
    }

    /// One post, in view: the camera stays.
    @Test func aLonePostInViewStays() {
        let (view, band) = Self.parisView()
        let decision = MapAuthorFlight.decide(
            posts: [Self.post(48.8566, 2.3522)], visible: band, size: Self.size, insets: Self.insets, now: Self.now,
            view: view
        )
        #expect(decision == .stay)
    }

    // MARK: - The decision

    /// THE TOKYO + PARIS CASE: one post in Tokyo (the newest) and ten in
    /// Paris frames Paris, never the world between them.
    @Test func tokyoAndParisFramesParis() throws {
        let decision = MapAuthorFlight.decide(
            posts: [Self.tokyo] + Self.paris, visible: MapRect(x: 0, y: 0, width: 1, height: 1),
            size: Self.size, insets: Self.insets, now: Self.now
        )
        guard case .fly(let rect) = decision else {
            Issue.record("expected a flight, got \(decision)")
            return
        }
        let centre = Self.centre(rect)
        #expect(abs(centre.latitude - 48.895) < 0.01, "\(centre)")
        #expect(abs(centre.longitude - 2.395) < 0.01, "\(centre)")
        // A frame of a few km, not of the planet.
        #expect(rect.width < MapRect.world.width / 1000)
        for post in Self.paris {
            #expect(rect.contains(MapPoint(post.coordinate)))
        }
        #expect(!rect.contains(MapPoint(Self.tokyo.coordinate)))
    }

    @Test func noPostIsNoFlight() {
        #expect(MapAuthorFlight.decide(
            posts: [], visible: Self.world, size: Self.size, insets: Self.insets, now: Self.now
        ) == .noPosts)
    }

    /// Three posts in view already: the camera stays. A person with only two
    /// posts, both in view, stays too (#2813, the owner 2026-12-10: the
    /// camera moves only when it must); two in view of many are not enough.
    @Test func threeInViewStays() {
        let visible = MapRect(
            x: MapPoint(CLLocationCoordinate2D(latitude: 49.0, longitude: 2.3)).x,
            y: MapPoint(CLLocationCoordinate2D(latitude: 49.0, longitude: 2.3)).y,
            width: 300_000, height: 300_000
        )
        let inView = Self.paris.filter { visible.contains(MapPoint($0.coordinate)) }
        #expect(inView.count >= 3, "the fixture: \(inView.count) in view")
        #expect(MapAuthorFlight.decide(
            posts: Self.paris, visible: visible, size: Self.size, insets: Self.insets, now: Self.now
        ) == .stay)
        let two = Array(inView.prefix(2))
        #expect(MapAuthorFlight.decide(
            posts: two, visible: visible, size: Self.size, insets: Self.insets, now: Self.now
        ) == .stay)
        guard case .fly = MapAuthorFlight.decide(
            posts: two + [Self.tokyo, Self.post(35.70, 139.70)], visible: visible, size: Self.size,
            insets: Self.insets, now: Self.now
        ) else {
            Issue.record("two posts in view of four should still move")
            return
        }
    }

    // MARK: - The groups

    /// Grouped by about 50 km: Paris and Versailles are one, Lyon another.
    @Test func postsGroupWithinFiftyKilometres() {
        let groups = MapAuthorFlight.groups([
            Self.post(48.8566, 2.3522), Self.post(48.8049, 2.1204), Self.post(45.7640, 4.8357)
        ])
        #expect(groups.map(\.count).sorted() == [1, 2])
    }

    /// The most posts in the last 30 days wins over the largest group; with
    /// nothing recent anywhere, the largest.
    @Test func recentActivityBeatsSize() throws {
        let oldParis = (0..<5).map { Self.post(48.85 + Double($0) * 0.01, 2.35, daysAgo: 90) }
        let recentLyon = (0..<2).map { Self.post(45.76 + Double($0) * 0.01, 4.83, daysAgo: 3) }
        let chosen = try #require(MapAuthorFlight.mostActiveGroup(oldParis + recentLyon, now: Self.now))
        #expect(chosen.count == 2 && chosen.allSatisfy { $0.longitude == 4.83 })
        let oldLyon = (0..<2).map { Self.post(45.76 + Double($0) * 0.01, 4.83, daysAgo: 90) }
        let largest = try #require(MapAuthorFlight.mostActiveGroup(oldParis + oldLyon, now: Self.now))
        #expect(largest.count == 5)
    }

    // MARK: - The zoom bounds

    /// Never closer than the street: two posts metres apart frame the street.
    @Test func neverCloserThanTheStreet() {
        let rect = MapAuthorFlight.frame(
            [CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522),
             CLLocationCoordinate2D(latitude: 48.85661, longitude: 2.35221)],
            size: Self.size, insets: Self.insets
        )
        let scale = rect.width / Double(Self.size.width)
        #expect(abs(scale - MapAuthorFlight.scale(atZoom: MapAuthorFlight.streetZoom)) < 1e-9)
    }

    /// A lone post is centred at the city, in the band the chrome leaves.
    @Test func aLonePostIsCentredAtTheCity() {
        let paris = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        let rect = MapAuthorFlight.frame([paris], size: Self.size, insets: Self.insets)
        let scale = rect.width / Double(Self.size.width)
        #expect(abs(scale - MapAuthorFlight.scale(atZoom: MapAuthorFlight.cityZoom)) < 1e-9)
        let centre = Self.centre(rect)
        #expect(abs(centre.latitude - paris.latitude) < 1e-6 && abs(centre.longitude - paris.longitude) < 1e-6)
    }

    /// A place: centred on it at the street.
    @Test func aPlaceIsCentredAtTheStreet() {
        let place = CLLocationCoordinate2D(latitude: 41.3874, longitude: 2.1686)
        let rect = MapAuthorFlight.frame(place: place, size: Self.size, insets: Self.insets)
        #expect(abs(rect.width / Double(Self.size.width) - MapAuthorFlight.scale(atZoom: 16.5)) < 1e-9)
        let centre = Self.centre(rect)
        #expect(abs(centre.latitude - place.latitude) < 1e-6 && abs(centre.longitude - place.longitude) < 1e-6)
    }

    /// The street and city stops are the edge zoom's own.
    @Test func theBoundsAreTheEdgeZoomStops() {
        let stops = Dictionary(uniqueKeysWithValues: MapEdgeZoomScale.stops.map { ($0.name, $0.zoom) })
        #expect(stops["Street"] == MapAuthorFlight.streetZoom)
        #expect(stops["City"] == MapAuthorFlight.cityZoom)
    }
}
