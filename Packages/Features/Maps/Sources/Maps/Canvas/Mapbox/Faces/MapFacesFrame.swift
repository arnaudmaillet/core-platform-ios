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
///
/// **A tilted camera** (#2668, `-map-zoom-tilt`) needs nothing new to put a
/// face on its spot: Mapbox's projection matrix carries the pitch, and the
/// anchor is projected through it. What changes is the size: a face stays
/// an upright billboard, smaller in the distance (`perspectiveScale`).
struct MapFacesFrame: Sendable, Equatable {
    /// The view, in points.
    let width: Double
    let height: Double
    let zoom: Double
    let latitude: Double
    let longitude: Double
    let bearing: Double
    /// The camera's tilt, in degrees (0: straight down).
    let pitch: Double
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
    /// The clip `w` of the camera's centre: its depth, which a tilted
    /// camera's faces are sized against.
    let centreDepth: Double

    /// The horizon's fade band, in cos: past the limb a face fades over it.
    static let horizonBand = 0.015
    /// A pitch under this is flat: no perspective on the faces.
    static let flatPitch = 0.01

    /// Whether the faces are sized by their depth (#2668): a tilted camera
    /// on the flat map. The globe keeps its faces' sizes (the zoom tilt
    /// never tilts it: the tilt starts at zoom 13.5, the globe ends at 6).
    var isPerspective: Bool { pitch > Self.flatPitch && phase == 0 }

