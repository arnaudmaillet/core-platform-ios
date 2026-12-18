#if DEBUG
import LaunchArguments
import UIKit

/// `-scrim-instagram` (#3012, DEBUG): the whole bottom gradient of a media
/// page — the scrim above the progress line, comment band or not, and the
/// veil over the bar's mirror under it — replaced by Instagram's, as
/// measured over a white clip (the owner's screenshot), so the owner can set
/// it beside ours (`SnapPageScrim`, `SnapBarGround`) on the device from one
/// build. Measured from the line, wherever the line stands:
///
/// ```
///   flat                  ≥ 177 pt above the line (~270 pt above the bottom)
///   0.97 of white         107 pt above (200 pt)
///   0.90                   47 pt above (140 pt)
///   0.82                  at the line (93 pt above the bottom)
///   × (1 − 0.284 %/pt)    under it, ~0.61 at the bottom
/// ```
///
/// ⚠️ THE BAND IS DARKER THAN 0.82: the blurred picture the ramp fades in
/// over the line's last 20 pt, and the mirror under it, carry the band's own
/// darkening (`MediaBackdrop.darkening`, 0.2, in PostGrid). Laid over as is,
/// the curve gained that 0.2 over ~15 pt just above the line — the slope
/// several times Instagram's there. So the darkness above the line is
/// Instagram's × `bandFit`, the least that lets the band fit under it (0.79
/// at the line, not 0.82), the overlay takes away what the ramp's band
/// already darkens, row by row, and under the line the light falls on from
/// the line's as Instagram's does.
@MainActor
enum SnapInstagramScrim {
    /// Whether the page draws Instagram's gradient instead of ours.
    static let isOn = LaunchArgument.scrimInstagram.isPassed()
    /// Instagram's light over white, by points above the line, top down.
    static let knots: [(above: CGFloat, light: CGFloat)] = [(177, 1), (107, 0.97), (47, 0.90), (0, 0.82)]
    /// The share of the line's light lost per point under it.
    static let falloff: CGFloat = 0.00284
    /// `MediaBackdrop.darkening` (PostGrid's, internal there): what the
    /// band's picture already takes from the light.
    static let bandDarkening: CGFloat = 0.2
    /// Instagram's darkness above the line, scaled so the band's darkening
    /// fits under it where the ramp is whole (3 pt above the strip).
    static let bandFit: CGFloat = 1.17
    /// The overlay's height above the line: Instagram's flat top.
    static let height: CGFloat = 177
    /// The overlay's stops, in points.
    static let stopSpacing: CGFloat = 2

    /// The light the page leaves of a white clip `above` points above the
    /// line (negative: under it).
    static func light(above: CGFloat) -> CGFloat {
        guard above >= 0 else { return max(0, light(above: 0) * (1 + falloff * above)) }
        return 1 - bandFit * (1 - instagram(above: above))
    }

    /// Instagram's own light, between its knots.
    static func instagram(above: CGFloat) -> CGFloat {
        guard let top = knots.first, above < top.above else { return 1 }
        for (high, low) in zip(knots, knots.dropFirst()) where above >= low.above {
            return low.light + (high.light - low.light) * (above - low.above) / (high.above - low.above)
        }
        return knots.last?.light ?? 1
    }

    /// The ramp's fade `above` points above the line (`RampView.fadeStops`,
    /// whose bottom is the line).
    static func rampOpacity(above: CGFloat) -> CGFloat {
        let height = SnapBarGround.RampView.height
        guard above < height else { return 0 }
        let location = 1 - max(0, above) / height
        let stops = SnapBarGround.RampView.fadeStops
        for (high, low) in zip(stops, stops.dropFirst()) where location <= low.location {
            let span = low.location - high.location
            guard span > 0 else { return low.opacity }
            return high.opacity + (low.opacity - high.opacity) * (location - high.location) / span
        }
        return 1
    }

    /// The overlay's alpha `above` points above the line: what leaves
    /// `light` over the picture, which the ramp blurs into its darker band.
    static func overlayAlpha(above: CGFloat, ramp: Bool) -> CGFloat {
        let picture = 1 - bandDarkening * (ramp ? rampOpacity(above: above) : 0)
        return min(1, max(0, 1 - light(above: above) / picture))
    }

    /// The veil's alpha over the mirror `under` points under the line.
    static func veilAlpha(under: CGFloat) -> CGFloat {
        min(1, max(0, 1 - light(above: -under) / (1 - bandDarkening)))
    }
}

/// The overlay above the line: from `height` points above it to the line,
/// over the picture and the ramp, under the caption and the bar.
final class SnapInstagramScrimView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    private var ramp: Bool?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityIdentifier = "feed.snap.instagram-scrim"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Its stops, for a page whose ramp shows (`ramp`) or not.
    func update(ramp: Bool) {
        guard self.ramp != ramp, let gradient = layer as? CAGradientLayer else { return }
        self.ramp = ramp
        let height = SnapInstagramScrim.height
        let points = Array(stride(from: CGFloat(0), through: height, by: SnapInstagramScrim.stopSpacing))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.colors = points.map {
            UIColor.black.withAlphaComponent(SnapInstagramScrim.overlayAlpha(above: height - $0, ramp: ramp)).cgColor
        }
        gradient.locations = points.map { NSNumber(value: Double($0 / height)) }
        CATransaction.commit()
    }
}
#endif
