import CoreLocation
import Foundation
@preconcurrency import MapboxMaps
import simd
import Testing
@testable import Maps

/// The faces' projection (#2628): the CPU twin of the vertex shader, on
/// fixture cameras — the flat map at every zoom, a perspective camera, the
/// globe and its horizon — and the shader's own float arithmetic held to it
/// within half a point.
struct MapFacesProjectionTests {
    /// A flat camera over `centre` at `zoom` on a phone-sized view: the
    /// projection maps world pixels to clip space, centred.
    static func flatFrame(
        centre: CLLocationCoordinate2D, zoom: Double, width: Double = 430, height: Double = 932
    ) -> MapFacesFrame {
        let worldSize = 512 * pow(2, zoom)
        let merc = MapFacesGeo.mercator(centre)
        let cx = merc.x * worldSize
        let cy = merc.y * worldSize
        let projection = simd_double4x4(columns: (
            SIMD4(2 / width, 0, 0, 0), SIMD4(0, -2 / height, 0, 0), SIMD4(0, 0, 1, 0),
            SIMD4(-2 * cx / width, 2 * cy / height, 0, 1)
        ))
        return MapFacesFrame(
            width: width, height: height, zoom: zoom, latitude: centre.latitude, longitude: centre.longitude,
            bearing: 0, projection: projection, transition: matrix_identity_double4x4,
            model: matrix_identity_double4x4, phase: 0
        )
    }

    /// The globe seen from `distance` ECEF units in front of `centre`, through
    /// a perspective of 36.87° (`phase` 1).
    static func globeFrame(centre: CLLocationCoordinate2D, distance: Double, phase: Double = 1) -> MapFacesFrame {
        let width = 430.0
        let height = 932.0
        let eye = simd_normalize(MapFacesGeo.ecef(centre))
        // A view looking from eye × (R + distance) toward the globe's centre.
        let forward = -eye
        let up0 = SIMD3<Double>(0, -1, 0)
        let right = simd_normalize(simd_cross(forward, up0))
        let up = simd_cross(right, forward)
        let position = eye * (MapFacesGeo.ecefRadius + distance)
        let view = simd_double4x4(rows: [
            SIMD4(right.x, right.y, right.z, -simd_dot(right, position)),
            SIMD4(up.x, up.y, up.z, -simd_dot(up, position)),
            SIMD4(-forward.x, -forward.y, -forward.z, simd_dot(forward, position)),
            SIMD4(0, 0, 0, 1),
        ])
        let near = 1.0
        let far = 100_000.0
        let focal = 1 / tan(0.32)
        let aspect = width / height
        let perspective = simd_double4x4(rows: [
            SIMD4(focal / aspect, 0, 0, 0),
            SIMD4(0, focal, 0, 0),
            SIMD4(0, 0, (far + near) / (near - far), 2 * far * near / (near - far)),
            SIMD4(0, 0, -1, 0),
        ])
        return MapFacesFrame(
            width: width, height: height, zoom: 1.5, latitude: centre.latitude, longitude: centre.longitude,
            bearing: 0, projection: perspective, transition: matrix_identity_double4x4, model: view, phase: phase
        )
    }

    /// The direct projection: the matrices on the absolute world point, no
    /// centre subtracted — what the relative form must equal.
    static func direct(_ frame: MapFacesFrame, _ coordinate: CLLocationCoordinate2D) -> CGPoint {
        let merc = MapFacesGeo.mercator(coordinate)
        var clip = frame.mercatorMatrix * SIMD4(merc.x * frame.worldSize, merc.y * frame.worldSize, 0, 1)
        if frame.phase > 0 {
            let ecef = MapFacesGeo.ecef(coordinate)
            let globe = frame.globeMatrix * SIMD4(ecef.x, ecef.y, ecef.z, 1)
            clip += (globe - clip) * frame.phase
        }
        return CGPoint(x: (clip.x / clip.w + 1) * 0.5 * frame.width, y: (1 - clip.y / clip.w) * 0.5 * frame.height)
    }

    static func instance(_ coordinate: CLLocationCoordinate2D) -> MapFaceInstance {
        let anchor = MapFaceAnchor(coordinate)
        let split = MapFacesGeo.split(anchor.mercator)
        let ecef = anchor.ecef
        return MapFaceInstance(
            mercHi: split.hi, mercLo: split.lo, ecef: SIMD4(Float(ecef.x), Float(ecef.y), Float(ecef.z), 0),
            offset: .zero, scale: 1, size: 48, alpha: 1, dot: 0, cell: 0, badge: MapFaceInstance.noCell,
            flags: 0, rim: 2
        )
    }

