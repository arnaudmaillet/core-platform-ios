import simd

/// ONE rule for a map face's rim (#2792, the owner 2026-12-08): an icon
/// floats BARE — no white rim, the map round it and in its badge's cut; a
/// media's cover, a person's avatar and a name on its ground keep the rim.
/// On the map and in the flight alike, so a face never gains or loses a ring
/// at the tap.
///
/// ⚠️ THE AVATAR WEARS IT (the owner on the device, 2026-12-08, reversing
/// the first pass of #2792 that let it float bare): "les annotations de
/// visage doivent avoir les contours blancs, comme les annotations de type
/// media".
///
/// | kind   | rim  |
/// |--------|------|
/// | cover  | yes  |
/// | name   | yes  |
/// | avatar | yes  |
/// | icon   | bare |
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
        case .cover, .name, .avatar: true
        case .icon: false
        }
    }

    /// Whether a rimmed face of `kind` wears its rim ROUND its mark's cut —
    /// the rim englobes the picture only, the map in the cut — rather than
    /// closing the outline over it (the owner on the device, 2026-12-08, of
    /// the avatar: "le contour blanc doit contourner le badge, il doit
    /// englober seulement l'avatar, pas le badge"). A cover and a name keep
    /// the closed outline.
    static func rimFollowsCut(_ kind: Kind) -> Bool { kind == .avatar }

    /// The rim's width, in points.
    static let width: Float = 1.5

    /// The rim's colour on a light or a dark map.
    static func color(dark: Bool) -> SIMD4<Float> {
        dark ? SIMD4(0.11, 0.11, 0.13, 1) : SIMD4(1, 1, 1, 1)
    }
}
