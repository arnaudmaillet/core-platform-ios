#if DEBUG
import CoreGraphics
import CoreLocation
import simd

/// One drawn frame's camera: Mapbox's matrices as doubles, and the CPU twin
/// of the vertex shader's projection (`MapFacesShaders`, `projectAnchor`).
///
/// The ONE projection, twice: the shader draws with it, and this Swift copy
/// feeds the placement, the taps, VoiceOver and the hero. Both read the same
/// frame's matrices, captured in the custom layer's `render`. ⚠️ NEVER
/// MAPBOX'S `point(for:)` FOR A FACE: it is 16–28 pt off during the globe ↔
/// Mercator switch, where the shader matches what Mapbox draws (#2626).
///
/// Both compute relative to the camera's centre, in the same order, so the
/// shader's floats and these doubles agree within 0.5 pt (#2626: 0.001 pt).
struct MapFacesFrame: Sendable, Equatable {
    /// The view, in points.
    let width: Double
    let height: Double
    let zoom: Double
    let latitude: Double
    let longitude: Double
    let bearing: Double
    /// The globe ↔ Mercator phase: 0 flat, 1 globe.
    let phase: Double
    let worldSize: Double
    let centre: SIMD2<Double>
    let ecCentre: SIMD3<Double>
    let eyeDirection: SIMD3<Double>
    let horizonCos: Double
    /// `projection × transition`: Mercator world pixels → clip.
    let mercatorMatrix: simd_double4x4
    /// `projection × model`: ECEF → clip.
    let globeMatrix: simd_double4x4

    /// The horizon's fade band, in cos: past the limb a face fades over it.
    static let horizonBand = 0.015

    /// A frame from Mapbox's values (`CustomLayerRenderParameters`, or a test
    /// fixture): the projection matrix, the projection's transition and model
    /// matrices, column-major, and its phase.
    init(
        width: Double, height: Double, zoom: Double, latitude: Double, longitude: Double, bearing: Double,
        projection: simd_double4x4, transition: simd_double4x4, model: simd_double4x4, phase: Double,
        worldSize: Double? = nil
    ) {
        self.width = width
        self.height = height
        self.zoom = zoom
        self.latitude = latitude
        self.longitude = longitude
        self.bearing = bearing
        self.phase = phase
        // Mapbox's `Projection.worldSize(scale:)`: 512 points a tile.
        self.worldSize = worldSize ?? 512 * pow(2, zoom)
        let centreCoordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        centre = MapFacesGeo.mercator(centreCoordinate)
        ecCentre = MapFacesGeo.ecef(centreCoordinate)
        mercatorMatrix = projection * transition
        globeMatrix = projection * model
        // The eye in ECEF: a perspective matrix sends the eye to (0, 0, c, 0).
        let eye = globeMatrix.inverse * SIMD4<Double>(0, 0, 1, 0)
        let eyePoint = abs(eye.w) > 1e-12 ? SIMD3(eye.x, eye.y, eye.z) / eye.w : SIMD3(0, 0, 1e9)
        let distance = simd_length(eyePoint)
        eyeDirection = distance > 0 ? eyePoint / distance : SIMD3(0, 0, 1)
        horizonCos = distance > MapFacesGeo.ecefRadius ? MapFacesGeo.ecefRadius / distance : 1
    }

    /// Mapbox's 16 numbers, column-major, as a matrix; identity if not 16.
    static func matrix(_ values: [Double]) -> simd_double4x4 {
        guard values.count == 16 else { return matrix_identity_double4x4 }
        return simd_double4x4(columns: (
            SIMD4(values[0], values[1], values[2], values[3]), SIMD4(values[4], values[5], values[6], values[7]),
            SIMD4(values[8], values[9], values[10], values[11]), SIMD4(values[12], values[13], values[14], values[15])
        ))
    }

    /// Whether `camera` (centre, zoom, bearing) is the one this frame drew:
    /// a frame read while the map draws nothing (off screen, under the hero)
    /// is stale, and the caller falls back.
    func matches(latitude: Double, longitude: Double, zoom: Double, bearing: Double) -> Bool {
        abs(latitude - self.latitude) < 1e-9 && abs(longitude - self.longitude) < 1e-9
            && abs(zoom - self.zoom) < 1e-9 && abs(bearing - self.bearing) < 1e-7
    }

    /// Where an anchor lands.
    struct Projected: Equatable {
        /// In points, in the map view.
        let point: CGPoint
        /// 1 visible, 0 past the horizon (or behind the camera); the fade
        /// between.
        let visibility: Double
    }

