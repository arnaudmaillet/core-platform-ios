import CoreLocation
import Foundation
import simd
import Testing
@testable import Maps

/// The faces through a tilted camera (#2668, part 2, `-map-zoom-tilt`): the
/// Metal layer (#2628) and the placement (#2627) were built on a flat camera.
/// A pitched camera is built here as Mapbox frames one — its vertical field
/// of view, the camera at the centre's distance, tilted south of it — and the
/// faces' projection is held to a pinhole camera computed directly. (On the
/// simulator, `-map-zoom-tilt-run` holds it to Mapbox's own `point(for:)`.)
struct MapFacesTiltTests {
    static let paris = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)

    /// The camera, in world pixels (x east, y south, z up): `distance` from
    /// the centre, tilted `pitch` degrees from straight down.
    struct Pinhole {
        let width: Double
        let height: Double
        let worldSize: Double
        let eye: SIMD3<Double>
        let right = SIMD3<Double>(1, 0, 0)
        let up: SIMD3<Double>
        let forward: SIMD3<Double>
        let focal: Double

        init(centre: CLLocationCoordinate2D, zoom: Double, pitch: Double, width: Double, height: Double) {
            self.width = width
            self.height = height
            worldSize = 512 * pow(2, zoom)
            let merc = MapFacesGeo.mercator(centre)
            let angle = pitch * .pi / 180
            // Mapbox's: the view's height seen through 36.87° from the centre.
            focal = 0.5 / tan(MapboxCameraMath.fieldOfView * .pi / 360) * height
            eye = SIMD3(merc.x * worldSize, merc.y * worldSize + focal * sin(angle), focal * cos(angle))
            up = SIMD3(0, -cos(angle), sin(angle))
            forward = SIMD3(0, -sin(angle), -cos(angle))
        }

        /// Where `coordinate` lands, and its depth along the view.
        func project(_ coordinate: CLLocationCoordinate2D) -> (point: CGPoint, depth: Double) {
            let merc = MapFacesGeo.mercator(coordinate)
            let ray = SIMD3(merc.x * worldSize, merc.y * worldSize, 0) - eye
            let depth = simd_dot(ray, forward)
            return (
                CGPoint(
                    x: width / 2 + focal * simd_dot(ray, right) / depth,
                    y: height / 2 - focal * simd_dot(ray, up) / depth
                ),
                depth
            )
        }

        /// The same camera as Mapbox hands a custom layer: one matrix from
        /// world pixels to clip space.
        var projection: simd_double4x4 {
            let kx = focal / (width / 2)
            let ky = focal / (height / 2)
            return simd_double4x4(rows: [
                SIMD4(right * kx, -kx * simd_dot(right, eye)),
                SIMD4(up * ky, -ky * simd_dot(up, eye)),
                SIMD4(0, 0, 0, 0),
                SIMD4(forward, -simd_dot(forward, eye)),
            ])
        }
    }

    static func frame(
        pitch: Double, zoom: Double = 16.5, width: Double = 430, height: Double = 932,
        centre: CLLocationCoordinate2D = paris
    ) -> (frame: MapFacesFrame, camera: Pinhole) {
        let camera = Pinhole(centre: centre, zoom: zoom, pitch: pitch, width: width, height: height)
        let frame = MapFacesFrame(
            width: width, height: height, zoom: zoom, latitude: centre.latitude, longitude: centre.longitude,
            bearing: 0, projection: camera.projection, transition: matrix_identity_double4x4,
            model: matrix_identity_double4x4, phase: 0, pitch: pitch
        )
        return (frame, camera)
    }

    static func offset(_ north: Double, _ east: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: paris.latitude + north, longitude: paris.longitude + east)
    }

    static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> Double {
        Double(hypot(lhs.x - rhs.x, lhs.y - rhs.y))
    }

    /// A face's anchor lands where the camera sees its coordinate, flat or
    /// tilted: glued to its spot.
    @Test(arguments: [0.0, 20, 45])
    func aFaceLandsWhereTheTiltedCameraSeesItsSpot(pitch: Double) {
        let (frame, camera) = Self.frame(pitch: pitch)
        for (north, east) in [(0.0, 0.0), (0.002, -0.001), (0.004, 0.003), (-0.0015, 0.002), (0.0008, -0.0025)] {
            let spot = Self.offset(north, east)
            let projected = frame.project(MapFaceAnchor(spot))
            #expect(Self.distance(projected.point, camera.project(spot).point) < 1e-6)
            #expect(projected.visibility == 1)
        }
        #expect(Self.distance(frame.project(MapFaceAnchor(Self.paris)).point, CGPoint(x: 215, y: 466)) < 1e-6)
    }

    /// Upright billboards, smaller in the distance: half the perspective
    /// (Mapbox's symbols' rule), never bigger than flat; all 1 when flat.
    @Test func farFacesAreSmallerAndNoneIsBiggerThanFlat() {
        let (tilted, camera) = Self.frame(pitch: 45)
        let far = tilted.project(MapFaceAnchor(Self.offset(0.004, 0)))
        let centre = tilted.project(MapFaceAnchor(Self.paris))
        let near = tilted.project(MapFaceAnchor(Self.offset(-0.0015, 0)))
        #expect(far.point.y < 466 && near.point.y > 466)
        #expect(far.scale < 0.95 && far.scale >= 0.5)
        #expect(abs(centre.scale - 1) < 1e-9)
        #expect(near.scale == 1)
        let expected = 0.5 + 0.5 * camera.project(Self.paris).depth / camera.project(Self.offset(0.004, 0)).depth
        #expect(abs(far.scale - expected) < 1e-9)
        let (flat, _) = Self.frame(pitch: 0)
        #expect(flat.project(MapFaceAnchor(Self.offset(0.004, 0))).scale == 1)
        #expect(!flat.isPerspective && tilted.isPerspective)
    }

    /// The shader's floats agree with the CPU through the tilted camera: the
    /// point within half a point, the size within a thousandth.
    @Test(arguments: [16.5, 19.0])
    func theShaderAgreesThroughTheTilt(zoom: Double) {
        let (frame, _) = Self.frame(pitch: 45, zoom: zoom)
        let uniforms = frame.uniforms(pixelsPerPoint: 3, cellUV: MapFacesAtlas.cellUV, cellsPerRow: 14, cellsPerPage: 196)
        #expect(uniforms.tilt.x == 1)
        for (north, east) in [(0.0, 0.0), (0.0006, 0.0004), (0.0011, -0.0003), (-0.0003, 0.0002)] {
            let spot = Self.offset(north, east)
            let cpu = frame.project(MapFaceAnchor(spot))
            let instance = MapFacesProjectionTests.instance(spot)
            let gpu = MapFacesShaderMath.project(instance, uniforms)
            #expect(Self.distance(cpu.point, gpu.point) < 0.5, "zoom \(zoom): \(cpu.point) vs \(gpu.point)")
            #expect(abs(Double(MapFacesShaderMath.scale(instance, uniforms)) - cpu.scale) < 1e-3)
        }
        // Flat: the shader leaves every face its size.
        let (flat, _) = Self.frame(pitch: 0, zoom: zoom)
        let flatUniforms = flat.uniforms(pixelsPerPoint: 3, cellUV: MapFacesAtlas.cellUV, cellsPerRow: 14, cellsPerPage: 196)
        #expect(flatUniforms.tilt.x == 0)
        #expect(MapFacesShaderMath.scale(MapFacesProjectionTests.instance(Self.offset(0.001, 0)), flatUniforms) == 1)
    }

    /// Behind the camera nothing is drawn or placed.
    @Test func aSpotBehindTheTiltedCameraIsHidden() {
        let (frame, camera) = Self.frame(pitch: 45)
        let behind = Self.offset(-0.03, 0)
        #expect(camera.project(behind).depth < 0)
        #expect(frame.project(MapFaceAnchor(behind)).visibility == 0)
        #expect(frame.placed(MapFaceAnchor(behind)) == nil)
        #expect(frame.screenPoint(MapFaceAnchor(behind)) == nil)
    }

    /// 45° shows no sky under the top bar: the top corners' rays still meet
    /// the ground, on an iPhone SE's screen and a Pro Max's. Past the
    /// horizon (75°) they would not.
    @Test(arguments: [(375.0, 667.0), (440.0, 956.0)])
    func fortyFiveDegreesKeepsTheTopOnTheGround(size: (Double, Double)) {
        let (tilted, _) = Self.frame(pitch: MapZoomTilt.maxPitch, width: size.0, height: size.1)
        #expect(tilted.groundRect() != nil)
        let (steep, _) = Self.frame(pitch: 75, width: size.0, height: size.1)
        #expect(steep.groundRect() == nil)
    }

    /// The placement's region on a tilted camera reaches the far ground: the
    /// flat rect at the centre's scale and well past it toward the top.
    @Test func theGroundRectCoversTheTrapezoid() throws {
        let (flat, _) = Self.frame(pitch: 0)
        let flatRect = try #require(flat.groundRect())
        let expected = MapboxCameraMath.visibleRect(
            center: Self.paris, zoom: 16.5, size: CGSize(width: 430, height: 932)
        )
        #expect(abs(flatRect.width - expected.width) / expected.width < 1e-6)
        #expect(abs(flatRect.height - expected.height) / expected.height < 1e-6)
        let (tilted, _) = Self.frame(pitch: 45)
        let rect = try #require(tilted.groundRect())
        #expect(rect.minY < flatRect.minY - flatRect.height * 0.2)
        #expect(rect.width > flatRect.width * 1.2)
        // Every spot the tilted screen shows is inside it.
        for (north, east) in [(0.004, 0.004), (0.003, -0.004), (-0.001, 0.0008)] {
            let spot = Self.offset(north, east)
            let point = tilted.project(MapFaceAnchor(spot)).point
            guard point.x >= 0, point.x <= 430, point.y >= 0, point.y <= 932 else { continue }
            #expect(rect.contains(MapPoint(spot)))
        }
    }

    /// Placed through the tilted camera, at each face's size where it lands:
    /// no two faces overlap as drawn, and the far ones pack smaller.
    @Test func thePlacementPacksTheDistanceWithNoOverlap() {
        let (frame, _) = Self.frame(pitch: 45, zoom: 14.5)
        let centre = MapPoint(Self.paris)
        let candidates = PlacementFixtures.field(count: 600, centre: centre, spread: 60_000, seed: 2668)
        let index = PlacementIndex(candidates)
        let projection = PlacementProjection(placing: { anchor in
            frame.placed(MapFaceAnchor(anchor.coordinate)).map {
                PlacementProjection.Placed(point: $0.point, scale: $0.scale)
            }
        })
        let region = PlacementRegion.covering(visible: frame.groundRect() ?? .world, overscan: 0.25)
        let layout = PlacementEngine.layout(PlacementSnapshot(index: index, region: region, projection: projection))
        let config = PlacementConfig.default
        var circles: [PlacedCircle] = []
        var farScales: [Double] = []
        for entry in layout.entries {
            guard let slot = index.slot(of: entry.id), let placed = projection.placed(index.candidates[slot].anchor)
            else { continue }
            circles.append(PlacedCircle(
                id: entry.id, x: placed.point.x + entry.offset.dx, y: placed.point.y + entry.offset.dy,
                radius: config.radius(of: entry.tier) * placed.scale
            ))
            if placed.point.y < 200 { farScales.append(placed.scale) }
        }
        #expect(circles.count > 20)
        #expect(PlacementFixtures.worstOverlap(circles).depth <= 1e-6)
        #expect(!farScales.isEmpty && farScales.allSatisfy { $0 < 1 })
    }

    /// At scale 1 everywhere the pass is the flat one, to the bit.
    @Test func atScaleOneThePassIsTheFlatOne() {
        let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 13)
        let candidates = PlacementFixtures.field(count: 400, centre: PlacementFixtures.paris, spread: 40_000, seed: 7)
        let index = PlacementIndex(candidates)
        let flat = camera.projection
        let scaled = PlacementProjection(placing: { anchor in
            flat.screenPoint(anchor).map { PlacementProjection.Placed(point: $0, scale: 1) }
        })
        let before = PlacementEngine.layout(PlacementSnapshot(index: index, region: camera.region(), projection: flat))
        let after = PlacementEngine.layout(PlacementSnapshot(index: index, region: camera.region(), projection: scaled))
        #expect(before == after)
        #expect(!before.entries.isEmpty)
    }

    /// A tilted camera moving reruns the pass (its pans change screen
    /// distances); a flat pan still reuses the last layout.
    @Test func aMovingTiltedCameraRerunsThePass() {
        let visible = MapRect(x: 100, y: 100, width: 10, height: 10)
        let config = PlacementConfig.default
        let last = PlacementRun(
            camera: PlacementCamera(zoom: 16, visible: visible, isGlobe: false, isMoving: true, time: 0, isTilted: true),
            region: MapRect(x: 0, y: 0, width: 1000, height: 1000), dataVersion: 1
        )
        let soon = PlacementCamera(zoom: 16, visible: visible, isGlobe: false, isMoving: true, time: 0.05, isTilted: true)
        let later = PlacementCamera(
            zoom: 16, visible: visible, isGlobe: false, isMoving: true, time: config.globeInterval, isTilted: true
        )
        let rest = PlacementCamera(zoom: 16, visible: visible, isGlobe: false, isMoving: false, time: 1, isTilted: true)
        #expect(PlacementSchedule.decide(last: last, camera: soon, dataVersion: 1, featuredID: nil) == .reuse)
        #expect(PlacementSchedule.decide(last: last, camera: later, dataVersion: 1, featuredID: nil) == .run(.tiltTick))
        #expect(PlacementSchedule.decide(last: last, camera: rest, dataVersion: 1, featuredID: nil) == .run(.atRest))
        var flatLast = last
        flatLast.camera.isTilted = false
        var flatLater = later
        flatLater.isTilted = false
        #expect(PlacementSchedule.decide(last: flatLast, camera: flatLater, dataVersion: 1, featuredID: nil) == .reuse)
        #expect(
            PlacementSchedule.decide(last: flatLast, camera: later, dataVersion: 1, featuredID: nil)
                == .run(.projectionChanged)
        )
    }

    /// The layout model's slots — what the taps, VoiceOver and the hero read
    /// — are as drawn: smaller in the distance.
    @Test @MainActor func theSlotsAreTheDrawnSizes() {
        var model = MapFacesModel(reduceMotion: true)
        model.upsert(
            id: "far", coordinate: Self.offset(0.004, 0), priority: PlacementPriority(rank: .rest, score: 1),
            isLocked: false, shape: .circle
        )
        model.setPicture(cell: 0, for: "far", at: 0)
        model.apply(
            PlacementLayout(
                entries: [PlacementEntry(id: "far", tier: .large, offset: .zero)],
                region: .world, considered: 1
            ),
            at: 0
        )
        model.step(at: 10)
        let (frame, _) = Self.frame(pitch: 45)
        let flatSlots = model.slots { frame.screenPoint($0) }
        let tiltedSlots = model.slots(placing: { frame.placed($0) })
        let scale = frame.project(MapFaceAnchor(Self.offset(0.004, 0))).scale
        #expect(flatSlots.count == 1 && tiltedSlots.count == 1)
        if let flatSlot = flatSlots.first, let tiltedSlot = tiltedSlots.first {
            #expect(abs(tiltedSlot.radius - flatSlot.radius * scale) < 1e-9)
            #expect(tiltedSlot.centre == flatSlot.centre)
        }
    }
}
