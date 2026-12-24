import CoreGraphics

extension MapboxCanvas {
    /// The heard face's speaker's seat (#3046, `MapSoundToggle`'s target):
    /// its round badge's cut as drawn now — centred below the face's bottom
    /// — and how far the speaker the shader draws there has faded in
    /// (`speakerShare(of:)`, #3070), in the last frame the map drew: it is
    /// read on each one (`MapFacesScene.onFrame`). Nil with no face heard, no
    /// seat, or a dot.
    var heardSeat: MapSoundSeat? {
        guard let id = faces.heardID, let frame = faces.lastFrame,
              let slot = faces.model.slot(of: id, placing: { frame.placed($0) }), let badge = slot.badge,
              let record = faces.model.records[id], record.seats else { return nil }
        return MapSoundSeat(
            centre: badge.centre, diameter: CGFloat(badge.radius * 2),
            share: CGFloat(faces.model.speakerShare(of: record))
        )
    }

    /// Face `id`'s drawn frame in the map view and its corner, as it is
    /// drawn now — its growth and morph included (#2931): what the
    /// face menu opens beside (#2995). Nil for a dot, a face not drawn, or
    /// while the last frame drew another camera.
    func faceFrame(of id: String) -> (frame: CGRect, corner: CGFloat)? {
        guard let frame = faces.freshFrame(map.cameraState),
              let slot = faces.model.slot(of: id, placing: { frame.placed($0) }), !slot.isDot else { return nil }
        let half = slot.halves
        let width = CGFloat(half.width), height = CGFloat(half.height)
        return (
            CGRect(x: slot.centre.x - width, y: slot.centre.y - height, width: width * 2, height: height * 2),
            CGFloat(slot.corner)
        )
    }

    /// Face `id`'s frame at its heard size where it stands on the map now,
    /// in the map view (#3064): what its menu opens under once the press has
    /// brought it onto the reticle and it is heard — the speaker's seat that
    /// hangs below it (#3046) included — whatever its growth has reached.
    /// Nil for a face not on the map.
    func heardFaceFrame(of id: String) -> CGRect? {
        guard let record = faces.model.records[id] else { return nil }
        let centre = map.point(for: record.drawnCoordinate)
        let shape = record.placementShape
        let radius = faces.model.placement.radius(of: .topFirst, shape: shape)
        let aspect = MapFacesModel.aspect(of: record, tier: .topFirst, showsFace: true)
        let halves = PlacementShape.halves(radius: radius, aspect: aspect)
        let seat = shape.markDiameter(at: .topFirst, faceDiameter: radius * 2)
        let below = seat > 0 ? MapFaceMark.centreOffset(halfHeight: halves.height, diameter: seat) + seat / 2 : 0
        let width = CGFloat(halves.width), top = CGFloat(halves.height), bottom = CGFloat(max(halves.height, below))
        return CGRect(x: centre.x - width, y: centre.y - top, width: width * 2, height: top + bottom)
    }
}
