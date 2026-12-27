import DesignSystem
import MediaCore
import Testing
import UIKit
@testable import Maps

/// The first frame that shows the map (#3196), pure.
struct MapFirstFrameTests {
    private func shows(_ first: MapFirstFrame, full: Bool = false, style: Bool = true, camera: Bool = true) -> Bool {
        first.shows(isFull: full, isStyleLoaded: style, isCameraSet: camera)
    }

    @Test func itWaitsForTheGroundsTiles() {
        var first = MapFirstFrame()
        #expect(!shows(first))
        first.tileCame(source: "composite", allIn: false)
        for overlay in MapFirstFrame.overlays { first.tileCame(source: overlay, allIn: true) }
        #expect(!shows(first), "the borders and the names are not the ground")
        first.tileCame(source: "composite", allIn: true)
        #expect(shows(first))
        #expect(!shows(first, style: false) && !shows(first, camera: false))
    }

    /// Mapbox's own word is enough, and a map with no tiles to come waits for
    /// none.
    @Test func aFullFrameOrAMapWithoutTilesIsEnough() {
        #expect(shows(MapFirstFrame(), full: true))
        #expect(shows(MapFirstFrame(awaitsTiles: false)))
        #expect(!shows(MapFirstFrame(awaitsTiles: false), camera: false))
    }
}

/// The map coming in at a launch (#3196): veiled until its first whole frame,
/// never for good.
@MainActor
struct MapLaunchArrivalTests {
    private let clock = ManualLoadingClock()

    private func waiting() -> (MapLaunchArrival, FakeMapCanvas) {
        let canvas = FakeMapCanvas()
        canvas.drawsLater = true
        let arrival = MapLaunchArrival(clock: clock.clock)
        arrival.cover(canvas)
        return (arrival, canvas)
    }

    private func loader(in canvas: FakeMapCanvas) -> AppLoaderView? {
        canvas.view.subviews.first?.subviews.compactMap { $0 as? AppLoaderView }.first
    }

    /// In time, the veil goes at once: the launch screen's fade is the only one.
    @Test func aMapDrawnInTimeIsThereAtOnce() {
        let (arrival, canvas) = waiting()
        var ready = 0
        arrival.whenReady { ready += 1 }
        #expect(arrival.isWaiting && ready == 0 && canvas.view.subviews.count == 1)
        clock.advance(LaunchCurtain.longestHold / 2)
        canvas.draw()
        #expect(ready == 1)
        #expect(!arrival.isWaiting)
        #expect(canvas.view.subviews.isEmpty)
        // Asked again, it answers at once; drawn again, it says nothing more.
        arrival.whenReady { ready += 1 }
        canvas.draw()
        clock.advance(MapLaunchArrival.longest)
        #expect(ready == 2)
    }

    /// Past the launch screen's hold, a loader; no sooner.
    @Test func aLateMapShowsALoader() {
        let (arrival, canvas) = waiting()
        clock.advance(LaunchCurtain.longestHold - 0.01)
        #expect(loader(in: canvas)?.isAnimating == false)
        clock.advance(0.02)
        #expect(loader(in: canvas)?.isAnimating == true)
        clock.advance(LoadingTiming.minimum)
        canvas.draw()
        #expect(!arrival.isWaiting)
    }

    /// Offline with nothing kept, no whole frame ever comes.
    @Test func aMapNeverDrawnIsNotCoveredForGood() {
        let (arrival, _) = waiting()
        clock.advance(MapLaunchArrival.longest + LoadingTiming.minimum)
        #expect(!arrival.isWaiting)
    }

    /// The launch went on to another screen: it does not wait for the map.
    @Test func leavingTheMapFreesTheLaunchScreen() {
        let (arrival, canvas) = waiting()
        var ready = 0
        arrival.whenReady { ready += 1 }
        arrival.leave()
        #expect(ready == 1 && arrival.isWaiting)
        canvas.draw()
        #expect(ready == 1 && !arrival.isWaiting)
    }
}
