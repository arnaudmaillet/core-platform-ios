import Foundation
import Testing
@testable import Maps

// Seams, not walls (#2927, `-map-mvp`): the map names a new neighbourhood
// once as it comes to rest in it, a new city after a far cut; no up-to-date
// card is left to show.

struct MapMapSeamTests {
    let montmartre = MapArea(neighbourhood: "Montmartre", city: "Paris")
    let pigalle = MapArea(neighbourhood: "Pigalle", city: "Paris")
    let lyon = MapArea(neighbourhood: "Croix-Rousse", city: "Lyon")

    /// Stepping into a new neighbourhood names it once; resting in it again
    /// names nothing.
    @Test func steppingIntoANeighbourhoodNamesItOnce() {
        let first = MapSeam.mapRest(from: nil, to: pigalle, zoom: 14)
        #expect(first.title == nil && first.now == pigalle)
        let crossed = MapSeam.mapRest(from: first.now, to: montmartre, zoom: 14)
        #expect(crossed.title == "Montmartre")
        let stayed = MapSeam.mapRest(from: crossed.now, to: montmartre, zoom: 14.5)
        #expect(stayed.title == nil)
    }

    /// A far cut into another city shows the city's name.
    @Test func aFarCutShowsTheDestinationsName() {
        #expect(MapSeam.mapRest(from: montmartre, to: lyon, zoom: 14).title == "Lyon")
    }

    /// Too wide for a neighbourhood: nothing named, and the last one kept —
    /// zooming out and back in where you were is not a crossing.
    @Test func aWideZoomNamesNoNeighbourhoodAndKeepsTheLast() {
        let wide = MapSeam.mapRest(from: montmartre, to: pigalle, zoom: 10)
        #expect(wide.title == nil && wide.now == montmartre)
        #expect(MapSeam.mapRest(from: wide.now, to: montmartre, zoom: 14).title == nil)
        // Too wide for a city too.
        #expect(MapSeam.mapRest(from: montmartre, to: lyon, zoom: 6).title == nil)
    }

    /// A place the namer could not name keeps the last.
    @Test func anUnnamedRestKeepsTheLastPlace() {
        let park = MapArea(neighbourhood: nil, city: "Paris")
        let rest = MapSeam.mapRest(from: montmartre, to: park, zoom: 15)
        #expect(rest.title == nil && rest.now == montmartre)
    }
}
