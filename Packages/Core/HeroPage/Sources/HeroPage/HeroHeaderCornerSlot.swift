import DesignSystem
import UIKit

// MARK: - The margin line and the trailing corner (#2914)

extension HeroHeaderView {
    /// The navigation bar's margin at each end for a header `width` wide
    /// (`BarSelectorBudget.margin(forBarWidth:)`: 20 pt from 414 pt up, 16
    /// below): the line the bell and the bar's trailing capsule stand on,
    /// and on a band card the avatar's leading edge and ✎'s trailing one
    /// (the owner's variant C, 2026-12-13).
    public static func marginLine(forWidth width: CGFloat) -> CGFloat {
        BarSelectorBudget.margin(forBarWidth: width)
    }

    /// A band card's bottom corners for a header `width` wide: concentric
    /// with a bar bubble (`HeroTray.bubbleSize`) standing on the margin line
    /// in the card's corner — the card's inset from the line, plus the
    /// bubble's radius. 30 pt on a 440 pt phone, 26 on a 402 pt one ("the
    /// radius follows the margin on small screens", the owner).
    ///
    /// The hero banner's alone: the app's other cards keep
    /// `Surface.cardCornerRadius`.
    public static func bandFootCornerRadius(forWidth width: CGFloat) -> CGFloat {
        let fromCard = marginLine(forWidth: width) - Metrics.bandCardInset
        return fromCard + HeroTray.bubbleSize / 2
    }

    /// How far a round view `side` points across stands from the banner's
    /// right and bottom edges to be CONCENTRIC with its bottom-right corner:
    /// the corner's radius less the view's, so the two arcs share a centre.
    /// Read from the two radii, never written down: it follows either.
    public static func concentricCornerInset(side: CGFloat, width: CGFloat) -> CGFloat {
        max(0, bandFootCornerRadius(forWidth: width) - side / 2)
    }

    /// The view standing in the banner's bottom-right corner, if any.
    public var trailingCornerAccessory: UIView? { cornerSlot.accessory }

    /// Stands `accessory`, a round control `side` points across, in the
    /// banner's bottom-right corner — or clears the corner (nil). A page kind
    /// fills it or leaves it empty (the own profile's ✎, #2914); see
    /// `HeroHeaderCornerSlot` for where it stands and what it moves.
    public func setTrailingCornerAccessory(_ accessory: UIView?, side: CGFloat) {
        cornerSlot.install(accessory, side: side)
    }
}

/// The header's edges on a band card (#2914, the owner 2026-12-13, variant
/// C): the identity row runs from margin line to margin line — the bar's
/// own (`HeroHeaderView.marginLine(forWidth:)`) — and the trailing corner
/// holds one round control, on that line, concentric with the card.
///
/// ```
///   │←m→╭──────────────────────────────╮
///   │   │  🔔                 [⋯ ⚙]    │   m = the bar's margin
///   │   │        ~~~ picture ~~~       │
///   │  ◯│  Name ▾               ╭──╮   │   ✎'s right edge on m, its inset
///   │ (◯) @handle               ╰──╯   │   from the card = R − its radius
///   │   ╰──────────────────────────────╯
///   │ ◯  41   12   3.5K                    the avatar's left edge on m
/// ```
///
/// - **Concentric with the banner's corner**: the card's foot radius follows
///   the margin (`bandFootCornerRadius(forWidth:)`), so a bubble on the
///   margin line sits `concentricCornerInset` inside the card's right and
///   foot. It rides the banner's foot: it scrolls with the card and holds
///   the corner while a pull down stretches the picture above.
/// - **The name block centres on it**: on a band the corner decides where
///   the name and the @handle stand (in place of the handle's baseline rule,
///   free of their half's foot); the block starts after the avatar and keeps
///   clear of the accessory by `nameGap`, so a long name ends in "…" first.
/// - **With no picture** (`HeroBannerFormat.none`) it stands on the margin
///   line, level with the name block, which keeps its place.
/// - **VoiceOver reads it right after the name and the @handle.**
/// - An empty corner changes nothing but the shared grid: someone else's
///   profile, a place.
@MainActor
final class HeroHeaderCornerSlot {
    /// The air between the name block's trailing end and the accessory.
    static let nameGap: CGFloat = Spacing.sm

