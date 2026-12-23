import CoreGraphics

/// Where the places' names go (#3103): each under its place's face, a few at
/// once, never touching another face, another name or the screen's edge.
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
    /// faces, the first to be named first.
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
    /// The air a name keeps from any other face or name.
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

    /// A label of `size` centred under `face`, or `nudge` points beside.
    static func spot(under face: CGRect, size: CGSize, gap: CGFloat, nudge: CGFloat = 0) -> CGRect {
        CGRect(x: face.midX - size.width / 2 + nudge, y: face.maxY + gap, width: size.width, height: size.height)
    }

    /// What the labels keep clear of, and where they may stand.
    struct Room {
        let faces: [Face]
        /// The whole screen, and the chrome on it.
        let screen: CGRect
        var chrome: [CGRect] = []
        /// The globe's disc: past it is space, no place for a name.
        var disc: PlacementProjection.Disc?
        /// The count's label and the reticle.
        var taken: [CGRect] = []

        /// Whether `label`, under face `own`, touches nothing and is whole.
        func holds(_ label: CGRect, under own: String) -> Bool {
            let wide = label.insetBy(dx: -clearance, dy: 0)
            guard screen.insetBy(dx: edge, dy: edge).contains(label),
                  !chrome.contains(where: { $0.intersects(label) }), !taken.contains(where: { $0.intersects(wide) }),
                  !faces.contains(where: { $0.id != own && $0.frame.intersects(wide) }) else { return false }
            let outline = PlacementSpread.Outline(
                halfWidth: Double(label.width) / 2, halfHeight: Double(label.height) / 2, corner: 0
            )
            return disc?.contains(outline, at: CGPoint(x: label.midX, y: label.midY)) ?? true
        }
    }

    /// The first of `ids` with room for a label of `size` under it: a
    /// place's best face, then its others from the lowest on the screen up —
    /// where a flower's faces surround the best one, the room is under them.
    /// Each is tried with every one of `nudges`, centred on every face first.
    static func face(
        for size: CGSize, among ids: [String], gap: CGFloat, nudges: [CGFloat] = [0], in room: Room
    ) -> (id: String, label: CGRect, nudge: CGFloat)? {
        let own = room.faces.filter { ids.contains($0.id) }
        let best = ids.first.flatMap { id in own.first { $0.id == id } }
        let others = own.filter { $0.id != best?.id }.sorted {
            $0.frame.maxY != $1.frame.maxY ? $0.frame.maxY > $1.frame.maxY : $0.id < $1.id
        }
        for nudge in nudges {
            for face in [best].compactMap({ $0 }) + others {
                let label = spot(under: face.frame, size: size, gap: gap, nudge: nudge)
                if room.holds(label, under: face.id) { return (face.id, label, nudge) }
            }
        }
        return nil
    }

    /// The face each named place's name goes under: the places holding the
    /// most first, `limit` at most, each where it touches nothing (`Room`). A
    /// place with no such face is left out: no name is ever cut or laid over
    /// a face.
    static func names(_ places: [Place], in room: Room) -> [String: String] {
        var room = room
        var chosen: [String: String] = [:]
        let ordered = places.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.id < $1.id }
        for place in ordered where chosen.count < limit {
            guard let found = face(for: place.size, among: place.faces, gap: gap, in: room) else { continue }
            room.taken.append(found.label)
            chosen[place.id] = found.id
        }
        return chosen
    }
}
