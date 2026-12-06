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
/// - a **friend** wears a dark oval at the bottom of the face with the
///   friends glyph in it (`core.friends.fill`, #2603), set in a cut-out of
///   the face (#2726): the corner badge stuck out of the circle and made
///   every friend's bubble read off-centre; a dome laid over the photo met
///   the circle in two sharp corners (the owner 2026-12-05: "faire une
///   decoupe dans l'avatar plutot que de superposer").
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
    /// The friend's oval (#2726), resting on the face's bottom: this wide…
    static let domeWidth: CGFloat = 16
    /// …and this tall, 32% of the face: with its gap, below a monogram's
    /// initials, which stay whole.
    static let domeHeight: CGFloat = 14
    /// The ring of glass between the oval and the face, cut out of the face.
    static let domeGap: CGFloat = 1.5
    /// The oval's ground, opaque in either appearance: the friends disc's
    /// dark grey (#2476), #48484A — the system's grey 3 in dark, pinned
    /// there for both. Opaque, since the cut shows glass, or the
    /// selection's fill, behind it.
    static let domeColor = UIColor.systemGray3.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
    /// The friends glyph in the oval, white: never the accent (#2656).
    static let domeGlyphSize: CGFloat = 9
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
    private let dome = UIImageView(image: MapRowCell.domeImage())
    /// The face's mask: the face less the oval's cut-out (`faceCut`), plus
    /// a whole face whose opacity closes the cut — so the cut fades with the
    /// oval, and a place's tile keeps its corners.
    private let faceMask = CALayer()
    private let cutFace = CAShapeLayer()
    private let wholeFace = CALayer()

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

        // A bitmap, oval and glyph drawn together: in the glass's content
        // view a background colour and a template glyph are repainted as the
        // glass's ink (the old badge showed black on the device, the owner
        // 2026-12-04), a photo-like image is drawn as is (#2051's rule). It
        // sits beside the face, not in it: the face is masked.
        dome.alpha = 0
        dome.isUserInteractionEnabled = false
        cutFace.fillColor = UIColor.black.cgColor
        wholeFace.backgroundColor = UIColor.black.cgColor
        faceMask.addSublayer(cutFace)
        faceMask.addSublayer(wholeFace)
        face.layer.mask = faceMask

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
        glass.contentView.addSubview(dome)
        isAccessibilityElement = true
        // The primary is a dynamic colour; a layer keeps a resolved one.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: MapRowCell, _) in
            cell.updateFillColor()
        }
        updateFillColor()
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
        var isFriend = false
        switch kind {
        case .person(let person, let friend):
            isFriend = friend
            avatar.isHidden = false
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
        // A friendship that changes on a bubble on show fades its dome in or
        // out, never pops (a fade: kept under Reduce Motion).
        setFriend(isFriend, animated: samePerson && window != nil)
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

    private func setFriend(_ friend: Bool, animated: Bool) {
        let alpha: CGFloat = friend ? 1 : 0
        guard dome.alpha != alpha else { return }
        let change = { self.dome.alpha = alpha }
        // The cut opens and closes with the oval, by the same fade.
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(Self.fillDuration)
        wholeFace.opacity = friend ? 0 : 1
        CATransaction.commit()
        if animated {
            UIView.animate(
                withDuration: Self.fillDuration, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState],
                animations: change
            )
        } else {
            change()
        }
    }

    /// Whether the face wears the friend's oval. Tests.
    var showsFriendDome: Bool { dome.alpha > 0.5 }
    /// Whether the face is cut out around the oval. Tests.
    var isCutForFriendDome: Bool { wholeFace.opacity < 0.5 }
    /// Whether the dome is fading in or out right now. Tests.
    var isFadingFriendDome: Bool { !(dome.layer.animationKeys() ?? []).isEmpty }

    /// Whether the bubble wears the primary fill: the selection. Tests.
    var isFilled: Bool { fill.alpha > 0.5 }
    /// Whether the bubble's glass has materialised. Tests.
    var hasGlass: Bool { glass.effect is UIGlassEffect }
    /// The long press's lift (#2757): the bubble as itself — its glass, the
    /// face with its circle and its friend's cut, the selection's fill —
    /// not the cell's square snapshot. Its path is the bubble's own outline,
    /// a circle for a person, the rounded square for a place, and the
    /// platter is clear: no rounded square behind a round bubble. The view's
    /// bounds ARE the path, `LiftedPreview`'s rule, so the drop lands back
    /// on the bubble's exact frame. The menu's layer hosts it above the
    /// screen: neither the cell, the row nor the bar crops it. Nil off a
    /// window, where UIKit refuses a targeted preview: its own lift then.
    func liftPreview() -> UITargetedPreview? {
        guard glass.window != nil else { return nil }
        return LiftedPreview.targeted(view: glass, cornerRadius: liftCornerRadius, platterColor: .clear)
    }

    /// The lift's outline corner: half the side for a person (a circle),
    /// the place's corner for a place.
    var liftCornerRadius: CGFloat {
        if case .place = kind { return Self.placeCornerRadius }
        return Self.side / 2
    }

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

    /// The friend's oval in a `side` face: centred, resting on its bottom,
    /// its own rounded ends — no corner where it meets the circle.
    static func domeRect(side: CGFloat = faceSide) -> CGRect {
        CGRect(x: (side - domeWidth) / 2, y: side - domeHeight, width: domeWidth, height: domeHeight)
    }

    /// The oval and its glyph flattened to one face-sized image that
    /// renders as drawn (`.alwaysOriginal`). One for every appearance: dark
    /// grey and white read the same in light and dark.
    static func domeImage() -> UIImage {
        let side = faceSide
        let glyph = AppSymbol.friendsFill.image(UIImage.SymbolConfiguration(pointSize: domeGlyphSize, weight: .bold))?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            let oval = domeRect(side: side)
            domeColor.setFill()
            UIBezierPath(ovalIn: oval).fill()
            guard let glyph else { return }
            glyph.draw(at: CGPoint(x: oval.midX - glyph.size.width / 2, y: oval.midY - glyph.size.height / 2))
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
        dome.frame = face.frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        faceMask.frame = face.bounds
        cutFace.frame = face.bounds
        cutFace.path = Self.faceCut.cgPath
        wholeFace.frame = face.bounds
        CATransaction.commit()
    }

}
