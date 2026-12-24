import CoreGraphics
import CoreLocation
import Foundation
@testable import Maps
import Testing

/// A post its author has just published into a full city (#3161, for #3108):
/// it takes a seat at once, at the same scale, and moves nobody else.
struct PlacementRingNewPostTests {
    private typealias Field = PlacementRingField

    private static let paris = Field.City(id: "c", x: 300, y: 300, posts: 40, loaded: 9, authors: 9)

    private static func ids(_ layout: PlacementLayout) -> Set<String> { Set(layout.entries.map(\.id)) }

    @Test func itTakesTheLeastRankedSeatAndMovesNoOther() throws {
        var field = Field(cities: [Self.paris])
        let first = field.layout()
        #expect(Self.ids(first) == ["c-0", "c-1", "c-2", "c-3"])
        field.published = [Field.Published(id: "new", city: "c")]
        let after = field.layout(after: first)
        #expect(Self.ids(after) == ["new", "c-0", "c-1", "c-2"])
        for entry in first.entries {
            let now = after.entries.first { $0.id == (entry.id == "c-3" ? "new" : entry.id) }
            let offset = try #require(now?.offset)
            #expect(abs(offset.dx - entry.offset.dx) < 1e-6 && abs(offset.dy - entry.offset.dy) < 1e-6, "\(entry.id)")
        }
        // Then it is a face like the others: kept, and nothing moves.
        #expect(field.layout(after: after).entries == after.entries)
        // The one that gave its seat is a tap away.
        #expect(after.groups["new"]?.contains("c-3") == true)
    }

    /// Every ordinary key is under the step, the most liked post's included.
    @Test func noOrdinaryPostTakesASeat() {
        let most = MapboxMarkerFeature.sortKey(isLocked: false, likes: .max)
        #expect(!PlacementPriority(rank: .rest, score: most).takesSeat)
        #expect(PlacementPriority(rank: .rest, score: PlacementPriority.takesSeatScore).takesSeat)
        var field = Field(cities: [Self.paris])
        let first = field.layout()
        field.published = [Field.Published(id: "liked", city: "c", score: most)]
        #expect(Self.ids(field.layout(after: first)) == Self.ids(first))
    }

    /// Two in a row by the same person: the newest, one post an author still.
    @Test func theNewestOfItsAuthorTakesTheSeatOfTheOneBefore() {
        var field = Field(cities: [Self.paris])
        let first = field.layout()
        field.published = [Field.Published(id: "one", city: "c")]
        let one = field.layout(after: first)
        let newest = PlacementPriority.takesSeatScore + 1_000_000
        field.published.append(Field.Published(id: "two", city: "c", score: newest))
        #expect(Self.ids(field.layout(after: one)) == ["two", "c-0", "c-1", "c-2"])
        // By two people: a seat each, the two least ranked give theirs.
        field.published[1] = Field.Published(id: "two", city: "c", author: "you")
        #expect(Self.ids(field.layout(after: first)) == ["one", "two", "c-0", "c-1"])
    }

    /// A city showing one face shows the new one; a city by the sea, whose
    /// ring has fewer spots, too.
    @Test func itIsSeenWhereTheCityShowsFewerFaces() {
        var field = Field(cities: [
            Field.City(id: "big", x: 300, y: 300, posts: 900), Field.City(id: "c", x: 430, y: 300, posts: 40),
        ])
        let first = field.layout()
        #expect(field.states(first)["c"] == .face)
        field.published = [Field.Published(id: "new", city: "c")]
        let after = field.layout(after: first)
        #expect(field.states(after)["c"] == .face && Self.ids(after).contains("new"))

        var brest = Field(cities: [Field.City(id: "c", x: 134_000_000, y: 92_000_000, posts: 40)])
        brest.origin = CGPoint(x: 133_999_600, y: 91_999_600)
        let west = MapPoint(x: 134_000_000 - 5, y: 0).coordinate.longitude
        brest.land = { _ in { $0.longitude > west } }
        let shore = brest.layout()
        #expect(shore.entries.count < 4)
        brest.published = [Field.Published(id: "new", city: "c")]
        let later = brest.layout(after: shore)
        #expect(later.entries.count == shore.entries.count && Self.ids(later).contains("new"))
        #expect(Self.ids(later).subtracting(["new"]).isSubset(of: Self.ids(shore)))
        // As many posts in hand as the ring has spots, a seat still free: the
        // new one takes it, and a spot.
        brest.published = []
        brest.cities[0].loaded = shore.entries.count
        let few = brest.layout()
        brest.published = [Field.Published(id: "new", city: "c")]
        #expect(Self.ids(brest.layout(after: few)).contains("new"))
    }

    /// A face heard meanwhile stays drawn, and so does the new one.
    @Test func aHeardFaceAndTheNewOneAreBothDrawn() {
        var field = Field(cities: [Self.paris])
        let first = field.layouts()
        field.published = [Field.Published(id: "new", city: "c")]
        for heard in ["c-0", "c-3", "c-7"] {
            let shown = field.layouts(after: first.resting, focus: heard).shown
            #expect(shown.entries.count == 4 && Self.ids(shown).isSuperset(of: ["new", heard]), "\(heard)")
        }
    }
}
