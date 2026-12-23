import CoreModels
import Foundation
import Testing
@testable import Maps

/// A place's count covers the posts the map shows (#3103): the recent
/// window's, or the wider period a quiet view reached (#2980).
@MainActor
struct MapPlaceCountsPeriodTests {
    private struct Tiles: GeoDiscoveryProviding {
        let period: TimeInterval?

        func queryTile(_ viewport: MapViewport, filter: MapFilter?) async throws -> TileResult {
            var result = TileResult(pins: [], tileCount: 1)
            result.period = period
            return result
        }
    }

    @Test(arguments: [nil, 48 * 3600, 7 * 24 * 3600] as [TimeInterval?])
    func theCountReachesAsFarBackAsTheMap(period: TimeInterval?) async {
        let viewModel = MapsViewModel(repository: Tiles(period: period))
        let opened = viewModel.window.openedAt
        #expect(viewModel.shownSince == opened.addingTimeInterval(-MapRecentWindow.length), "before any answer")
        await withCheckedContinuation { continuation in
            viewModel.onAnswered = { continuation.resume() }
            viewModel.viewportChanged(MapViewport.make(
                centerLat: 45, centerLng: 4, latitudeSpan: 8, longitudeSpan: 8
            ))
        }
        #expect(viewModel.shownSince == opened.addingTimeInterval(-(period ?? MapRecentWindow.length)))
    }
}