    /// The vertex shader's `projectAnchor`, in double.
    func project(_ anchor: MapFaceAnchor) -> Projected {
        let dx = MapFacesGeo.wrapped(anchor.mercator.x - centre.x) * worldSize
        let dy = (anchor.mercator.y - centre.y) * worldSize
        let base = mercatorMatrix * SIMD4(centre.x * worldSize, centre.y * worldSize, 0, 1)
        var clip = base + mercatorMatrix.columns.0 * dx + mercatorMatrix.columns.1 * dy
        var visibility = 1.0
        if phase > 0 {
            let delta = anchor.ecef - ecCentre
            let globeBase = globeMatrix * SIMD4(ecCentre.x, ecCentre.y, ecCentre.z, 1)
            let globe = globeBase + globeMatrix.columns.0 * delta.x + globeMatrix.columns.1 * delta.y
                + globeMatrix.columns.2 * delta.z
            clip += (globe - clip) * phase
            let cosine = simd_dot(simd_normalize(anchor.ecef), eyeDirection)
            visibility = Self.smoothstep(horizonCos, horizonCos + Self.horizonBand, cosine)
        }
        guard clip.w > 0 else { return Projected(point: CGPoint(x: -1e6, y: -1e6), visibility: 0) }
        return Projected(
            point: CGPoint(x: (clip.x / clip.w + 1) * 0.5 * width, y: (1 - clip.y / clip.w) * 0.5 * height),
            visibility: visibility
        )
    }

    /// The point `anchor` lands on when visible enough to place a face there.
    func screenPoint(_ anchor: MapFaceAnchor) -> CGPoint? {
        let projected = project(anchor)
        return projected.visibility > 0.5 ? projected.point : nil
    }

    static func smoothstep(_ edge0: Double, _ edge1: Double, _ value: Double) -> Double {
        let unit = min(1, max(0, (value - edge0) / (edge1 - edge0)))
        return unit * unit * (3 - 2 * unit)
    }

    /// The uniforms the shader reads.
    func uniforms(pixelsPerPoint: Double, cellUV: Float, cellsPerRow: Float, cellsPerPage: Float) -> MapFaceUniforms {
        var uniforms = MapFaceUniforms()
        let mercator = mercatorMatrix
        uniforms.mBase = Self.float(mercator * SIMD4(centre.x * worldSize, centre.y * worldSize, 0, 1))
        uniforms.mCol0 = Self.float(mercator.columns.0 * worldSize)
        uniforms.mCol1 = Self.float(mercator.columns.1 * worldSize)
        // The shader subtracts the FLOAT centre: the base is taken there too.
        let ecf = SIMD3<Float>(Float(ecCentre.x), Float(ecCentre.y), Float(ecCentre.z))
        uniforms.gBase = Self.float(globeMatrix * SIMD4(Double(ecf.x), Double(ecf.y), Double(ecf.z), 1))
        uniforms.gCol0 = Self.float(globeMatrix.columns.0)
        uniforms.gCol1 = Self.float(globeMatrix.columns.1)
        uniforms.gCol2 = Self.float(globeMatrix.columns.2)
        uniforms.eye = SIMD4(Float(eyeDirection.x), Float(eyeDirection.y), Float(eyeDirection.z), Float(horizonCos))
        let (hi, lo) = MapFacesGeo.split(centre)
        uniforms.centre = SIMD4(hi.x, hi.y, lo.x, lo.y)
        uniforms.ecCentre = SIMD4(ecf, 0)
        uniforms.view = SIMD4(Float(width), Float(height), Float(pixelsPerPoint), Float(phase))
        uniforms.misc = SIMD4(Float(Self.horizonBand), cellUV, cellsPerRow, cellsPerPage)
        return uniforms
    }

    private static func float(_ value: SIMD4<Double>) -> SIMD4<Float> {
        SIMD4(Float(value.x), Float(value.y), Float(value.z), Float(value.w))
    }
}

/// The shader's own arithmetic, in Swift floats: the uniforms and one
/// instance's anchor, as the vertex shader adds them. What the test holds
/// the CPU projection to (within 0.5 pt), without a GPU.
enum MapFacesShaderMath {
    static func project(_ instance: MapFaceInstance, _ uniforms: MapFaceUniforms) -> (point: CGPoint, visible: Float) {
        var delta = (instance.mercHi - SIMD2(uniforms.centre.x, uniforms.centre.y))
            + (instance.mercLo - SIMD2(uniforms.centre.z, uniforms.centre.w))
        delta.x -= delta.x.rounded()
        var clip = uniforms.mBase + uniforms.mCol0 * delta.x + uniforms.mCol1 * delta.y
        var visible: Float = 1
        let phase = uniforms.view.w
        if phase > 0 {
            let ecef = SIMD3(instance.ecef.x, instance.ecef.y, instance.ecef.z)
            let offset = ecef - SIMD3(uniforms.ecCentre.x, uniforms.ecCentre.y, uniforms.ecCentre.z)
            let globe = uniforms.gBase + uniforms.gCol0 * offset.x + uniforms.gCol1 * offset.y
                + uniforms.gCol2 * offset.z
            clip += (globe - clip) * phase
            let cosine = simd_dot(simd_normalize(ecef), SIMD3(uniforms.eye.x, uniforms.eye.y, uniforms.eye.z))
            let unit = min(1, max(0, (cosine - uniforms.eye.w) / uniforms.misc.x))
            visible = unit * unit * (3 - 2 * unit)
        }
        if clip.w <= 0 { visible = 0 }
        let x = (clip.x / clip.w + 1) * 0.5 * uniforms.view.x
        let y = (1 - clip.y / clip.w) * 0.5 * uniforms.view.y
        return (CGPoint(x: CGFloat(x), y: CGFloat(y)), visible)
    }
}
#endif