    static func uniforms(_ frame: MapFacesFrame) -> MapFaceUniforms {
        frame.uniforms(pixelsPerPoint: 3, cellUV: MapFacesAtlas.cellUV, cellsPerRow: 14, cellsPerPage: 196)
    }

    static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> Double {
        Double(hypot(lhs.x - rhs.x, lhs.y - rhs.y))
    }

    @Test(arguments: [1.5, 6.0, 12.0, 16.0, 19.0])
    func theFlatMapPutsAPointWhereMercatorDoes(zoom: Double) {
        let paris = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)
        let frame = Self.flatFrame(centre: paris, zoom: zoom)
        let scale = 512 * pow(2, zoom)
        for (dLat, dLng) in [(0.0, 0.0), (0.0004, -0.0007), (-0.0011, 0.0009)] {
            let point = CLLocationCoordinate2D(latitude: paris.latitude + dLat, longitude: paris.longitude + dLng)
            let projected = frame.project(MapFaceAnchor(point))
            let merc = MapFacesGeo.mercator(point)
            let centre = MapFacesGeo.mercator(paris)
            let expected = CGPoint(x: 215 + (merc.x - centre.x) * scale, y: 466 + (merc.y - centre.y) * scale)
            #expect(Self.distance(projected.point, expected) < 1e-6)
            #expect(projected.visibility == 1)
        }
    }

    @Test(arguments: [1.5, 9.0, 15.0, 19.0, 21.0])
    func theShadersFloatsLandWithinHalfAPointOfTheCPU(zoom: Double) {
        let tokyo = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)
        let frame = Self.flatFrame(centre: tokyo, zoom: zoom)
        let uniforms = Self.uniforms(frame)
        for (dLat, dLng) in [(0.0, 0.0), (0.0003, 0.0005), (-0.0008, -0.0002)] {
            let point = CLLocationCoordinate2D(latitude: tokyo.latitude + dLat, longitude: tokyo.longitude + dLng)
            let cpu = frame.project(MapFaceAnchor(point)).point
            let gpu = MapFacesShaderMath.project(Self.instance(point), uniforms)
            #expect(Self.distance(cpu, gpu.point) < 0.5, "zoom \(zoom): \(cpu) vs \(gpu.point)")
        }
    }

    @Test func aSinglePrecisionAnchorWouldMissByPointsAtStreetZoom() {
        // Why the anchor is split hi + lo: a plain float is points off at
        // zoom 19 (#2626 measured 12.8 pt).
        let point = CLLocationCoordinate2D(latitude: 35.6762, longitude: 139.6503)
        let merc = MapFacesGeo.mercator(point)
        let worldSize = 512 * pow(2, 19.0)
        let error = abs(Double(Float(merc.x)) - merc.x) * worldSize
        #expect(error > 0.5)
    }

    @Test func theRelativeFormIsTheMatricesOnTheWorldPoint() {
        let frame = Self.globeFrame(centre: CLLocationCoordinate2D(latitude: 40, longitude: 10), distance: 9000, phase: 0.4)
        for coordinate in [
            CLLocationCoordinate2D(latitude: 41, longitude: 12), CLLocationCoordinate2D(latitude: 35, longitude: 0),
        ] {
            let relative = frame.project(MapFaceAnchor(coordinate)).point
            #expect(Self.distance(relative, Self.direct(frame, coordinate)) < 1e-6)
        }
    }

    @Test func onTheGlobeTheCentreShowsAndTheFarSideDoesNot() {
        let centre = CLLocationCoordinate2D(latitude: 20, longitude: 30)
        let frame = Self.globeFrame(centre: centre, distance: 9000)
        let front = frame.project(MapFaceAnchor(centre))
        #expect(front.visibility == 1)
        #expect(Self.distance(front.point, CGPoint(x: 215, y: 466)) < 1e-6)
        let antipode = CLLocationCoordinate2D(latitude: -20, longitude: -150)
        #expect(frame.project(MapFaceAnchor(antipode)).visibility == 0)
        #expect(frame.screenPoint(MapFaceAnchor(antipode)) == nil)
        // A quarter of the way round: past the limb seen from this close.
        let side = CLLocationCoordinate2D(latitude: 20, longitude: 120)
        #expect(frame.project(MapFaceAnchor(side)).visibility == 0)
    }

    @Test func theHorizonFadesOverItsBandAndTheShaderAgrees() {
        let centre = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        let frame = Self.globeFrame(centre: centre, distance: 9000)
        let uniforms = Self.uniforms(frame)
        var sawFade = false
        for longitude in stride(from: 0.0, through: 100, by: 0.25) {
            let point = CLLocationCoordinate2D(latitude: 0, longitude: longitude)
            let cpu = frame.project(MapFaceAnchor(point))
            let gpu = MapFacesShaderMath.project(Self.instance(point), uniforms)
            #expect(abs(cpu.visibility - Double(gpu.visible)) < 0.02, "lng \(longitude)")
            if cpu.visibility > 0.05, cpu.visibility < 0.95 { sawFade = true }
            if cpu.visibility > 0.5 { #expect(Self.distance(cpu.point, gpu.point) < 0.5) }
        }
        #expect(sawFade)
    }

    @Test func aFaceAcrossTheAntimeridianIsDrawnOnTheNearSide() {
        let centre = CLLocationCoordinate2D(latitude: 0, longitude: 179.99)
        let frame = Self.flatFrame(centre: centre, zoom: 12)
        let across = frame.project(MapFaceAnchor(CLLocationCoordinate2D(latitude: 0, longitude: -179.99)))
        // 0.02° east of the centre at zoom 12: 116 points to its right, not
        // a world away to its left.
        let east = 0.02 / 360 * 512 * pow(2, 12.0)
        #expect(abs(across.point.x - (215 + east)) < 1e-6)
        let gpu = MapFacesShaderMath.project(
            Self.instance(CLLocationCoordinate2D(latitude: 0, longitude: -179.99)), Self.uniforms(frame)
        )
        #expect(Self.distance(across.point, gpu.point) < 0.5)
    }

    @Test func aStaleFrameIsToldApart() {
        let frame = Self.flatFrame(centre: CLLocationCoordinate2D(latitude: 10, longitude: 20), zoom: 8)
        #expect(frame.matches(latitude: 10, longitude: 20, zoom: 8, bearing: 0))
        #expect(!frame.matches(latitude: 10, longitude: 20.001, zoom: 8, bearing: 0))
        #expect(!frame.matches(latitude: 10, longitude: 20, zoom: 8.01, bearing: 0))
        // A frame drawn flat is stale for a tilted camera (#2668).
        #expect(frame.matches(latitude: 10, longitude: 20, zoom: 8, bearing: 0, pitch: 0))
        #expect(!frame.matches(latitude: 10, longitude: 20, zoom: 8, bearing: 0, pitch: 12))
    }

    /// ⚠️ ONE CAMERA IN TWO WRITINGS IS ONE CAMERA (#2725). The layer wrote
    /// the bearing as −42.855° and the camera state as 317.145° once the map
    /// was turned one way: the frame was stale for good, and every tap on a
    /// face was refused until a relaunch.
    @Test func aCameraWrittenTwoWaysIsTheSameCamera() {
        let frame = Self.frame(longitude: 20, bearing: -42.855)
        #expect(frame.matches(latitude: 10, longitude: 20, zoom: 8, bearing: 317.145))
        #expect(Self.frame(longitude: 20, bearing: -10).matches(latitude: 10, longitude: 20, zoom: 8, bearing: 350))
        #expect(Self.frame(longitude: 20, bearing: 180).matches(latitude: 10, longitude: 20, zoom: 8, bearing: -180))
        // The date line: wrapped and unwrapped longitudes.
        #expect(Self.frame(longitude: -170, bearing: 0).matches(latitude: 10, longitude: 190, zoom: 8, bearing: 0))
        // Still told apart when they differ.
        #expect(!frame.matches(latitude: 10, longitude: 20, zoom: 8, bearing: 317.2))
        #expect(!frame.matches(latitude: 10, longitude: 20, zoom: 8, bearing: 42.855))
        #expect(!Self.frame(longitude: -170, bearing: 0).matches(latitude: 10, longitude: 170, zoom: 8, bearing: 0))
    }

    /// Past 180° either way, and tilted (#2725): the camera a long session
    /// leaves is still the frame's — the pitch compared in degrees, the
    /// layer's radians converted (`MapFacesFrame.init(_:)`).
    @Test func aTurnedTiltedCameraIsStillTheFrames() {
        #expect(Self.frame(longitude: 20, bearing: -160).matches(latitude: 10, longitude: 20, zoom: 8, bearing: 200))
        #expect(Self.frame(longitude: 20, bearing: 160).matches(latitude: 10, longitude: 20, zoom: 8, bearing: -200))
        let tilted = Self.frame(longitude: 382, bearing: -17, pitch: 55)
        #expect(tilted.matches(latitude: 10, longitude: 22, zoom: 8, bearing: 343, pitch: 55))
        #expect(!tilted.matches(latitude: 10, longitude: 22, zoom: 8, bearing: 343, pitch: 55 * .pi / 180),
                "a pitch left in radians is another camera")
    }

    /// A flat frame at (10, `longitude`), zoom 8, drawn at `bearing`.
    private static func frame(longitude: Double, bearing: Double, pitch: Double = 0) -> MapFacesFrame {
        let flat = flatFrame(centre: CLLocationCoordinate2D(latitude: 10, longitude: longitude), zoom: 8)
        return MapFacesFrame(
            width: flat.width, height: flat.height, zoom: 8, latitude: 10, longitude: longitude, bearing: bearing,
            projection: flat.mercatorMatrix, transition: matrix_identity_double4x4,
            model: matrix_identity_double4x4, phase: 0, pitch: pitch
        )
    }

    @Test func mercatorAndTheWorldsSizeAreMapboxs() {
        for coordinate in [
            CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522),
            CLLocationCoordinate2D(latitude: -33.86, longitude: 151.2),
            CLLocationCoordinate2D(latitude: 84, longitude: -170),
        ] {
            let ours = MapFacesGeo.mercator(coordinate)
            let theirs = Projection.latLngToMercatorXY(coordinate: coordinate)
            #expect(abs(ours.x - theirs.x) < 1e-9)
            #expect(abs(ours.y - theirs.y) < 1e-9)
        }
        #expect(Projection.worldSize(scale: 4) == 2048)
    }
}

