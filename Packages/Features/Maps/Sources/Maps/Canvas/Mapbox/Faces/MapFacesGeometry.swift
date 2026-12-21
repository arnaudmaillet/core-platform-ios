import CoreLocation
import simd

// The packed faces' GPU values (#2628) and the geometry they are built from.
// Pure: no Metal, no Mapbox. The vertex shader (`MapFacesShaders`) declares
// the same two structs; `MapFacesGeometryTests` pins their layout.

/// One face or dot on the GPU: 100 bytes, a 112-byte stride, the MSL
/// `FaceInstance`, field for field (a `float2` aligns on 8, a `float4` on
/// 16, as Swift's SIMD types).
struct MapFaceInstance: Equatable {
    /// How much a pressed face's picture dims (#2773): its rim keeps its
    /// colour.
    static let pressedDim: Float = 0.82

    /// The anchor in Web Mercator [0, 1], split hi + lo: a float alone is
    /// 12.8 pt off at zoom 19 (#2626).
    var mercHi: SIMD2<Float>
    var mercLo: SIMD2<Float>
    /// The anchor on the globe, in Mapbox's ECEF units (radius 8192 / 2π).
    var ecef: SIMD4<Float>
    /// The billboard's offset from its projected anchor, in points.
    var offset: SIMD2<Float>
    /// The drawn size over `size`: a tier is a scale of the largest face.
    var scale: Float
    /// The largest face's diameter, in points.
    var size: Float
    var alpha: Float
    /// 0 a face, 1 a hollow dot; between, the cross-fade.
    var dot: Float
    /// The picture's atlas cell (`noCell`: none yet).
    var cell: UInt32
    /// The badge's atlas cell (`noCell`: no badge).
    var badge: UInt32
    var flags: UInt32
    /// The rim's width, in points (not scaled: a rim stays a hairline).
    var rim: Float
    /// A top face's sprite sheet (#2637), packed (`MapFaceSheetCode`):
    /// the shader picks its frame by time. `noCell`: the still picture.
    var sheet: UInt32 = MapFaceInstance.noCell
    /// The sheet's frames per second.
    var sheetRate: Float = 0
    /// Its width over its height now (#2785): a top face at its media's
    /// shape, at its square's area; 1 a square or a circle.
    var aspect: Float = 1
    /// The width over the height its picture and its sheet were drawn at
    /// in their square cells (`MapFacePicture.draw`, `MapFacesSheets`): the
    /// shader fills the face's rectangle from them (`MapFaceAspect.fill`).
    var content: Float = 1
    /// Its round badge's cut, in points (#3046, `MapFacesModel.markDiameter`):
    /// the badge's diameter, the speaker's seat's on the heard face. 0: none.
    var mark: Float = 0
    /// How much of the badge's picture shows in the cut, 0…1
    /// (`MapFacesModel.markShare(of:)`): the rest is the mark's ground, under
    /// the heard face's speaker.
    var markShare: Float = 1
    /// How much of the heard face's speaker shows in the cut, 0…1 (#3070,
    /// `MapFacesModel.speakerShare(of:)`): its glyph, drawn by the shader on
    /// the cut's ground. Past the 96 bytes: the stride grows to 112.
    var speaker: Float = 0

    static let noCell: UInt32 = 0xFFFF_FFFF

    /// The instance flags.
    enum Flags {
        /// Not drawn: a transition's twin flies in its place (the spike's
        /// handover, #2626).
        static let hidden: UInt32 = 1
        /// Pressed: the picture dims (`pressedDim`); the rim keeps its colour
        /// (#2773 — it was inverted, so a tap flashed it black).
        static let highlight: UInt32 = 2
        /// A locked country's face: darkened.
        static let locked: UInt32 = 4
        /// An icon's face (#2756): no rim, the map in the mark's cut, the
        /// icon on the blurred map.
        static let bare: UInt32 = 8
        /// The heard face's live picture in place of its sheet (#2769).
        static let live: UInt32 = 16
        /// The heard face's halo (#2769, the owner's pick): a soft glow in
        /// the signature gradient round its outline, pulsing slowly.
        static let halo: UInt32 = 32
        /// A text post's bubble (#2925): its icon on the faces'
        /// ground, a hairline round it, where it floated bare (#2756).
        static let bubble: UInt32 = 128
        /// The heard text tile's words (#2952, `MapTextTileTexture`): its
        /// lines over its bubble, by `MapFaceUniforms.text`.
        static let textTile: UInt32 = 256
        /// The second face wearing its words (#2982, r26): the aimed text
        /// target beside the heard tile, or the two of a commit's crossing —
        /// by `MapFaceUniforms.text`'s y and w, its own texture.
        static let textTileSecond: UInt32 = 512

