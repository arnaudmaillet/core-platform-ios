import CoreLocation
import DesignSystem
import UIKit

// Seams, not walls (#2927, `-map-mvp`): no up-to-date card anywhere. When a
// step, a pan or a far cut (#2923, #2926's close) brings the map to rest in
// a new neighbourhood or city, its name shows once near the top of the stage
// (`MapSeam.mapRest`), at most one every 5 s (`MapSeamClock`). The reader's
// own seams are `MapsViewController+MVPReader`'s.

extension MapsViewController {
    /// Where the map's title rides: just under the top of the safe area.
    static let mapSeamTop: CGFloat = Spacing.sm

    /// The map's title, once (`configureMapView`). Nothing with the flag off.
    func installSeams() {
        guard MapFlags.mvp else { return }
        let title = MapSeamTitleView()
        title.pin(in: view, top: Self.mapSeamTop)
        // Over the map, under the bars.
        view.insertSubview(title, belowSubview: barsStack)
        mvp.mapSeamTitle = title
    }

    /// The map rests (`canvasDidRest`): where its centre is, named.
    func seamMapRested() {
        guard MapFlags.mvp, let namer = mvp.areaNamer, let mapbox = canvas as? MapboxCanvas else { return }
        let state = mapbox.map.cameraState
        let centre = state.center
        let zoom = Double(state.zoom)
        mvp.seamAsk += 1
        let ask = mvp.seamAsk
        Task { [weak self] in
            let area = await namer.area(at: centre)
            guard let self, ask == mvp.seamAsk, let area else { return }
            mapRested(in: area, zoom: zoom)
        }
    }

    private func mapRested(in area: MapArea, zoom: Double) {
        #if DEBUG
        print("MAPMVP area \(area.neighbourhood ?? "-") / \(area.city ?? "-") z=\(Int(zoom))")
        #endif
        let rest = MapSeam.mapRest(from: mvp.mapArea, to: area, zoom: zoom)
        mvp.mapArea = rest.now
        guard let title = rest.title else { return }
        usageSeam()
        mvp.mapSeamDue?.cancel()
        switch mvp.mapClock.offer(title, now: Date()) {
        case .show:
            mvp.mapSeamTitle?.show(title)
        case .wait(let until):
            // The last one only, when the window opens.
            let work = DispatchWorkItem { [weak self] in
                guard let self, let due = mvp.mapClock.due(now: Date()) else { return }
                mvp.mapSeamTitle?.show(due)
            }
            mvp.mapSeamDue = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, until.timeIntervalSinceNow), execute: work)
        }
    }
}
