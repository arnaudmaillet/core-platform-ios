import CoreGraphics

extension MapboxCanvas {
    /// The heard face's drawn frame in the map view and its corner (#2929):
    /// where its speaker sits (`MapSoundToggle`). Nil with no face heard, a
    /// dot, or while the last frame drew another camera.
    var heardFaceFrame: (frame: CGRect, corner: CGFloat)? {
        faces.heardID.flatMap { faceFrame(of: $0) }
    }

    /// Face `id`'s drawn frame in the map view and its corner, as it is
    /// drawn now — a swipe's growth and morph included (#2931): what the
    /// heard pill stands under (#2948). Nil for a dot, a face not drawn, or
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