        /// Bits 16–31 (#2648): how far a face's corner is
        /// from its circle's, toward its rounded square's — 0 the circle, so a
        /// circle's flags are what they always were. The shader reads the
        /// corner back (`corner(of:)`).
        static let cornerShift: UInt32 = 16

        /// The bits for a corner of `corner` radii (1 the circle).
        static func cornerBits(_ corner: Double) -> UInt32 {
            UInt32(((1 - min(max(corner, 0), 1)) * 65_535).rounded()) << cornerShift
        }

        /// The corner, in radii, `flags` carry: the MSL `faceFragment`'s twin.
        static func corner(of flags: UInt32) -> Float {
            1 - Float(flags >> cornerShift) / 65_535
        }
    }
}

/// One frame's uniforms (the MSL `FaceUniforms`): relative to the camera's
/// centre, so no float ever carries a world coordinate.
struct MapFaceUniforms: Equatable {
    var mBase = SIMD4<Float>()
    var mCol0 = SIMD4<Float>()
    var mCol1 = SIMD4<Float>()
    var gBase = SIMD4<Float>()
    var gCol0 = SIMD4<Float>()
    var gCol1 = SIMD4<Float>()
    var gCol2 = SIMD4<Float>()
    /// xyz: the eye's direction from the globe's centre; w: the horizon's cos.
    var eye = SIMD4<Float>()
    /// xy: the centre's Mercator hi; zw: lo.
    var centre = SIMD4<Float>()
    var ecCentre = SIMD4<Float>()
    /// x, y: the view in points; z: pixels per point; w: the globe phase.
    var view = SIMD4<Float>()
    /// x: the horizon's fade band (in cos); y: a cell's UV side; z: cells per
    /// row; w: cells per page.
    var misc = SIMD4<Float>()
    /// rgb: the appearance's ground, white in light mode, near-black in dark
    /// mode: the faces' rim, and an icon's blurred disc leans to it (#2756).
    /// A pressed face keeps it (#2773; it took the opposite since #2628, and a
    /// tap flashed the rim black) and dims its picture instead.
    var rim = SIMD4<Float>(1, 1, 1, 1)
    /// The top three's sheets (#2637): x the clock in seconds (wrapped,
    /// `MapFacesSheets.clock`), y and z a frame cell's UV width and height,
    /// w the cells per row.
    var clock = SIMD4<Float>()
    /// x: 1 when the camera is tilted on the flat map (#2668): a face's size
    /// follows its depth against the centre's (`mBase.w`,
    /// `MapFacesFrame.perspectiveScale`); 0 flat.
    var tilt = SIMD4<Float>()
    /// The heard face's live frame (#2769): x its format (0 none, 1 YCbCr
    /// video range, 2 YCbCr full range, 3 BGRA), y and z the aspect fill's
    /// UV scale in a square (the frame's short side over each side), w the
    /// frame's width over its height — the shader fills the face's shape
    /// from it (#2785).
    var live = SIMD4<Float>()
    /// The heard face's halo (#2769): x where its pulse is, 0…1 — its reach
    /// and strength between the rest's and the fullest's; y how much of it
    /// shows, faded out as its face lifts off into a flight and back once it
    /// is down (#2773, `MapFaceHaloFade`); z how far the speaker's glyph has
    /// turned to the muted one, 0…1 (#3070, `MapSpeakerMute`); w unused.
    var halo = SIMD4<Float>()
    /// The live face's pictures (#2950, `MapFacesLive.Bound.picture`): x
    /// the frame's share over what the face showed before, y 1 with the
    /// sharp cover bound under it, z that cover's width over its height.
    var picture = SIMD4<Float>()
    /// The text tiles' words (#2952, `MapTextTileFade`): x their share over
    /// the bubble, z the tile's width over its height — the first slot's;
    /// y and w the second's (#2982, r26).
    var text = SIMD4<Float>()
}

