import CoreModels
import CoreNavigation
import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// One cell of the map's row (#2703): the search, a person, a place or the
/// separator. No names: a long press says who or what it is
/// (`MapFilterBarView`'s context menu).
///
/// - the **search** is the bars' glass circle, the magnifier in it;
/// - a **person** is the app's avatar (`AvatarView`), round;
/// - a **place** is the app's rounded tile (`AvatarShape.roundedTile`, #2673)
///   with its glyph — no place carries a cover yet;
/// - a **favourite** wears a thin primary ring, the **selection** a thicker
///   one; a **friend** wears the friends glyph on the avatar's corner
///   (`core.friends.fill`, #2603).
final class MapRowCell: UICollectionViewCell {
    enum Kind: Equatable {
        case search
        case person(MapFavorite, isFavorite: Bool, isFriend: Bool)
        case place(MapFavoritePlace)
        case separator
    }

    /// The bar-bubble invariant: system glass capsules are 36pt tall, and the
    /// row's faces read as the same family.
    static let side: CGFloat = 36
    /// The separator's width, and its height against a face.
    static let separatorSize = CGSize(width: 1, height: 22)
    /// A favourite's ring, and the selection's: drawn OUTSIDE the face, so a
    /// photograph keeps its whole disc.
    static let favoriteRing: CGFloat = 1.5
    static let selectedRing: CGFloat = 3
    static let ringGap: CGFloat = 1.5
    /// The friends glyph's disc on the avatar's corner.
    static let badgeSide: CGFloat = 15

    private(set) var kind: Kind?
    private(set) var isChosen = false

    private let search = UIButton(configuration: .glass())
    private let avatar = AvatarView(diameter: MapRowCell.side, size: .avatar)
    private let tile = UIView()
    private let tileGlyph = UIImageView()
    private let tileMask = CAShapeLayer()
    private let separator = UIView()
    private let ring = CAShapeLayer()
    private let badge = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false

        // The circle is the cell's: the row takes the tap (`didSelectItemAt`),
        // the button only draws the glass.
        search.isUserInteractionEnabled = false
        search.configuration?.cornerStyle = .capsule
        search.configuration?.image = AppSymbol.search.image(UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        search.configuration?.baseForegroundColor = .label
        search.accessibilityLabel = "Search"

        tile.backgroundColor = .secondarySystemBackground
        tile.layer.mask = tileMask
        tileGlyph.tintColor = .secondaryLabel
        tileGlyph.contentMode = .center
        tileGlyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        tile.addSubview(tileGlyph)

        separator.backgroundColor = .separator
        separator.layer.cornerRadius = 0.5

        ring.fillColor = nil
        ring.strokeColor = Palette.tint.cgColor

        badge.image = AppSymbol.friendsFill.image(UIImage.SymbolConfiguration(pointSize: 8, weight: .bold))
        badge.tintColor = .label
        badge.contentMode = .center
        badge.backgroundColor = .systemBackground
        badge.layer.cornerRadius = Self.badgeSide / 2
        badge.clipsToBounds = true

        for view in [search, avatar, tile, separator, badge] {
            view.isUserInteractionEnabled = false
            contentView.addSubview(view)
        }
        contentView.layer.addSublayer(ring)
        // The badge rides over the ring.
        contentView.bringSubviewToFront(badge)
        isAccessibilityElement = true
        // The ring's primary is a dynamic colour; a layer keeps a resolved one.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (cell: MapRowCell, _) in
            cell.updateRing()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatar.reset()
        kind = nil
    }

    func configure(_ kind: Kind, selected: Bool, pipeline: ImagePipeline?) {
        let samePerson: Bool = {
            if case .person(let old, _, _)? = self.kind, case .person(let new, _, _) = kind {
                return old.profileID == new.profileID && old.avatarURL == new.avatarURL
            }
            return false
        }()
        self.kind = kind
        isChosen = selected
        search.isHidden = kind != .search
        separator.isHidden = kind != .separator
        avatar.isHidden = true
        tile.isHidden = true
        badge.isHidden = true
        accessibilityTraits = selected ? [.button, .selected] : .button
        switch kind {
        case .search:
            accessibilityLabel = "Search people and places"
        case .separator:
            isAccessibilityElement = false
        case .person(let person, _, let isFriend):
            avatar.isHidden = false
            badge.isHidden = !isFriend
            if !samePerson {
                avatar.setMonogram(MonogramAvatarView.monogram(name: person.title, handle: person.handle ?? ""))
                avatar.setPicture(person.avatarURL, pipeline: pipeline)
            }
            accessibilityLabel = isFriend ? "\(person.title), friend" : person.title
        case .place(let place):
            tile.isHidden = false
            tileGlyph.image = UIImage.symbol(named: Self.glyph(for: place))
            accessibilityLabel = "\(place.name), place"
        }
        isAccessibilityElement = kind != .separator
        updateRing()
        setNeedsLayout()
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

    /// The ring this cell wears: none, a favourite's thin one, or the
    /// selection's thicker one.
    var ringWidth: CGFloat {
        guard let kind else { return 0 }
        if isChosen { return Self.selectedRing }
        switch kind {
        case .person(_, let isFavorite, _): return isFavorite ? Self.favoriteRing : 0
        case .place: return Self.favoriteRing
        case .search, .separator: return 0
        }
    }

    private func updateRing() {
        ring.lineWidth = ringWidth
        ring.isHidden = ringWidth == 0
        ring.strokeColor = Palette.tint.resolvedColor(with: traitCollection).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = contentView.bounds
        let face = CGRect(
            x: (bounds.width - Self.side) / 2, y: (bounds.height - Self.side) / 2,
            width: Self.side, height: Self.side
        )
        search.frame = face
        avatar.frame = face
        tile.frame = face
        tileGlyph.frame = tile.bounds
        tileMask.path = AvatarShape.roundedTile.path(in: tile.bounds).cgPath
        separator.frame = CGRect(
            x: (bounds.width - Self.separatorSize.width) / 2,
            y: (bounds.height - Self.separatorSize.height) / 2,
            width: Self.separatorSize.width, height: Self.separatorSize.height
        )
        let outset = Self.ringGap + ringWidth / 2
        let ringRect = face.insetBy(dx: -outset, dy: -outset)
        let shape: AvatarShape = if case .place = kind { .roundedTile } else { .circle }
        ring.path = shape.path(in: ringRect).cgPath
        badge.frame = CGRect(
            x: face.maxX - Self.badgeSide + 2, y: face.maxY - Self.badgeSide + 2,
            width: Self.badgeSide, height: Self.badgeSide
        )
    }

    /// The press dip, as the bars' pills had it.
    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue, kind != .separator else { return }
            UIView.animate(withDuration: 0.15, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.contentView.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
            }
        }
    }
}
