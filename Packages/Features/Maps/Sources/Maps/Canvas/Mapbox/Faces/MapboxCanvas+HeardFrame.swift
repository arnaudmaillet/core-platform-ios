import CoreGraphics

extension MapboxCanvas {
    /// The heard face's speaker's seat (#3046, `MapSoundToggle`): its round
    /// badge's cut as drawn now — centred below the face's bottom — and how
    /// far the speaker has faded in there (1 − `markShare(of:)`). Nil with no
    /// face heard, no seat, a dot, or while the last frame drew another
    /// camera.
    var heardSeat: MapSoundSeat? {
        guard let id = faces.heardID, let frame = faces.freshFrame(map.cameraState),
              let slot = faces.model.slot(of: id, placing: { frame.placed($0) }), let badge = slot.badge,
              let record = faces.model.records[id], record.seats else { return nil }
        return MapSoundSeat(
            centre: badge.centre, diameter: CGFloat(badge.radius * 2),
            share: CGFloat(1 - faces.model.markShare(of: record))
        )
    }

    /// Face `id`'s drawn frame in the map view and its corner, as it is
    /// drawn now — a swipe's growth and morph included (#2931): what the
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
}