/// A top face's sprite sheet in one `UInt32` (#2637): its slot in the
/// sheets' texture (8 bits), its frame count (8 bits) and its phase (16
/// bits) — markers showing one clip start on different frames
/// (`MapPin.iconPhase`). The MSL `faceFragment` unpacks it.
enum MapFaceSheetCode {
    static func pack(slot: Int, frames: Int, phase: Int) -> UInt32 {
        let count = min(max(frames, 1), 255)
        let start = ((phase % count) + count) % count
        return UInt32(min(max(slot, 0), 254)) | UInt32(count) << 8 | UInt32(start) << 16
    }

    static func slot(_ code: UInt32) -> Int { Int(code & 0xFF) }
    static func frames(_ code: UInt32) -> Int { Int((code >> 8) & 0xFF) }
    static func phase(_ code: UInt32) -> Int { Int(code >> 16) }

    /// The frame the shader shows at `clock` seconds, at `rate` frames a
    /// second: its Swift twin, for the tests.
    static func frame(_ code: UInt32, clock: Float, rate: Float) -> Int {
        let count = max(frames(code), 1)
        return (Int((clock * rate).rounded(.down)) + phase(code)) % count
    }
}

/// Where an anchor stands, in the two spaces the shader projects from.
struct MapFaceAnchor: Equatable {
    /// Web Mercator, [0, 1] (Mapbox's `latLngToMercatorXY`).
    let mercator: SIMD2<Double>
    /// Mapbox's ECEF (the custom-layer example's `latLngToECEF`).
    let ecef: SIMD3<Double>

    init(_ coordinate: CLLocationCoordinate2D) {
        mercator = MapFacesGeo.mercator(coordinate)
        ecef = MapFacesGeo.ecef(coordinate)
    }
}

enum MapFacesGeo {
    /// Mapbox's ECEF radius (`EXTENT / 2π`, the custom-layer example).
    static let ecefRadius = 8192.0 / (2 * Double.pi)
    /// The latitude Mapbox's Mercator stops at.
    static let latitudeLimit = 85.051129

    /// Web Mercator in [0, 1], as Mapbox's `Projection.latLngToMercatorXY`.
    static func mercator(_ coordinate: CLLocationCoordinate2D) -> SIMD2<Double> {
        let latitude = min(latitudeLimit, max(-latitudeLimit, coordinate.latitude)) * .pi / 180
        let x = (coordinate.longitude + 180) / 360
        let y = 0.5 - log(tan(.pi / 4 + latitude / 2)) / (2 * .pi)
        return SIMD2(x, y)
    }

    /// The custom-layer example's `latLngToECEF`, in double.
    static func ecef(_ coordinate: CLLocationCoordinate2D) -> SIMD3<Double> {
        let latitude = coordinate.latitude * .pi / 180
        let longitude = coordinate.longitude * .pi / 180
        return SIMD3(
            cos(latitude) * sin(longitude) * ecefRadius,
            -sin(latitude) * ecefRadius,
            cos(latitude) * cos(longitude) * ecefRadius
        )
    }

    /// `value` as a float and the float's error: hi + lo carries a double's
    /// precision through the GPU's floats.
    static func split(_ value: SIMD2<Double>) -> (hi: SIMD2<Float>, lo: SIMD2<Float>) {
        let hi = SIMD2<Float>(Float(value.x), Float(value.y))
        let lo = SIMD2<Float>(Float(value.x - Double(hi.x)), Float(value.y - Double(hi.y)))
        return (hi, lo)
    }

    /// A horizontal Mercator distance brought into [-0.5, 0.5]: the nearest
    /// copy of the world, so a face across the antimeridian stays on screen.
    static func wrapped(_ delta: Double) -> Double {
        delta - delta.rounded()
    }
}
