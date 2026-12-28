import CoreGraphics
import Metal
import QuartzCore
import simd

/// The places' names on the map now (#3103): which face each hangs under and
/// how far it has faded in. Drawn by the faces' layer, in the frame its face
/// is drawn in.
///
/// ⚠️ NEVER VIEWS OVER THE MAP (#3070's lesson, the heard face's speaker): a
/// view laid over Metal faces trails them by a frame on a pan and keeps its
/// own clock while its face springs. A name is a quad placed from its face's
/// slot of THIS frame, under every face; the count, over them.
struct MapPlaceLabels: Equatable {
    /// One label under one face.
    struct Label: Equatable {
        let place: String
        let face: String
        var art: MapPlaceLabelArt
        /// How far beside its face it stands, for room.
        var nudge: CGFloat = 0
        /// The one count, in its bubble (`art.count`).
        var isCount: Bool { art.count != nil }
        /// How far it has faded in, and where it goes.
        var share = 0.0
        var isWanted = true

        /// The same label, its words or its look aside.
        func isSame(as other: Label) -> Bool {
            place == other.place && face == other.face && isCount == other.isCount
        }
    }

    /// The fade, in and out, in seconds: short and quiet.
    static let fade = 0.18

    private(set) var labels: [Label] = []
    private var time: Double?
    /// A finger on the count.
    var isPressed = false

    /// The count shown or coming, if any.
    var count: Label? { labels.first { $0.isCount && $0.isWanted } }

    /// `wanted` from now on: one already there keeps its fade, the others
    /// fade out where they are.
    mutating func show(_ wanted: [Label]) {
        var next = labels.map { label -> Label in
            var label = label
            if let again = wanted.first(where: { $0.isSame(as: label) }) {
                label.art = again.art
                label.nudge = again.nudge
                label.isWanted = true
            } else {
                label.isWanted = false
            }
            return label
        }
        for label in wanted where !next.contains(where: { $0.isSame(as: label) }) {
            var fresh = label
            fresh.share = 0
            fresh.isWanted = true
            next.append(fresh)
        }
        labels = next
    }

    /// Whether a fade is under way.
    var isMoving: Bool { labels.contains { $0.share != ($0.isWanted ? 1 : 0) } }

    /// One frame at `now`; the labels faded out go.
    mutating func step(at now: Double) {
        guard isMoving else {
            time = nil
            return
        }
        let elapsed = time.map { now - $0 } ?? 0
        time = now
        for index in labels.indices {
            labels[index].share = MapFaceMarkEase.approach(
                labels[index].share, labels[index].isWanted ? 1 : 0, elapsed: elapsed, duration: Self.fade
            )
        }
        labels.removeAll { !$0.isWanted && $0.share <= 0 }
    }
}

/// One label as the GPU draws it: its picture's key, its quad in the view's
/// points, its opacity.
struct MapPlaceLabelQuad: Equatable {
    let key: String
    let rect: CGRect
    let opacity: Float
}

/// A label's numbers, as the shader reads them (`PlaceLabel`).
struct MapPlaceLabelUniforms {
    /// The quad: x, y, width, height, in points, y down.
    var rect: SIMD4<Float>
    /// xy the screen in points, z the opacity.
    var view: SIMD4<Float>
}

/// The labels' Metal source, compiled with the faces' library
/// (`MapFacesShaders.library`): one textured quad, premultiplied.
enum MapPlaceLabelShaders {
    static let vertexName = "placeLabelVertex"
    static let fragmentName = "placeLabelFragment"

    static let source = """

    struct PlaceLabel { float4 rect; float4 view; };
    struct PlaceLabelOut { float4 position [[position]]; float2 uv; };

    vertex PlaceLabelOut placeLabelVertex(uint vid [[vertex_id]], constant PlaceLabel &label [[buffer(1)]]) {
        float2 corner = float2((vid & 1u) ? 1.0 : 0.0, (vid & 2u) ? 1.0 : 0.0);
        float2 pt = label.rect.xy + corner * label.rect.zw;
        PlaceLabelOut o;
        o.position = float4(pt.x / label.view.x * 2.0 - 1.0, 1.0 - pt.y / label.view.y * 2.0, 0.5, 1.0);
        o.uv = corner;
        return o;
    }

    fragment float4 placeLabelFragment(PlaceLabelOut in [[stage_in]], constant PlaceLabel &label [[buffer(1)]],
                                       texture2d<float> picture [[texture(0)]]) {
        constexpr sampler s(filter::linear, address::clamp_to_edge);
        return picture.sample(s, in.uv) * label.view.z;
    }
    """
}

