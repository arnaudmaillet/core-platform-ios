import CoreModels
import CoreNavigation
import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// One cell of the map's row (#2703, #2712): a person or a place, each in
/// its own Liquid Glass bubble. No names: a long press says who or what it
/// is (`MapFilterBarView`'s context menu).
///
/// - a **person** is the app's avatar (`AvatarView`), round, in a round
///   bubble;
/// - a **place** is the app's rounded tile (`AvatarShape.roundedTile`, #2673)
///   with its glyph — no place carries a cover yet — in a rounded-square
///   bubble;
/// - the **selection** fills the bubble with the primary colour (the owner
///   2026-12-04: "mettre tous les avatar dans des bulle liquidglass
///   individuelles que l'on fill en couleur primaire a la selection (du coup
///   retirer le liseré couleur primaire)") — the rings are gone, the
///   favourite's thin one with them;
/// - a **friend** wears the friends glyph on the face's corner
///   (`core.friends.fill`, #2603).
///
/// ⚠️ THE GLASS IS NEVER TRANSFORMED, NEVER FADED, NEVER TINTED (the app's
/// glass rules, `HoldRingDiscView`): the selection is a primary FILL laid
/// over the glass, which fades freely. The glass is INTERACTIVE (the owner,
/// 2026-12-04: "rendre les bulles liquidglass et leur contenu interagissable
/// (effet d'etirement au grab)"): the fill and the face live in its content
/// view, so the system's stretch under the finger carries them with it; no
/// press dip of our own on top. One `UIGlassEffect` per bubble, made on
/// window attach — never off a window (#46).
final class MapRowCell: UICollectionViewCell {
    enum Kind: Equatable {
        case person(MapFavorite, isFriend: Bool)
        case place(MapFavoritePlace)
    }

    /// The bubble: the face at the old row's size (its 48 pt pills held a
    /// 44 pt photo, the owner 2026-12-04: "rendre les elements plus grand,
    /// comme on avait avant") with a 4 pt rim of glass around it.
    static let side: CGFloat = 52
    /// The face inside it, leaving the rim of glass — the rim the selection
    /// fills.
    static let faceSide: CGFloat = 44
    /// A place's bubble corner. Glass takes corner radii only, not the
    /// tile's super-ellipse: this radius follows the tile's curve (n 2.6 at
    /// 44 pt is ≈ 17 pt) out by the rim.
    static let placeCornerRadius: CGFloat = 21
    /// The friends glyph's disc on the face's corner.
    static let badgeSide: CGFloat = 15
    /// The fill's fade, either way.
    static let fillDuration: TimeInterval = 0.2

    private(set) var kind: Kind?
    private(set) var isChosen = false

    private let glass = UIVisualEffectView(effect: nil)
    private let fill = UIView()
    private let fillShape = CAShapeLayer()
    private let face = UIView()
    private let avatar = AvatarView(diameter: MapRowCell.faceSide, size: .avatar)
    private let tile = UIView()
    private let tileGlyph = UIImageView()
    private let tileMask = CAShapeLayer()
    private let badge = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false

        // The fill is a shape, not a background colour: a plain fill beside
        // glass loses its corner to the glass's repaint (PLATFORM_TRAPS).
        fill.layer.addSublayer(fillShape)
        fill.alpha = 0

        tile.backgroundColor = .secondarySystemBackground
        tile.layer.mask = tileMask
        tileGlyph.tintColor = .secondaryLabel
        tileGlyph.contentMode = .center
        tileGlyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        tile.addSubview(tileGlyph)
        face.addSubview(avatar)
        face.addSubview(tile)

        // A bitmap, disc and glyph drawn together: in the glass's content
        // view a background colour and a template glyph are repainted as the
        // glass's ink (they showed black on the device, the owner
        // 2026-12-04), a photo-like image is drawn as is (#2051's rule).
        badge.contentMode = .center
        face.addSubview(badge)