    /// A frame from Mapbox's values (`CustomLayerRenderParameters`, or a test
    /// fixture): the projection matrix, the projection's transition and model
    /// matrices, column-major, and its phase.
    init(
        width: Double, height: Double, zoom: Double, latitude: Double, longitude: Double, bearing: Double,
        projection: simd_double4x4, transition: simd_double4x4, model: simd_double4x4, phase: Double,
        worldSize: Double? = nil, pitch: Double = 0
    ) {
        self.width = width
        self.height = height
        self.zoom = zoom
        self.latitude = latitude
        self.longitude = longitude
        self.bearing = bearing
        self.pitch = pitch
        self.phase = phase
        // Mapbox's `Projection.worldSize(scale:)`: 512 points a tile.
        self.worldSize = worldSize ?? 512 * pow(2, zoom)
        let centreCoordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        centre = MapFacesGeo.mercator(centreCoordinate)
        ecCentre = MapFacesGeo.ecef(centreCoordinate)
        mercatorMatrix = projection * transition
        globeMatrix = projection * model
        centreDepth = (mercatorMatrix * SIMD4(centre.x * self.worldSize, centre.y * self.worldSize, 0, 1)).w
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
    ///
    /// ⚠️ ONE CAMERA, TWO WRITINGS (#2725): the angles are compared as angles.
    /// The layer writes the bearing in (−180°, 180°] and the camera state in
    /// [0°, 360°): one way of turning the map gave a frame at −42.855° and a
    /// camera at 317.145°, so no frame ever matched again and every tap on a
    /// face was refused until a relaunch reset the bearing to north (filmed
    /// on a device). The longitude gets the same rule across the date line.
    func matches(latitude: Double, longitude: Double, zoom: Double, bearing: Double, pitch: Double? = nil) -> Bool {
        abs(latitude - self.latitude) < 1e-9 && Self.angle(longitude, self.longitude) < 1e-9
            && abs(zoom - self.zoom) < 1e-9 && Self.angle(bearing, self.bearing) < 1e-7
            && pitch.map { abs($0 - self.pitch) < 1e-7 } ?? true
    }

    /// The gap between two angles in degrees, whatever their range: 0 for
    /// −10° and 350°.
    static func angle(_ first: Double, _ second: Double) -> Double {
        abs(remainder(first - second, 360))
    }

    /// Where an anchor lands.
    struct Projected: Equatable {
        /// In points, in the map view.
        let point: CGPoint
        /// 1 visible, 0 past the horizon (or behind the camera); the fade
        /// between.
        let visibility: Double
        /// The face's size there, over its size at the centre
        /// (`perspectiveScale`): 1 on a flat camera.
        var scale: Double = 1
    }

    /// A face's size at clip depth `depth`, over its size at the centre: on
    /// a tilted camera, Mapbox's own rule for its symbols, half the
    /// perspective (`0.5 + 0.5 · centre / depth`, mapbox-gl's
    /// `perspective_ratio`) — smaller toward the horizon — and never bigger
    /// than flat: a face nearer than the centre keeps its size, so no face
    /// outgrows the room the placement gave it. 1 when flat.
    func perspectiveScale(depth: Double) -> Double {
        guard isPerspective, depth > 0 else { return 1 }
        return min(1, 0.5 + 0.5 * centreDepth / depth)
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
        // Behind the camera (a tilted camera's far side): hidden.
        guard clip.w > 0 else { return Projected(point: CGPoint(x: -1e6, y: -1e6), visibility: 0) }
        return Projected(
            point: CGPoint(x: (clip.x / clip.w + 1) * 0.5 * width, y: (1 - clip.y / clip.w) * 0.5 * height),
            visibility: visibility, scale: perspectiveScale(depth: clip.w)
        )
    }

    /// The point `anchor` lands on when visible enough to place a face there.
    func screenPoint(_ anchor: MapFaceAnchor) -> CGPoint? {
        let projected = project(anchor)
        return projected.visibility > 0.5 ? projected.point : nil
    }

    /// The point `anchor` lands on and a face's size there, when visible
    /// enough to place a face: what the placement and the layout model read.
    func placed(_ anchor: MapFaceAnchor) -> MapFacePlaced? {
        let projected = project(anchor)
        guard projected.visibility > 0.5 else { return nil }
        return MapFacePlaced(point: projected.point, scale: projected.scale)
    }

    /// The phase from which the globe is whole: during the switch (zoom
    /// 5–6) its limb is thousands of points off the screen.
    static let wholeGlobe = 0.999
    /// How many points of the limb measure its disc.
    static let limbSamples = 32

    /// The globe's outline on the screen (#2863, the owner's device
    /// 2026-12-13: faces stood past the limb, in space): the limb — where
    /// the eye's tangents touch the sphere — projected through the globe's
    /// matrix, as Mapbox draws it; its centre the samples' mean, its radius
    /// the nearest sample's, so the disc never reaches past the drawn globe.
    /// Nil on the flat map, during the switch, or with the eye inside it.
    var globeDisc: PlacementProjection.Disc? {
        guard phase >= Self.wholeGlobe, horizonCos < 1 - 1e-9 else { return nil }
        let helper = abs(eyeDirection.x) < 0.9 ? SIMD3<Double>(1, 0, 0) : SIMD3<Double>(0, 1, 0)
        let first = simd_normalize(simd_cross(eyeDirection, helper))
        let second = simd_cross(eyeDirection, first)
        let rim = (1 - horizonCos * horizonCos).squareRoot()
        var points: [SIMD2<Double>] = []
        for step in 0..<Self.limbSamples {
            let angle = Double(step) * 2 * Double.pi / Double(Self.limbSamples)
            let across = first * cos(angle) + second * sin(angle)
            let limb = (eyeDirection * horizonCos + across * rim) * MapFacesGeo.ecefRadius
            let clip = globeMatrix * SIMD4(limb.x, limb.y, limb.z, 1)
            guard clip.w > 0 else { return nil }
            points.append(SIMD2((clip.x / clip.w + 1) * 0.5 * width, (1 - clip.y / clip.w) * 0.5 * height))
        }
        let centre = points.reduce(SIMD2<Double>(0, 0), +) / Double(points.count)
        let radius = points.map { simd_length($0 - centre) }.min() ?? 0
        guard radius.isFinite, radius > 0 else { return nil }
        return PlacementProjection.Disc(centre: CGPoint(x: centre.x, y: centre.y), radius: radius)
    }

    static func smoothstep(_ edge0: Double, _ edge1: Double, _ value: Double) -> Double {
        let unit = min(1, max(0, (value - edge0) / (edge1 - edge0)))
        return unit * unit * (3 - 2 * unit)
    }

    /// The ground the screen shows, as a Web Mercator rect: the bounding box
    /// of the four corners' rays on the flat map (#2668) — a tilted camera
    /// sees a trapezoid, far wider and deeper toward the top than the flat
    /// rect at the centre's scale. Nil on the globe, or when a corner looks
    /// above the horizon.
    func groundRect() -> MapRect? {
        guard phase == 0, worldSize > 0 else { return nil }
        let matrix = mercatorMatrix
        var minX = Double.infinity
        var minY = Double.infinity
        var maxX = -Double.infinity
        var maxY = -Double.infinity
        for (nx, ny) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)] {
            // clip.x − nx·clip.w = 0 and clip.y − ny·clip.w = 0 for (X, Y, 0, 1):
            // two lines in X and Y (rows of the matrix: `matrix[column][row]`).
            let a11 = matrix[0][0] - nx * matrix[0][3]
            let a12 = matrix[1][0] - nx * matrix[1][3]
            let b1 = -(matrix[3][0] - nx * matrix[3][3])
            let a21 = matrix[0][1] - ny * matrix[0][3]
            let a22 = matrix[1][1] - ny * matrix[1][3]
            let b2 = -(matrix[3][1] - ny * matrix[3][3])
            let determinant = a11 * a22 - a12 * a21
            guard abs(determinant) > 1e-18 else { return nil }
            let x = (b1 * a22 - a12 * b2) / determinant
            let y = (a11 * b2 - b1 * a21) / determinant
            let depth = matrix[0][3] * x + matrix[1][3] * y + matrix[3][3]
            guard depth > 0, x.isFinite, y.isFinite else { return nil }
            minX = min(minX, x)
            minY = min(minY, y)
            maxX = max(maxX, x)
            maxY = max(maxY, y)
        }
        let perPixel = WebMercator.worldSide / worldSize
        return MapRect(
            x: minX * perPixel, y: minY * perPixel, width: (maxX - minX) * perPixel, height: (maxY - minY) * perPixel
        )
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
        uniforms.tilt = SIMD4(isPerspective ? 1 : 0, 0, 0, 0)
        return uniforms
    }

    private static func float(_ value: SIMD4<Double>) -> SIMD4<Float> {
        SIMD4(Float(value.x), Float(value.y), Float(value.z), Float(value.w))
    }
}

