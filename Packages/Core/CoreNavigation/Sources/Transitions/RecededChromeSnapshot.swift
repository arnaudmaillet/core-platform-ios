import UIKit

/// What a depth view's layer looked like before the receded chrome was put on
/// it, held until the chrome comes off. The FIRST apply wins: a dismissal
/// re-applies over a present's chrome that was cleared, and a re-apply over
/// chrome still on would otherwise snapshot the chrome itself.
@MainActor
enum RecededChromeSnapshot {
    struct Values {
        let cornerRadius: CGFloat
        let cornerCurve: CALayerCornerCurve
        let masksToBounds: Bool
    }

    private struct Entry {
        weak var layer: CALayer?
        let values: Values
    }

    private static var entries: [ObjectIdentifier: Entry] = [:]

    static func take(of layer: CALayer) {
        entries = entries.filter { $0.value.layer != nil }
        let key = ObjectIdentifier(layer)
        guard entries[key] == nil else { return }
        entries[key] = Entry(layer: layer, values: Values(
            cornerRadius: layer.cornerRadius,
            cornerCurve: layer.cornerCurve,
            masksToBounds: layer.masksToBounds
        ))
    }

    static func release(of layer: CALayer) -> Values? {
        let key = ObjectIdentifier(layer)
        defer { entries[key] = nil }
        guard let entry = entries[key], entry.layer === layer else { return nil }
        return entry.values
    }
}