        // The fill and the face ride in the glass's content view, so the
        // interactive glass's stretch carries them (#2712). The face is a
        // photo or a filled tile, and the fill a shape layer: no template
        // ink for the glass to turn vibrant (the initials are a bitmap,
        // #2051). The glass takes the touches its stretch answers; the cell
        // still selects through the collection view.
        contentView.addSubview(glass)
        fill.isUserInteractionEnabled = false
        face.isUserInteractionEnabled = false
        glass.contentView.addSubview(fill)
        glass.contentView.addSubview(face)
        isAccessibilityElement = true
        // The primary is a dynamic colour; a layer keeps a resolved one.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: MapRowCell, _) in
            cell.updateFillColor()
            cell.updateBadgeImage()
        }
        updateFillColor()
        updateBadgeImage()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The glass materialises on a window only (#46).
        if window != nil, glass.effect == nil {
            let effect = UIGlassEffect(style: .regular)
            effect.isInteractive = true
            glass.effect = effect
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatar.reset()
        kind = nil
    }

    func configure(_ kind: Kind, selected: Bool, pipeline: ImagePipeline?) {
        let samePerson: Bool = {
            if case .person(let old, _)? = self.kind, case .person(let new, _) = kind {
                return old.profileID == new.profileID && old.avatarURL == new.avatarURL
            }
            return false
        }()
        let sameItem = samePerson || (self.kind != nil && self.kind == kind)
        self.kind = kind
        avatar.isHidden = true
        tile.isHidden = true
        badge.isHidden = true
        switch kind {
        case .person(let person, let isFriend):
            avatar.isHidden = false
            badge.isHidden = !isFriend
            if !samePerson {
                avatar.setMonogram(MonogramAvatarView.monogram(name: person.title, handle: person.handle ?? ""))
                avatar.setPicture(person.avatarURL, pipeline: pipeline)
            }
            glass.cornerConfiguration = .capsule()
            accessibilityLabel = isFriend ? "\(person.title), friend" : person.title
        case .place(let place):
            tile.isHidden = false
            tileGlyph.image = UIImage.symbol(named: Self.glyph(for: place))
            glass.cornerConfiguration = .uniformCorners(radius: .fixed(Self.placeCornerRadius))
            accessibilityLabel = "\(place.name), place"
        }
        // A tap on the item on show fades its fill; a reused cell takes its
        // new state at once.
        setChosen(selected, animated: sameItem && window != nil)
        setNeedsLayout()
    }

    private func setChosen(_ chosen: Bool, animated: Bool) {
        isChosen = chosen
        accessibilityTraits = chosen ? [.button, .selected] : .button
        let change = { self.fill.alpha = chosen ? 1 : 0 }
        // A fade, not a motion: kept under Reduce Motion.
        if animated {
            UIView.animate(
                withDuration: Self.fillDuration, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState],
                animations: change
            )
        } else {
            change()
        }
    }

    /// Whether the bubble wears the primary fill: the selection. Tests.
    var isFilled: Bool { fill.alpha > 0.5 }
    /// Whether the bubble's glass has materialised. Tests.
    var hasGlass: Bool { glass.effect is UIGlassEffect }
    /// Whether the glass stretches under the finger, carrying the face and
    /// the fill (#2712). Tests.
    var stretchesWithContent: Bool {
        (glass.effect as? UIGlassEffect)?.isInteractive == true
            && face.superview === glass.contentView && fill.superview === glass.contentView
    }

    /// A place's glyph, the stand-in for a cover no place carries yet: a
    /// country's globe, a city's buildings.
    static func glyph(for place: MapFavoritePlace) -> String {
        guard let url = URL(string: place.url), let link = PlaceLink(url: url) else { return "mappin.and.ellipse" }
        switch link {
        case .country: return "globe.europe.africa.fill"
        case .city: return "building.2.fill"
        }
    }

    /// The friends badge for this appearance: the page's ground as a disc,
    /// the friends glyph in the label ink on it, flattened to one image
    /// that renders as drawn (`.alwaysOriginal`).
    private func updateBadgeImage() {
        badge.image = Self.badgeImage(for: traitCollection)
    }

    static func badgeImage(for traits: UITraitCollection) -> UIImage {
        let side = badgeSide
        let disc = UIColor.systemBackground.resolvedColor(with: traits)
        let ink = UIColor.label.resolvedColor(with: traits)
        let glyph = AppSymbol.friendsFill.image(UIImage.SymbolConfiguration(pointSize: 8, weight: .bold))?
            .withTintColor(ink, renderingMode: .alwaysOriginal)
        let format = UIGraphicsImageRendererFormat(for: traits)
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            disc.setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: side, height: side)).fill()
            if let glyph {
                glyph.draw(at: CGPoint(x: (side - glyph.size.width) / 2, y: (side - glyph.size.height) / 2))
            }
        }
        return image.withRenderingMode(.alwaysOriginal)
    }

    private func updateFillColor() {
        fillShape.fillColor = Palette.tint.resolvedColor(with: traitCollection).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = contentView.bounds
        let bubble = CGRect(
            x: (bounds.width - Self.side) / 2, y: (bounds.height - Self.side) / 2, width: Self.side, height: Self.side
        )
        glass.frame = bubble
        fill.frame = glass.bounds
        let isPlace = if case .place = kind { true } else { false }
        fillShape.path = (isPlace
            ? UIBezierPath(roundedRect: fill.bounds, cornerRadius: Self.placeCornerRadius)
            : UIBezierPath(ovalIn: fill.bounds)).cgPath
        face.bounds = CGRect(x: 0, y: 0, width: Self.faceSide, height: Self.faceSide)
        face.center = CGPoint(x: glass.bounds.midX, y: glass.bounds.midY)
        avatar.frame = face.bounds
        tile.frame = face.bounds
        tileGlyph.frame = tile.bounds
        tileMask.path = AvatarShape.roundedTile.path(in: tile.bounds).cgPath
        badge.frame = CGRect(
            x: Self.faceSide - Self.badgeSide + 2, y: Self.faceSide - Self.badgeSide + 2,
            width: Self.badgeSide, height: Self.badgeSide
        )
    }

}
