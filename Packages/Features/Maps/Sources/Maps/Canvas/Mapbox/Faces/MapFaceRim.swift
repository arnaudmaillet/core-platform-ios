import simd

/// ONE rule for a map face's rim (#2792, the owner 2026-12-08): a picture of
/// a person or an icon floats BARE — no white rim, the map round it and in
/// its badge's cut; a media's cover and a name on its ground keep the rim.
/// On the map and in the flight alike, so a face never gains or loses a ring
/// at the tap.
///
/// | kind   | rim  |
/// |--------|------|
/// | cover  | yes  |
/// | name   | yes  |
/// | icon   | bare |
/// | avatar | bare |
///
/// Every reader asks here, none tests the kind by hand: the faces engine
/// (`MapFacePicture.isBare` → the shader's `bare` flag, and where its halo
/// starts), the flight card (`PinCardView.wearsRim`: its border, ring and
/// shadow, `zoomRestingRim`), the zoom (`MapPinZoomSource` wears the ring
/// only when rimmed) and the reveal (`MapPinRevealSource`'s ground).
enum MapFaceRim {
    enum Kind: CaseIterable, Sendable {
        case cover
        case name
        case icon
        case avatar
    }

    /// Whether a face of `kind` wears the rim.
    static func wearsRim(_ kind: Kind) -> Bool {
        switch kind {
        case .cover, .name: true
        case .icon, .avatar: false
        }
    }

    /// The rim's width, in points.
    static let width: Float = 1.5

    /// The rim's colour on a light or a dark map.
    static func color(dark: Bool) -> SIMD4<Float> {
        dark ? SIMD4(0.11, 0.11, 0.13, 1) : SIMD4(1, 1, 1, 1)
    }
}
