import LaunchArguments
import QuartzCore
import UIKit

/// Where the lifted lens and the title it redraws sit, up and down: on the
/// row's line, where the row is DRAWN (#1905, #2905).
///
/// ⚠️ **THE ROW'S GIVE IS IN THE PRESENTATION TREE ONLY.** Held and pulled,
/// the bar gives with the finger: UIKit moves its host as an in-flight
/// animation the model never sees. The plain titles and the capsule are drawn
/// where the presentation puts them; the lens lives in the window, outside
/// that host, so it has to be moved by hand, and its title with it. Placed
/// from the model, the title in the lens stayed ~6 pt above "Channels" and
/// "History" on a pull down (the owner's device, 2026-12-13): it lagged by
/// exactly the give.
///
/// **The rule, Apple's segmented control's:** the lens and its title ride
/// the row's give together, so the title inside the lens is always on the
/// line of the titles outside it, at every frame of a press, a pull and the
/// release, and centred in the lens. #1905's rule stands: the lens never
/// leaves the row's line. It moves with the row, not with the finger.
extension SelectorLiquidLens {
    /// The lens and its title's overlay, placed on the row as drawn.
    struct RowPlacement: Equatable {
        /// The lens, in the glass's space.
        let lens: CGRect
        /// The overlay's vertical origin (`overlayOriginY`).
        let overlayOriginY: CGFloat
    }

    /// All in the glass's space: the lens through the presentation tree
    /// (`lensShown`) and the model (`lensModel`), the titles' row the same
    /// two ways (`rowShown`, `rowModel`), and `mapped`, the presentation's
    /// glass → titles mapping of the square (0, 0, 100, 100). The row's give
    /// (`rowShift`) moves the lens's line. Pure, for tests.
    ///
    /// ⚠️ **THE PRESS STRETCHES THE BAR UPRIGHT, NOT ACROSS.** Held, UIKit's
    /// interactive glass scales its host ×1.0–1.1 across and ×1.1–1.2 up and
    /// down (`UIPlatformGlassInteractionView`, traced on the owner's device,
    /// 2026-12-13), so the titles' row drops ~2 pt. The shader maps glass to
    /// titles with ONE scale, the horizontal; drawn with it, the title in the
    /// lens sat 6–7 pt above "Requests" and "Suggestions". The vertical
    /// origin takes the vertical scale's difference at the lens's centre, so
    /// the shader samples there exactly what the presentation draws there:
    /// the row's title, on its line.
    static func placedOnTheRow(
        lensShown: CGRect, lensModel: CGRect, rowShown: CGRect, rowModel: CGRect, mapped: CGRect
    ) -> RowPlacement {
        let shift = rowShift(shown: rowShown, model: rowModel)
        let lens = onTheRow(shown: lensShown, model: lensModel.offsetBy(dx: 0, dy: shift))
        let origin = overlayOriginY(lensCentreY: lens.midY, mapped: mapped)
        return RowPlacement(lens: lens, overlayOriginY: origin)
    }

    /// The overlay's vertical origin for the shader's one (horizontal) scale
    /// that samples, at `lensCentreY`, the titles point the presentation's
    /// mapping `mapped` puts there: `glass·sx + origin == minY + glass·sy`.
    /// Pure, for tests.
    static func overlayOriginY(lensCentreY: CGFloat, mapped: CGRect) -> CGFloat {
        let across = mapped.width / 100
        let upright = mapped.height / 100
        return mapped.minY + lensCentreY * (upright - across)
    }

    /// How far the presentation tree draws the row below where the model
    /// puts it (negative: above), at its centre: the bar's give (#2905).
    static func rowShift(shown: CGRect, model: CGRect) -> CGFloat {
        shown.midY - model.midY
    }

    /// `shown`'s horizontal and size, centred on `model`'s vertical centre:
    /// the lens on the row's line, wherever the finger pulls it (#1905).
    /// Pure, for tests.
    static func onTheRow(shown: CGRect, model: CGRect) -> CGRect {
        CGRect(x: shown.minX, y: model.midY - shown.height / 2, width: shown.width, height: shown.height)
    }

    /// `rect` in `from`'s space → `to`'s, through the presentation layers
    /// when there are any (an in-flight transform on an ancestor counts).
    static func presentationConvert(_ rect: CGRect, from: UIView, to: UIView) -> (rect: CGRect, live: Bool) {
        guard let source = from.layer.presentation(), let target = to.layer.presentation() else {
            return (from.convert(rect, to: to), false)
        }
        return (source.convert(rect, to: target), true)
    }

    #if DEBUG
    /// `-lens-trace` (#1905, #2905): a line per frame drawn while the lens is
    /// held, to read on a DEVICE where the row and the lens are drawn (the
    /// simulator's injected touches never drive UIKit's interactive glass).
    /// All in the glass's space, which is the window's grown by
    /// `glassMargin`:
    /// - `model`/`shown`: the lens's centre through the model and as drawn;
    /// - `give`: the row's shift in the presentation tree (`rowShift`);
    /// - `overlay`: where the lens draws the title under it, and `under`,
    ///   where the row draws that title: they agree when the title in the
    ///   lens is on the row's line;
    /// - `titles`: each title's shown centre, the lens's own among them;
    /// - `lean`: every ancestor of the strip whose presentation transform is
    ///   not the identity, with its scale and shift.
    static let traces = LaunchArgument.lensTrace.isPassed()

    func trace(
        lens: CGRect, shown: CGRect, give: CGFloat, overlay: (origin: CGFloat, scale: CGFloat), press: CGFloat,
        in space: UIView
    ) {
        let model = space.convert(lens, to: glass)
        func fmt(_ value: CGFloat) -> String { String(format: "%.1f", Double(value)) }
        var titleCentres: [String] = []
        var under = CGFloat.nan, drawn = CGFloat.nan
        if let titles {
            for title in titles.subviews where !title.isHidden {
                let rect = Self.presentationConvert(title.bounds, from: title, to: glass).rect
                titleCentres.append("(\(fmt(rect.midX)),\(fmt(rect.midY)))")
                if rect.minX <= shown.midX, shown.midX < rect.maxX {
                    under = rect.midY
                    // The glass y where the overlay draws that title's centre.
                    drawn = (title.convert(title.bounds, to: titles).midY - overlay.origin) / overlay.scale
                }
            }
        }
        var leans: [String] = []
        var view: UIView? = space
        while let current = view, current !== glass.superview {
            if let layer = current.layer.presentation(), !CATransform3DIsIdentity(layer.transform) {
                let transform = layer.transform
                let scale = "s=(\(fmt(transform.m11)),\(fmt(transform.m22)))"
                leans.append("\(type(of: current)) \(scale) t=(\(fmt(transform.m41)),\(fmt(transform.m42)))")
            }
            view = current.superview
        }
        let parts: [String] = [
            String(format: "[lens] %.3f", CACurrentMediaTime()),
            "press=\(fmt(press))",
            "model=(\(fmt(model.midX)),\(fmt(model.midY)))",
            "shown=(\(fmt(shown.midX)),\(fmt(shown.midY)))",
            "give=\(fmt(give)) overlay=\(fmt(drawn)) under=\(fmt(under))",
            "size=\(fmt(shown.width))x\(fmt(shown.height))",
            "titles=\(titleCentres.joined(separator: " "))",
            "lean=[\(leans.joined(separator: "; "))]",
        ]
        print(parts.joined(separator: " "))
    }
    #endif
}
