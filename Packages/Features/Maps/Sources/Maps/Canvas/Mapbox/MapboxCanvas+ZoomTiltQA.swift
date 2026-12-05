#if DEBUG
import CoreLocation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

extension LaunchArgument {
    /// `-map-zoom-tilt-run [edge]`: the zoom tilt's unattended run (#2668,
    /// part 2) — City, a zoom to Street (an ease, or the edge zoom's scripted
    /// thumb with `edge`), a pan at Street, a flight, a zoom back out — with
    /// one `MAPTILT` line at each stop and, with the packed faces, one
    /// `MAPFACES phase` line per move. Run with and without `-map-zoom-tilt`:
    /// flat against tilted.
    static let mapZoomTiltRun = LaunchArgument("-map-zoom-tilt-run")
}

/// The zoom tilt's instrument (#2668): what the simulator's films and the
/// budget read. Its lines start with `MAPTILT`.
extension MapboxCanvas {
    func startZoomTiltQAIfAsked() {
        guard LaunchArgument.mapZoomTiltRun.isPassed() else { return }
        // A street's crowd of synthetic faces round the run's spot: the mock's
        // posts and `-map-faces-synthetic` are a few per Street view.
        do {
            var generator = MapFacesSeededGenerator(seed: 2668)
            for number in 0..<400 {
                let coordinate = CLLocationCoordinate2D(
                    latitude: Self.facesParis.latitude + (generator.unit() - 0.3) * 0.016,
                    longitude: Self.facesParis.longitude + (generator.unit() - 0.5) * 0.016
                )
                faces.addSynthetic(
                    id: "tilt:\(number)", coordinate: coordinate, likes: Double(400 - number), number: number
                )
            }
        }
        let throughEdge = LaunchArgument.mapZoomTiltRun.value() == "edge"
        Task { @MainActor [weak self] in await self?.runZoomTilt(throughEdge: throughEdge) }
    }

    private func runZoomTilt(throughEdge: Bool) async {
        await pause(6)
        let paris = Self.facesParis
        camera(paris, zoom: 10.5, .instant)
        await pause(4)
        logTilt("city")
        if throughEdge, let edgeZoom {
            // City → Street: six levels, 240 pt of thumb.
            await phase("edge-zoom", seconds: 11) { await edgeZoom.playDemo(outward: false, points: 240) }
        } else {
            await phase("zoom-in", seconds: 6) { [weak self] in
                self?.camera(paris, zoom: 16.5, .ease(duration: 4, curve: .easeInOut))
            }
        }
        logTilt("street")
        await phase("street-pan", seconds: 4.5) { [weak self] in
            let east = CLLocationCoordinate2D(latitude: paris.latitude + 0.002, longitude: paris.longitude + 0.004)
            self?.camera(east, zoom: 16.5, .ease(duration: 2, curve: .easeInOut))
            await self?.pause(2.2)
            self?.camera(paris, zoom: 16.5, .ease(duration: 2, curve: .easeInOut))
        }
        logTilt("street-pan")
        await phase("street-rest", seconds: 3) {}
        let louvre = CLLocationCoordinate2D(latitude: 48.8606, longitude: 2.3376)
        await phase("fly", seconds: 4) { [weak self] in self?.camera(louvre, zoom: 16.5, .fly(duration: 3)) }
        logTilt("fly")
        await phase("zoom-out", seconds: 4) { [weak self] in
            self?.camera(paris, zoom: 12, .ease(duration: 2.5, curve: .easeInOut))
        }
        logTilt("out")
        print("MAPTILT run done")
    }

    /// One stop: the camera against the rule, the 3D objects, and the faces
    /// through the tilted camera — the largest gap between where a face's
    /// anchor is drawn and where Mapbox projects its coordinate, the faces
    /// overlapping, the faces drawn behind the horizon, their sizes, and
    /// whether the top of the screen still looks at the ground.
    private func logTilt(_ step: String) {
        let state = map.cameraState
        let zoom = Double(state.zoom)
        let pitch = Double(state.pitch)
        let expected = zoomTilt == nil ? 0 : MapZoomTilt.pitch(atZoom: zoom)
        var facesColumns = ""
        if let frame = faces.freshFrame(state) {
            let slots = faces.model.slots(placing: { frame.placed($0) })
            var gap = 0.0
            var behind = 0
            var smallest = 1.0
            for record in faces.model.records.values where faces.model.isDrawn(record) && record.tier != nil {
                let projected = frame.project(record.anchor)
                if projected.visibility < 0.01 { behind += 1 }
                guard mapView.bounds.contains(projected.point) else { continue }
                let mapbox = mapView.convert(map.point(for: record.coordinate), to: container)
                gap = max(gap, Double(hypot(mapbox.x - projected.point.x, mapbox.y - projected.point.y)))
                smallest = min(smallest, projected.scale)
            }
            facesColumns = String(
                format: " faces=%d dots=%d anchor_gap_max_pt=%.3f overlaps=%d covered=%d behind_drawn=%d "
                    + "scale_min=%.3f ground_top=%d",
                slots.count { !$0.isDot }, slots.count { $0.isDot }, gap,
                MapFacesQA.overlaps(slots.filter { !$0.isDot }), MapFacesQA.coveredCentres(slots), behind, smallest,
                frame.groundRect() != nil || !frame.isPerspective ? 1 : 0
            )
        } else if let last = faces.lastFrame {
            facesColumns = String(
                format: " faces=stale frame_zoom=%.6f frame_pitch=%.6f frame_lat=%.8f",
                last.zoom, last.pitch, last.latitude
            )
        }
        print(String(
            format: "MAPTILT step=%@ zoom=%.2f pitch=%.4f expected=%.2f objects=%@ level=%@ corrections=%d%@",
            step, zoom, pitch, expected, zoomTilt?.objectsShown.map { $0 ? "on" : "off" } ?? "none",
            style.threeD.rawValue,
            zoomTilt?.corrections ?? 0, facesColumns
        ))
    }
}
#endif
