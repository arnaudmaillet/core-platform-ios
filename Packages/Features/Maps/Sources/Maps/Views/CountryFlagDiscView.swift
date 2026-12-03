import DesignSystem
import UIKit

/// The empty country's disc — the country's ROUND flag itself:
///
/// ```
///    ╭───╮          ╭───╮
///   │ 🇯🇵 │        │▓▓▓▓▓│
///    ╰───╯          ╰───🔒   locked: the flag darkened, the lock in the badge corner
/// ```
///
/// A country with nothing on the map — no marker of its posts stands for it —
/// is found by this disc at its label point, drawn to a bitmap for the flags'
/// layer (`MapboxCountryFlags`).
///
/// The disc IS the flag (`FlagPalette`'s round flag, edge to edge), under a
/// hairline that keeps a white flag (Japan) from melting into light tiles and
/// a dark one into dark tiles. Locked, the flag darkens and the lock takes
/// the badge's corner — the flag is already the face. A code without a round flag (none in the atlas) shows its emoji
/// on the map's ground instead.
///
/// The view is the disc and its badge, under the pin's shadow: what is drawn.
/// Two discs keep `collisionMargin` between them (`MapboxCountryFlagSpec`).
final class CountryFlagDiscView: UIView {
    /// The empty room around the disc that another disc may not enter.
    nonisolated static let collisionMargin = CGSize(width: 14, height: 12)
    /// The disc's diameter: a little under a text marker's, so an empty
    /// country reads as lighter than a country with something to show. The
    /// flags are rendered for exactly this size (`Scripts/import-circle-flags.py`).
    static let side: CGFloat = 40
    /// How dark a locked country's flag goes.
    static let lockedVeilAlpha: CGFloat = 0.45
    private static let hairlineWidth: CGFloat = 0.75

    private let disc = UIView()
    private let veil = UIView()
    private let flagView = UIImageView()
    private let badge = MapMarkerBadgeView()

    init() {
        let local = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        super.init(frame: local)
        // The pin's own lift — same shadow as a marker — on an explicit path.
        PinCardView.applyPinShadow(to: layer)
        layer.shadowPath = UIBezierPath(ovalIn: local).cgPath
        disc.frame = local
        disc.layer.cornerRadius = Self.side / 2
        disc.layer.cornerCurve = .circular
        // The hairline: a layer's border composites ABOVE its sublayers, so it
        // rims the flag and the veil alike.
        disc.layer.borderWidth = Self.hairlineWidth
        disc.clipsToBounds = true
        flagView.contentMode = .scaleAspectFit
        disc.addSubview(flagView)
        veil.frame = local
        veil.backgroundColor = UIColor.black.withAlphaComponent(Self.lockedVeilAlpha)
        disc.addSubview(veil)
        badge.center = MapMarkerBadgeView.center(in: local.size, cornerRadius: Self.side / 2)
        addSubview(disc)
        addSubview(badge)
        applyHairline()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.applyHairline()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// A dark hairline on the light map, a light one on the dark map: a white
    /// flag (Japan) never melts into light tiles, nor a dark one into dark
    /// tiles.
    static let hairlineColor = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.3)
            : UIColor(white: 0, alpha: 0.22)
    }

    private func applyHairline() {
        disc.layer.borderColor = Self.hairlineColor.resolvedColor(with: traitCollection).cgColor
    }

    /// Wears `code`'s round flag, darkened under a lock when `isLocked`.
    func configure(code: String, isLocked: Bool) {
        let flag = FlagPalette.entry(for: code)
        flagView.image = flag.image
        // The round flag fills the disc; an emoji sits on the map's ground,
        // inside it.
        let local = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        flagView.frame = flag.isRound ? local : local.insetBy(dx: 9, dy: 9)
        disc.backgroundColor = flag.isRound ? .clear : .systemBackground
        veil.isHidden = !isLocked
        badge.setBadge(isLocked ? .lock : nil)
    }

    /// What VoiceOver says for a disc (`MapboxAccessibilitySpec`).
    nonisolated static func accessibilityLabel(name: String, isLocked: Bool) -> String {
        isLocked ? "\(name), locked" : name
    }

    nonisolated static func accessibilityHint(isLocked: Bool) -> String {
        isLocked ? "Shows how to unlock it" : "Shows the country"
    }

    #if DEBUG
    var debugIsDarkened: Bool { !veil.isHidden }
    var debugBadge: MapMarkerDress.Badge? { badge.badge }
    var debugFlagImage: UIImage? { flagView.image }
    /// The flag's frame in the disc, and the disc's own.
    var debugFlagFrame: CGRect { flagView.frame }
    var debugDiscBounds: CGRect { disc.bounds }
    var debugVeilAlpha: CGFloat { veil.isHidden ? 0 : veil.backgroundColor?.cgColor.alpha ?? 0 }
    #endif
}
