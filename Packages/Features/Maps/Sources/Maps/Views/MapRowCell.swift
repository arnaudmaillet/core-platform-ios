import CoreModels
import CoreNavigation
import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// One cell of the map's row (#2703, #2712): a person or a place, each in
/// its own Liquid Glass bubble. No names: a long press says who or what it
/// is (the bubble's menu, `MapFilterBarView.bubbleMenu`) — with the MVP
/// (#2934, `-map-mvp`), a person's first name under the bubble, 11 pt, one
/// line, truncated (`showsNames`).
///
/// - a **person** is the app's avatar (`AvatarView`), round, in a round
///   bubble;
/// - a **place** is the app's rounded tile (`AvatarShape.roundedTile`, #2673)
///   with its glyph — no place carries a cover yet — in a rounded-square
///   bubble;
/// - **no selection fill** any more (#2813, the owner 2026-12-09): a
///   selected person folds the row onto them (`MapRowFoldView`), and the
///   primary fill of 2026-12-04 goes;
/// - a person with a **map post the viewer hasn't seen** wears the brand's
///   ring round the face (#2813, `Palette.storyRingGradient`; the brand's
///   primary with the MVP, #2922, and only for posts new since the last
///   visit, `MapRowUnseen`), always a
///   closed circle, a friend's too (#2899, the owner 2026-12-13): it passes
///   its gap under the friend's oval, which rests inside the face
///   (`AvatarMarkCut.ringPath`). Round a friend it embraces the face and
///   the oval at its gap (#2915): it fills the two wedges beside the oval,
///   with a rounded corner where a tip of the face meets the oval. The face
///   itself is never touched: a ringed friend's is an un-ringed friend's;
/// - a **friend** wears a dark oval at the bottom of the face (never in the
///   row with the MVP, #2922: friendship isn't news; the fold keeps it) with the
///   friends glyph in it (`core.friends.fill`, #2603), set in a cut-out of
///   the face (#2726): the corner badge stuck out of the circle and made
///   every friend's bubble read off-centre; a dome laid over the photo met
///   the circle in two sharp corners (the owner 2026-12-05: "faire une
///   decoupe dans l'avatar plutot que de superposer").
///
/// ⚠️ THE GLASS IS NEVER TRANSFORMED, NEVER FADED, NEVER TINTED (the app's
/// glass rules, `HoldRingDiscView`): the ring is laid over the glass and
/// fades freely; the bubble leaves the folded row by the glass's own
/// dematerialisation (`setPresent`). The glass is INTERACTIVE (the owner,
/// 2026-12-04: "rendre les bulles liquidglass et leur contenu interagissable
/// (effet d'etirement au grab)"): the ring and the face ride in it, so the
/// system's stretch under the finger carries them with it; no press dip of
/// our own on top.
///
/// The bubble is a SYSTEM GLASS BUTTON (`UIButton.Configuration.glass()`,
/// #2757), not a glass view in a cell with a context menu: a tap is its
/// primary action, a long press opens its menu, which grows out of the
/// bubble itself — UIKit's own glass morph. A context menu on the cell
/// lifted the bubble on top of the glass's own stretch: two scales in a
/// row, then a blur as the glass re-materialised in the lift (the owner's
/// recording, 2026-12-06: "la bulle fais 2 effet de scale a la suite"). The
/// ring, the face and the oval sit in the button's background view, which
/// UIKit lays in the glass and stretches with it. The configuration is
/// made on window attach — never off a window (#46).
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
    // The friend's oval (#2726), its gap and its tips are the shared mark
    // cut into an avatar (`AvatarMarkCut`, #2756): the cut shows the glass
    // behind it.
    /// The ring's and the oval's fades, either way.
    static let fillDuration: TimeInterval = 0.2
    /// The unseen ring (#2813): this wide, this far off the face — it ends
    /// inside the bubble's 4 pt rim of glass, and clears the friend's oval
    /// by the cut's own gap (#2899).
    static let ringWidth: CGFloat = 2
    static let ringGap: CGFloat = 1.5
    /// The first name under the bubble (#2934): its size, and the room it
    /// takes under the bubble — the row grows by this and no more.
    static let nameFont = UIFont.systemFont(ofSize: 11, weight: .medium)
    static let nameGap: CGFloat = 2
    static var nameBlock: CGFloat { nameGap + ceil(nameFont.lineHeight) }
    /// Whether the row's cells name their people (#2934): the MVP's.
    static var showsNames: Bool { MapFlags.mvp }

    private(set) var kind: Kind?
    private(set) var isChosen = false

    /// The bubble: the system's glass button (#2757).
    private let bubble = UIButton(type: .custom)
    /// What the glass carries — the ring, the face and the oval — as the
    /// button's background view, so the glass's stretch scales it too.
    private let content = UIView()
    /// A tap on the bubble, its primary action.
    var onTap: (() -> Void)?
    /// The bubble's long-press menu: UIKit opens it out of the glass.
    var menu: UIMenu? {
        get { bubble.menu }
        set { bubble.menu = newValue }
    }
    /// The unseen ring (#2813): the brand gradient through the ring's shape
    /// — the closed ring, and round a friend's oval the ring that fills
    /// beside it (#2915), which holds the closed one and fades in over it
    /// with the oval.
    private let ring = CAGradientLayer()
    private let ringMask = CALayer()
    /// The ring's two shapes, cut to what is left of the ring (#2934):
    /// `ringLeftMask` keeps the arc clockwise from where the watched part
    /// ends to the top.
    private let ringShapes = CALayer()
    private let ringLeftMask = CAShapeLayer()
    private(set) var ringLeft: Double = 1
    private let ringShape = CAShapeLayer()
    private let markedRingShape = CAShapeLayer()
    private(set) var hasUnseen = false
    private let face = UIView()
    /// The person's first name under the bubble (#2934), outside the glass.
    private let nameLabel = UILabel()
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

        // The ring is a gradient through a shape, not a border: a plain
        // colour beside glass is repainted as its ink (PLATFORM_TRAPS).
        ringShape.fillColor = UIColor.black.cgColor
        markedRingShape.fillColor = UIColor.black.cgColor
        markedRingShape.opacity = 0
        ringShapes.addSublayer(ringShape)
        ringShapes.addSublayer(markedRingShape)
        ringLeftMask.fillColor = nil
        ringLeftMask.strokeColor = UIColor.black.cgColor
        ringLeftMask.lineWidth = Self.side
        ringShapes.mask = ringLeftMask
        ringMask.addSublayer(ringShapes)
        ring.mask = ringMask
        ring.startPoint = Palette.brandGradientStart
        ring.endPoint = Palette.brandGradientEnd
        ring.locations = Self.ringLocations(mvp: MapFlags.mvp)
        ring.opacity = 0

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

        // The ring and the face ride in the button's background view, so the
        // interactive glass's stretch carries them (#2712). The face is a
        // photo or a filled tile, and the ring a gradient layer: no template
        // ink for the glass to turn vibrant (the initials are a bitmap,
        // #2051). The button takes the touches: a tap is its action, a long
        // press its menu (#2757); the bar's scroller still pans from it.
        content.isUserInteractionEnabled = false
        content.addSubview(face)
        content.addSubview(dome)
        content.layer.addSublayer(ring)
        contentView.addSubview(bubble)
        nameLabel.font = Self.nameFont
        nameLabel.adjustsFontForContentSizeCategory = false
        nameLabel.textColor = .label
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.isAccessibilityElement = false
        nameLabel.isHidden = true
        // A halo of the ground round the letters: the name sits on the map.
        nameLabel.layer.shadowOffset = .zero
        nameLabel.layer.shadowRadius = 2
        nameLabel.layer.shadowOpacity = 1
        contentView.addSubview(nameLabel)
        bubble.showsMenuAsPrimaryAction = false
        bubble.addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .primaryActionTriggered)
        // The button is the accessibility element: its menu comes with it.
        isAccessibilityElement = false
        // The ring's stops are dynamic colours; a layer keeps resolved ones.
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
            (cell: MapRowCell, _) in cell.updateRingColors()
        }
        updateRingColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The glass materialises on a window only (#46). A glass button's
        // glass is interactive: the stretch is the system's.
        if window != nil, bubble.configuration == nil, isPresent {
            var configuration = UIButton.Configuration.glass()
            configuration.background.customView = content
            bubble.configuration = configuration
            applyCorner()
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatar.reset()
        kind = nil
    }

    func configure(
        _ kind: Kind, selected: Bool, unseen: Bool = false, ringLeft: Double = 1, name: String? = nil,
        pipeline: ImagePipeline?
    ) {
        let samePerson: Bool = {
            if case .person(let old, _)? = self.kind, case .person(let new, _) = kind {
                return old.profileID == new.profileID && old.avatarURL == new.avatarURL
            }
            return false
        }()
        self.kind = kind
        avatar.isHidden = true
        tile.isHidden = true
        var isFriend = false
        var unseen = unseen
        switch kind {
        case .person(let person, let friend):
            isFriend = friend
            avatar.isHidden = false
            if !samePerson {
                avatar.setMonogram(MonogramAvatarView.monogram(name: person.title, handle: person.handle ?? ""))
                avatar.setPicture(person.avatarURL, pipeline: pipeline)
            }
            bubble.accessibilityLabel = Self.label(person.title, friend: isFriend, unseen: unseen)
        case .place(let place):
            // People only: a place carries no ring.
            unseen = false
            tile.isHidden = false
            tileGlyph.image = UIImage.symbol(named: Self.glyph(for: place))
            bubble.accessibilityLabel = "\(place.name), place"
        }
        nameLabel.text = name
        nameLabel.isHidden = name == nil
        // A reused cell takes its new state at once.
        setChosen(selected)
        // A ring that comes or goes on a bubble on show fades, in place.
        setUnseen(unseen, animated: samePerson && window != nil)
        setRingLeft(unseen ? ringLeft : 1, animated: samePerson && window != nil)
        // A friendship that changes on a bubble on show fades its dome in or
        // out, never pops (a fade: kept under Reduce Motion).
        setFriend(isFriend, animated: samePerson && window != nil)
        applyCorner()
        setNeedsLayout()
    }

    /// A bubble's VoiceOver label: "Léa", "Léa, friend", "Léa, new posts".
    static func label(_ name: String, friend: Bool, unseen: Bool) -> String {
        ([name] + (friend ? ["friend"] : []) + (unseen ? ["new posts"] : [])).joined(separator: ", ")
    }

    /// Chosen draws nothing of its own any more (#2813): the row folds.
    private func setChosen(_ chosen: Bool) {
        isChosen = chosen
        bubble.accessibilityTraits = chosen ? [.button, .selected] : .button
    }

    private func setUnseen(_ unseen: Bool, animated: Bool) {
        hasUnseen = unseen
        let opacity: Float = unseen ? 1 : 0
        guard ring.opacity != opacity else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(Self.fillDuration)
        ring.opacity = opacity
        CATransaction.commit()
    }

    /// What is left of the ring (#2934): the arc from where the watched part
    /// ends, clockwise, back to the top. 1: the closed ring.
    private func setRingLeft(_ left: Double, animated: Bool) {
        let left = min(1, max(0, left))
        guard abs(ringLeft - left) > 0.001 else { return }
        ringLeft = left
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(Self.fillDuration)
        ringLeftMask.strokeStart = CGFloat(1 - left)
        CATransaction.commit()
    }

    /// The face's frame in the cell (#2934): where a hero leaves from.
    var faceFrame: CGRect { face.frame.offsetBy(dx: bubble.frame.minX, dy: bubble.frame.minY) }
    /// The picture the face shows now: the hero's card at the row's end.
    var facePicture: UIImage? { avatar.shownPicture }

    /// Hides the face and its ring while its twin flies (#2934), never the
    /// glass.
    func setFaceConcealed(_ concealed: Bool) {
        face.isHidden = concealed
        ring.isHidden = concealed
    }

    /// The bubble stays (present) or leaves through the glass's own
    /// dematerialisation (#2813: the folded row) — the glass goes and comes
    /// back with its configuration, never faded or transformed; what it
    /// carries fades with it.
    func setPresent(_ present: Bool, animated: Bool, duration: TimeInterval = 0.15) {
        guard isPresent != present else { return }
        isPresent = present
        let change = {
            if present {
                var configuration = UIButton.Configuration.glass()
                configuration.background.customView = self.content
                self.bubble.configuration = configuration
                self.applyCorner()
            } else {
                var configuration = UIButton.Configuration.plain()
                configuration.background.customView = self.content
                self.bubble.configuration = configuration
            }
            self.content.alpha = present ? 1 : 0
            self.nameLabel.alpha = present ? 1 : 0
        }
        bubble.isUserInteractionEnabled = present
        guard animated, window != nil else { return change() }
        UIView.animate(
            withDuration: duration, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState],
            animations: change
        )
    }

    /// Whether the bubble is in the row (`setPresent`). Tests.
    private(set) var isPresent = true

    private func setFriend(_ friend: Bool, animated: Bool) {
        let alpha: CGFloat = friend ? 1 : 0
        guard dome.alpha != alpha else { return }
        let change = { self.dome.alpha = alpha }
        // The cut opens and closes with the oval, by the same fade.
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(Self.fillDuration)
        wholeFace.opacity = friend ? 0 : 1
        // The ring fills beside the oval, by the same fade too.
        markedRingShape.opacity = friend ? 1 : 0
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

    /// Whether the face wears the unseen ring. Tests.
    var showsUnseenRing: Bool { ring.opacity > 0.5 }
    /// The ring's shape as it shows, in the bubble's space: the one that
    /// fills beside a friend's oval, or the closed one. Tests.
    var debugRingPath: CGPath? { markedRingShape.opacity > 0.5 ? markedRingShape.path : ringShape.path }
    /// The face's cut, in the face's space: the same with the ring or
    /// without (#2915). Tests.
    var debugFaceCutPath: CGPath? { cutFace.path }
    /// Whether anything in the bubble is filled with the primary: the old
    /// selection fill (#2813: gone). Tests.
    var debugWearsPrimaryFill: Bool {
        let primary = Palette.tint.resolvedColor(with: traitCollection).cgColor
        return (content.layer.sublayers ?? []).contains { layer in
            (layer as? CAShapeLayer)?.fillColor == primary
                || layer.sublayers?.contains { ($0 as? CAShapeLayer)?.fillColor == primary } == true
        }
    }
    /// Whether the bubble's glass has materialised. Tests.
    var hasGlass: Bool { bubble.configuration != nil }
    /// Whether the glass stretches under the finger, carrying the face and
    /// the fill (#2712): they ride in the glass button's background view.
    /// Tests.
    var stretchesWithContent: Bool {
        bubble.configuration?.background.customView === content
            && face.superview === content && ring.superlayer === content.layer
    }
    /// The bubble's corner: a capsule for a person, the place's fixed
    /// corner for a place. Tests.
    var bubbleCornerRadius: CGFloat? {
        guard let configuration = bubble.configuration else { return nil }
        return configuration.cornerStyle == .capsule ? Self.side / 2 : configuration.background.cornerRadius
    }
    /// The bubble's button: its menu, its action. Tests.
    var debugBubble: UIButton { bubble }

    /// A person's bubble is round, a place's the rounded square its tile
    /// sits in.
    private func applyCorner() {
        guard var configuration = bubble.configuration else { return }
        if case .place = kind {
            configuration.cornerStyle = .fixed
            configuration.background.cornerRadius = Self.placeCornerRadius
        } else {
            configuration.cornerStyle = .capsule
        }
        bubble.configuration = configuration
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

    /// The friend's oval in a `side` face: the shared mark's place.
    static func domeRect(side: CGFloat = faceSide) -> CGRect {
        AvatarMarkCut.markRect(side: side)
    }

    /// The face's shape at `faceSide`, worked out once: the layout reads it.
    static let faceCut = AvatarMarkCut.cutPath(side: faceSide)
    /// The ring round a friend's oval, in the face's space (#2915): worked
    /// out once.
    static let markedRing = AvatarMarkCut.ringPath(side: faceSide, width: ringWidth, ringGap: ringGap, cut: true)

    /// The oval and its glyph flattened to one face-sized image that
    /// renders as drawn (`.alwaysOriginal`). One for every appearance: dark
    /// grey and white read the same in light and dark.
    static func domeImage() -> UIImage {
        let side = faceSide
        let glyph = AppSymbol.friends.image(role: .mark, 
            UIImage.SymbolConfiguration(pointSize: AvatarMarkCut.glyphPointSize(side: side), weight: .bold)
)?.withTintColor(.white, renderingMode: .alwaysOriginal)
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            let oval = domeRect(side: side)
            AvatarMarkCut.markColor.setFill()
            UIBezierPath(ovalIn: oval).fill()
            guard let glyph else { return }
            glyph.draw(at: CGPoint(x: oval.midX - glyph.size.width / 2, y: oval.midY - glyph.size.height / 2))
        }
        return image.withRenderingMode(.alwaysOriginal)
    }

    private func updateRingColors() {
        nameLabel.layer.shadowColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
        ring.colors = Self.ringColors(mvp: MapFlags.mvp).map { $0.resolvedColor(with: traitCollection).cgColor }
    }

    /// The ring's colours: the signature gradient (#2813); with the MVP
    /// (#2922, `-map-mvp`) the brand's primary — the gradient means
    /// "playing now" on the map, nothing else.
    static func ringColors(mvp: Bool) -> [UIColor] {
        mvp ? [Palette.tint, Palette.tint] : Palette.storyRingGradient
    }

    static func ringLocations(mvp: Bool) -> [NSNumber]? {
        mvp ? nil : Palette.storyRingGradientLocations
    }

    /// The bubble in a cell of `size`: centred, or — with a name under it —
    /// at the top, the name below (#2934).
    static func bubbleRect(in size: CGSize, named: Bool) -> CGRect {
        let height = Self.side + (named ? Self.nameBlock : 0)
        return CGRect(
            x: (size.width - Self.side) / 2, y: (size.height - height) / 2, width: Self.side, height: Self.side
        )
    }

    /// Whether the cell names its person, and how. Tests.
    var debugName: String? { nameLabel.isHidden ? nil : nameLabel.text }
    /// What is left of the ring as it draws: where its arc starts. Tests.
    var debugRingStart: CGFloat { ringLeftMask.strokeStart }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = contentView.bounds
        let named = !nameLabel.isHidden
        let bubbleFrame = Self.bubbleRect(in: bounds.size, named: named)
        bubble.frame = bubbleFrame
        nameLabel.frame = CGRect(
            x: 0, y: bubbleFrame.maxY + Self.nameGap, width: bounds.width, height: ceil(Self.nameFont.lineHeight)
        )
        // The background view takes the button's bounds: lay its content
        // out on them now, not on the frame UIKit gives it later.
        let inside = CGRect(origin: .zero, size: bubbleFrame.size)
        face.bounds = CGRect(x: 0, y: 0, width: Self.faceSide, height: Self.faceSide)
        face.center = CGPoint(x: inside.midX, y: inside.midY)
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
        // The ring round the face, in the face's space moved to the
        // bubble's: closed, friend or not (#2899), filling beside a friend's
        // oval (#2915).
        ring.frame = inside
        ringMask.frame = inside
        let toBubble = CGAffineTransform(translationX: face.frame.minX, y: face.frame.minY)
        let closed = AvatarMarkCut.ringPath(side: Self.faceSide, width: Self.ringWidth, ringGap: Self.ringGap)
        let marked = UIBezierPath(cgPath: Self.markedRing.cgPath)
        ringShapes.frame = inside
        ringLeftMask.frame = inside
        ringLeftMask.path = UIBezierPath(
            arcCenter: CGPoint(x: inside.midX, y: inside.midY), radius: Self.side / 2,
            startAngle: -.pi / 2, endAngle: 3 * .pi / 2, clockwise: true
        ).cgPath
        for (shape, path) in [(ringShape, closed), (markedRingShape, marked)] {
            path.apply(toBubble)
            shape.frame = inside
            shape.fillRule = .evenOdd
            shape.path = path.cgPath
        }
        CATransaction.commit()
    }

}
