import Foundation

// A preview closing under a finger (#3249). Its neighbours stand where they
// were, right under it: back in its priority place at once, it would shrink
// behind them, their faces showing over its picture. So it stays over them
// till it is small again — under the halo and the face heard next (#2814).

/// Which faces still shrink from a preview the finger left.
struct MapFloatLift {
    /// The faces to lift, the last one left on top.
    private(set) var shrinking: [String] = []
    private var top: String?

    /// One frame: `top` is the heard face, `floats` whether a finger holds its
    /// neighbours still, `isLarge` whether a face still stands over them.
    mutating func step(top now: String?, floats: Bool, isLarge: (String) -> Bool) {
        if let top, top != now {
            shrinking.removeAll { $0 == top }
            shrinking.append(top)
        }
        // With no finger down the heard face's neighbours make room: nothing
        // to lift, but what a finger left keeps shrinking.
        top = floats ? now : nil
        shrinking.removeAll { $0 == now || !isLarge($0) }
    }
}

extension MapFacesScene {
    /// The halo's lift with, under it, the faces still shrinking.
    func liftOfFrame() -> (belowHalo: [String], aboveHalo: [String]) {
        var lift = haloLift
        floatLift.step(top: placedTops.first, floats: heardFloats) { id in
            guard let record = model.records[id] else { return false }
            // Still laid as the heard one, or on its way to its plain size.
            return record.tier == .topFirst || record.current.scale > record.motion.target.scale * 1.05
        }
        lift.belowHalo = floatLift.shrinking.filter { !lift.aboveHalo.contains($0) && !lift.belowHalo.contains($0) }
            + lift.belowHalo
        return lift
    }
}