/// The GPU structs' layout: the MSL `FaceInstance` and `FaceUniforms`
/// (`MapFacesShaders`), byte for byte.
struct MapFacesGeometryTests {
    @Test func anInstanceIsAHundredAndTwelveBytesInTheShadersOrder() {
        #expect(MemoryLayout<MapFaceInstance>.stride == 112)
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.ecef) == 16)
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.offset) == 32)
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.alpha) == 48)
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.cell) == 56)
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.flags) == 64)
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.rim) == 68)
        // The top three's sheet (#2637), where the padding was.
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.sheet) == 72)
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.sheetRate) == 76)
        // The top three's shapes (#2785): the face's aspect and its picture's,
        // the MSL `float aspect; float content;` after the sheet.
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.aspect) == 80)
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.content) == 84)
        // The round badge's cut and share (#3046), then the heard face's
        // speaker in it (#3070), past the 96 bytes.
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.mark) == 88)
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.markShare) == 92)
        #expect(MemoryLayout<MapFaceInstance>.offset(of: \.speaker) == 96)
        let order = "uint flags; float rim; uint sheet; float sheetRate;\n"
            + "    float aspect; float content; float mark; float markShare; float speaker;\n};"
        #expect(MapFacesShaders.source.contains(order))
    }

    @Test func theUniformsAreNineteenFloat4s() {
        #expect(MemoryLayout<MapFaceUniforms>.stride == 304)
        #expect(MemoryLayout<MapFaceUniforms>.offset(of: \.misc) == 176)
        #expect(MemoryLayout<MapFaceUniforms>.offset(of: \.rim) == 192)
        #expect(MemoryLayout<MapFaceUniforms>.offset(of: \.clock) == 208)
        // The tilt (#2668).
        #expect(MemoryLayout<MapFaceUniforms>.offset(of: \.tilt) == 224)
        // The heard face's live frame, the halo (#2769), the live face's
        // pictures (#2950), then the text tile's words (#2952), last — the
        // MSL `FaceUniforms`' order.
        #expect(MemoryLayout<MapFaceUniforms>.offset(of: \.live) == 240)
        #expect(MemoryLayout<MapFaceUniforms>.offset(of: \.halo) == 256)
        #expect(MemoryLayout<MapFaceUniforms>.offset(of: \.picture) == 272)
        #expect(MemoryLayout<MapFaceUniforms>.offset(of: \.text) == 288)
        #expect(MapFacesShaders.source.contains("float4 tilt; float4 live; float4 halo; float4 picture; float4 text;"))
    }

    @Test func hiPlusLoCarriesADoublesPrecision() {
        let value = SIMD2<Double>(0.512_345_678_912_345, 0.341_234_567_891_234)
        let split = MapFacesGeo.split(value)
        #expect(abs(Double(split.hi.x) + Double(split.lo.x) - value.x) < 1e-13)
        #expect(abs(Double(split.hi.y) + Double(split.lo.y) - value.y) < 1e-13)
    }
}
