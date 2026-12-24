import CoreGraphics

/// Where the places' names go (#3103): each under the lowest of its place's
/// faces with room (#3161), a few at once, never touching another face,
/// another name or the screen's edge.
///
/// ```
///        ╭────╮                 ╭──────╮
///        │    │                 │ heard│
///        ╰────╯                 ╰──(🔇)╯
///         Paris              ( Lyon · 214 )   ← one count, always shown;
///       quiet grey                               the faces make room for it
/// ```
///
/// Pure: the canvas hands it the faces as the last layout laid them.
enum MapPlaceLabelPlan {
    /// A face, or a dot, on the screen: its outline and what hangs under it.
    struct Face: Equatable {
        let id: String
        let frame: CGRect
    }

    /// A place that may be named: how much it holds, its name's size, and its
    /// faces.
    struct Place: Equatable {
        let id: String
        let weight: Int
        let size: CGSize
        let faces: [String]
    }

    /// The most names at once: more is a list, not a map.
    static let limit = 8
    /// The air between a face and its name.
    static let gap: CGFloat = 3
    /// The air between the heard face and the count: its halo's.
    static let countGap: CGFloat = 9
    /// How far beside its face the count of a dot may stand, the least first,
    /// in points: by a few points a neighbour would leave it no room (#3142).
    static let countNudges: [CGFloat] = [0, -6, 6, -12, 12, -18, 18, -24, 24]
    /// The air a name keeps from any other face, badge or name.
    static let clearance: CGFloat = 3
    /// The air a name keeps from the screen's edge.
    static let edge: CGFloat = 6
    /// A face's outline of half size `halves`, down to the end of the round
    /// badge `mark` wide that hangs under it (0: none): what a label hangs
    /// from.
    static func frame(centre: CGPoint, halves: (width: Double, height: Double), mark: Double) -> CGRect {
        let below = mark > 0
            ? max(halves.height, MapFaceMark.centreOffset(halfHeight: halves.height, diameter: mark) + mark / 2)
            : halves.height
        return CGRect(
            x: Double(centre.x) - halves.width, y: Double(centre.y) - halves.height,
            width: 2 * halves.width, height: halves.height + below
        )
    }

    /// A ring's own dot round `point`.
    static func dot(at point: CGPoint) -> CGRect {
        let side = PlacementFlower.dotDiameter
        return CGRect(x: Double(point.x) - side / 2, y: Double(point.y) - side / 2, width: side, height: side)
    }

    /// A label of `size` centred under `face`, or `nudge` points beside.
    static func spot(under face: CGRect, size: CGSize, gap: CGFloat, nudge: CGFloat = 0) -> CGRect {
        CGRect(x: face.midX - size.width / 2 + nudge, y: face.maxY + gap, width: size.width, height: size.height)
    }

    /// What the labels keep clear of, and where they may stand.
    struct Room {
        let faces: [Face]
        /// The rings' own dots.
        var dots: [CGRect] = []
        /// The whole screen, and the chrome on it. Nil: anywhere.
        var screen: CGRect?
        var chrome: [CGRect] = []
        /// The globe's disc: past it is space, no place for a name.
        var disc: PlacementProjection.Disc?
        /// The count's label and the reticle.
        var taken: [CGRect] = []

        /// Whether `label`, under face `own`, touches nothing and is whole.
        func holds(_ label: CGRect, under own: String) -> Bool {
            let wide = label.insetBy(dx: -clearance, dy: 0)
            let airy = label.insetBy(dx: -clearance, dy: -clearance)
            guard screen?.insetBy(dx: edge, dy: edge).contains(label) ?? true,
                  !chrome.contains(where: { $0.intersects(label) }), !taken.contains(where: { $0.intersects(wide) }),
                  !dots.contains(where: { $0.intersects(label) }),
                  !faces.contains(where: { $0.id != own && $0.frame.intersects(airy) }) else { return false }
            let outline = PlacementFlower.Outline(
                halfWidth: Double(label.width) / 2, halfHeight: Double(label.height) / 2, corner: 0
            )
            return disc?.contains(outline, at: CGPoint(x: label.midX, y: label.midY)) ?? true
        }

        /// The faces alone, wherever the map stands: what a pan leaves as it
        /// is.
        var anywhere: Room { Room(faces: faces, dots: dots) }
    }

    /// The lowest of `ids` on the screen with room for a label of `size`
    /// under it: round a dot, the room is under the ring, not in it. Each is
    /// tried with every one of `nudges`, centred on every face first; `kept`,
    /// the face it hangs under already, before them all.
    static func face(
        for size: CGSize, among ids: [String], gap: CGFloat, nudges: [CGFloat] = [0], keeping kept: String? = nil,
        in room: Room
    ) -> (id: String, label: CGRect, nudge: CGFloat)? {
        let own = room.faces.filter { ids.contains($0.id) }.sorted { one, other in
            if (one.id == kept) != (other.id == kept) { return one.id == kept }
            return one.frame.maxY != other.frame.maxY ? one.frame.maxY > other.frame.maxY : one.id < other.id
        }
        for nudge in nudges {
            for face in own {
                let label = spot(under: face.frame, size: size, gap: gap, nudge: nudge)
                if room.holds(label, under: face.id) { return (face.id, label, nudge) }
            }
        }
        return nil
    }

    /// What the names are at a layout.
    struct Names: Equatable {
        /// The face each place's name hangs under, on the screen or not.
        var faces: [String: String] = [:]
        /// The places named now.
        var shown: Set<String> = []
    }

    /// The face each place's name goes under: the places holding the most
    /// first, each where it touches nothing (`Room`), under the face it has
    /// already (`kept`) while that one has room. A place with no such face is
    /// left out: no name is ever cut or laid over a face.
    ///
    /// ⚠️ A PAN MOVES NO NAME FROM A FACE TO ANOTHER (#2890, #3161): the face
    /// is chosen among the faces alone, wherever the screen, its bars and the
    /// reticle stand. On those, the name goes, and comes back under the same
    /// face. `limit` at most show.
    static func names(_ places: [Place], keeping kept: [String: String] = [:], in room: Room) -> Names {
        var anywhere = room.anywhere
        var names = Names()
        let ordered = places.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.id < $1.id }
        for place in ordered {
            guard let found = face(
                for: place.size, among: place.faces, gap: gap, keeping: kept[place.id], in: anywhere
            ) else { continue }
            anywhere.taken.append(found.label)
            names.faces[place.id] = found.id
            if names.shown.count < limit, room.holds(found.label, under: found.id) { names.shown.insert(place.id) }
        }
        return names
    }
}
