import CoreModels

/// Where a map hero takes off and lands (#2934): a face on the map, or a
/// person's face in the row, the stories' door.
///
/// One source flies both (`MapPinZoomSource`), so the row face is only
/// another end of the same flight: the same card (`PinCardView`), the same
/// session (`HeroPushSession`), the same landing and close-out as a face tap.
/// A flight out of a row face comes home to a row face: the person in front
/// at the close (`MapPinZoomSource.landing`).
enum MapHeroAnchor {
    case marker(any MapMarker)
    case rowFace(ProfileID)

    /// The map face, when it is one.
    var marker: (any MapMarker)? {
        guard case .marker(let marker) = self else { return nil }
        return marker
    }
}