// MARK: - The scene's labels

extension MapFacesScene {
    /// The labels this frame, each under its face as drawn now: the names
    /// under every face, the count over them. A label fades with its face —
    /// one turned into a dot, or whose twin flies (a hero), shows none, and
    /// comes back as the twin lands (`MapFaceReturn`).
    func placeLabelQuads(
        _ frame: MapFacesFrame, at now: CFTimeInterval
    ) -> (names: [MapPlaceLabelQuad], count: [MapPlaceLabelQuad]) {
        placeLabels.step(at: now)
        var names: [MapPlaceLabelQuad] = [], count: [MapPlaceLabelQuad] = []
        for label in placeLabels.labels {
            guard label.share > 0.01, let rect = placeLabelRect(label, in: frame),
                  let record = model.records[label.face] else { continue }
            let face = (1 - record.drawn.dot) * record.drawn.opacity
            let pressed = label.isCount && placeLabels.isPressed ? 0.6 : 1
            // Under a twin on its way home, as far as the landing has gone.
            let landed = record.isConcealed ? landing?.share(at: now) ?? 0 : 1
            let opacity = Float(min(max(label.share * face * pressed * landed, 0), 1))
            guard opacity > 0.01 else { continue }
            let key = label.art.key
            if !renderer.placeLabels.holds(key), let image = label.art.draw(),
               let pixels = MapTextTilePixels.of(image, key: key) {
                renderer.placeLabels.store(pixels)
            }
            let quad = MapPlaceLabelQuad(
                key: key, rect: rect.insetBy(dx: -MapPlaceLabelArt.margin, dy: -MapPlaceLabelArt.margin),
                opacity: opacity
            )
            if label.isCount { count.append(quad) } else { names.append(quad) }
        }
        return (names, count)
    }

    /// `label`'s frame in the view, its margin aside; nil while its face is
    /// not drawn. On whole pixels at rest, where a half one would blur it.
    func placeLabelRect(_ label: MapPlaceLabels.Label, in frame: MapFacesFrame) -> CGRect? {
        guard let slot = model.slot(
            of: label.face, includingHidden: isLanding(label.face), placing: { frame.placed($0) }
        ) else { return nil }
        let face = MapPlaceLabelPlan.frame(centre: slot.centre, halves: slot.halves, mark: slot.markDiameter * slot.radius)
        let gap = label.isCount ? MapPlaceLabelPlan.countGap : MapPlaceLabelPlan.gap
        var rect = MapPlaceLabelPlan.spot(under: face, size: label.art.size, gap: gap, nudge: label.nudge)
        if host?.facesCameraIsMoving != true, model.active.isEmpty {
            let pixels = label.art.scale
            rect.origin = CGPoint(
                x: (rect.minX * pixels).rounded() / pixels, y: (rect.minY * pixels).rounded() / pixels
            )
        }
        return rect
    }

    /// The count dims under a finger, as a face does (#2773).
    func pressPlaceCount(_ pressed: Bool) {
        guard placeLabels.isPressed != pressed else { return }
        placeLabels.isPressed = pressed
        setNeedsFrame()
    }

    /// The heard face's count changed size (its number came): the faces are
    /// laid again round it.
    func refreshHeardLabel() {
        let size = topIDs.first.flatMap { heardLabelSize?($0) }
        guard model.placement.heardLabel != size else { return }
        model.placement.heardLabel = size
        dataChanged()
    }

    /// `labels` from the next frame on.
    func setPlaceLabels(_ labels: [MapPlaceLabels.Label]) {
        let before = placeLabels
        placeLabels.show(labels)
        if placeLabels != before { setNeedsFrame() }
    }
}