    private unowned let header: HeroHeaderView
    private(set) var accessory: UIView?
    private var side: CGFloat = 0
    /// The header's width the grid was read for: the bar's margin follows it.
    private(set) var width: CGFloat = 0
    /// Its size, the name's room and the name's centre on it.
    private var standing: [NSLayoutConstraint] = []
    /// Its right edge on the margin line.
    private var trailing: NSLayoutConstraint?
    /// A band's: its foot on the banner's, concentric. Rebuilt with the
    /// banner's own constraints (`bindToBanner`) — a banner moved out of the
    /// header takes every constraint naming it along.
    private var bandFoot: NSLayoutConstraint?

    init(header: HeroHeaderView) {
        self.header = header
    }

    private var margin: CGFloat { HeroHeaderView.marginLine(forWidth: width) }
    private var inset: CGFloat { HeroHeaderView.concentricCornerInset(side: side, width: width) }

    /// The grid for the header's `width`, when it changes: the row's insets,
    /// the card's foot corners, the accessory's place.
    func applyWidth(_ width: CGFloat) {
        guard width > 0, width != self.width else { return }
        self.width = width
        applyRowInsets()
        header.applyBandCard()
        trailing?.constant = -margin
        bandFoot?.constant = -inset
    }

    /// On a band, the identity row from margin line to margin line: its
    /// insets inside the column (`HeroHeaderView.pageMargin`) — none on a
    /// 440 pt phone, −4 pt on a 402 pt one. With no picture, the column's.
    func applyRowInsets() {
        let row = header.bannerFormat == .band ? margin - HeroHeaderView.pageMargin : 0
        header.topRow.isLayoutMarginsRelativeArrangement = true
        header.topRow.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: row, bottom: 0, trailing: row)
    }

    func install(_ view: UIView?, side: CGFloat) {
        guard view !== accessory || side != self.side else { return }
        NSLayoutConstraint.deactivate(standing + [trailing].compactMap { $0 })
        standing = []
        trailing = nil
        accessory?.removeFromSuperview()
        accessory = view
        self.side = side
        if let view {
            view.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(view)
            let right = view.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -margin)
            trailing = right
            standing = [
                view.widthAnchor.constraint(equalToConstant: side),
                view.heightAnchor.constraint(equalToConstant: side),
                view.centerYAnchor.constraint(equalTo: header.nameBlock.centerYAnchor),
                header.nameBlock.trailingAnchor.constraint(
                    lessThanOrEqualTo: view.leadingAnchor, constant: -Self.nameGap
                ),
            ]
            NSLayoutConstraint.activate(standing + [right])
        }
        bindToBanner()
        applyBannerFormat()
        applyReadingOrder()
        header.noteLayoutChange()
        header.setNeedsLayout()
    }

    /// The accessory's foot on the banner's, after the banner was (re)placed.
    func bindToBanner() {
        bandFoot?.isActive = false
        bandFoot = accessory.map {
            $0.bottomAnchor.constraint(equalTo: header.bannerView.bottomAnchor, constant: -inset)
        }
    }

    /// The name block's vertical rule for the banner's shape: on a band, the
    /// handle's baseline over the foot — or, with an accessory, centred on
    /// it, the accessory concentric with the corner.
    func applyBannerFormat() {
        let band = header.bannerFormat == .band
        let centred = band && accessory != nil
        header.bandHandleBaseline?.isActive = band && accessory == nil
        // ⚠️ FREE OF ITS HALF'S FOOT while centred: concentric, the
        // accessory's centre stands a few points under the handle's baseline
        // rule, and a required floor would pull it off the corner.
        header.nameBlockFloor?.isActive = !centred
        bandFoot?.isActive = centred
    }

    /// Name, @handle, then the accessory, then the rest of the column.
    private func applyReadingOrder() {
        guard let accessory else {
            header.accessibilityElements = nil
            return
        }
        let avatar: [Any] = header.topRow.arrangedSubviews.first.map { [$0] } ?? []
        let rest: [Any] = header.identityBlock.map { Array($0.arrangedSubviews.dropFirst()) } ?? []
        header.accessibilityElements = avatar + [header.nameBlock, accessory, header.statsRow] + rest
    }
}

extension NSLayoutConstraint {
    /// The constraint at `priority`, for a builder's list (ThreadKit, Upload
    /// and Feed each keep a private copy).
    func withPriority(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