/// Where a face lands and its size there (`MapFacesFrame.placed`).
struct MapFacePlaced: Equatable, Sendable {
    let point: CGPoint
    /// Its size over its size at the centre: 1 on a flat camera.
    let scale: Double
}

/// The shader's own arithmetic, in Swift floats: the uniforms and one
/// instance's anchor, as the vertex shader adds them. What the test holds
/// the CPU projection to (within 0.5 pt), without a GPU.
enum MapFacesShaderMath {
    /// The vertex shader's size factor at `clipW` (`perspectiveScale`'s
    /// float twin).
    static func perspective(clipW: Float, _ uniforms: MapFaceUniforms) -> Float {
        guard uniforms.tilt.x > 0.5, clipW > 0 else { return 1 }
        return min(1, 0.5 + 0.5 * uniforms.mBase.w / clipW)
    }

    /// The perspective of `instance`'s anchor, as the shader computes it.
    static func scale(_ instance: MapFaceInstance, _ uniforms: MapFaceUniforms) -> Float {
        perspective(clipW: clip(instance, uniforms).w, uniforms)
    }

    /// The anchor's clip position, as `projectAnchor` adds it.
    private static func clip(_ instance: MapFaceInstance, _ uniforms: MapFaceUniforms) -> SIMD4<Float> {
        var delta = (instance.mercHi - SIMD2(uniforms.centre.x, uniforms.centre.y))
            + (instance.mercLo - SIMD2(uniforms.centre.z, uniforms.centre.w))
        delta.x -= delta.x.rounded()
        var clip = uniforms.mBase + uniforms.mCol0 * delta.x + uniforms.mCol1 * delta.y
        let phase = uniforms.view.w
        if phase > 0 {
            let ecef = SIMD3(instance.ecef.x, instance.ecef.y, instance.ecef.z)
            let offset = ecef - SIMD3(uniforms.ecCentre.x, uniforms.ecCentre.y, uniforms.ecCentre.z)
            let globe = uniforms.gBase + uniforms.gCol0 * offset.x + uniforms.gCol1 * offset.y
                + uniforms.gCol2 * offset.z
            clip += (globe - clip) * phase
        }
        return clip
    }

    static func project(_ instance: MapFaceInstance, _ uniforms: MapFaceUniforms) -> (point: CGPoint, visible: Float) {
        let position = clip(instance, uniforms)
        var visible: Float = 1
        if uniforms.view.w > 0 {
            let ecef = SIMD3(instance.ecef.x, instance.ecef.y, instance.ecef.z)
            let cosine = simd_dot(simd_normalize(ecef), SIMD3(uniforms.eye.x, uniforms.eye.y, uniforms.eye.z))
            let unit = min(1, max(0, (cosine - uniforms.eye.w) / uniforms.misc.x))
            visible = unit * unit * (3 - 2 * unit)
        }
        if position.w <= 0 { visible = 0 }
        let x = (position.x / position.w + 1) * 0.5 * uniforms.view.x
        let y = (1 - position.y / position.w) * 0.5 * uniforms.view.y
        return (CGPoint(x: CGFloat(x), y: CGFloat(y)), visible)
    }
}
