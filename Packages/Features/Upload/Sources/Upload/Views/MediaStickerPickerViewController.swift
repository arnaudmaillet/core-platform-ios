import DesignSystem
import MediaPlayback
import StickerKit
import UIKit

/// The sheet a sticker is chosen from: the stickers the chat already uses, or
/// any emoji the phone draws.
///
/// ⚠️ **A PICK CLOSES THE SHEET AND SAYS WHAT WAS PICKED — NOTHING ELSE.** The
/// overlay mode decides where it goes and stores it; the sheet never touches
/// an edit.
@MainActor
final class MediaStickerPickerViewController: UIViewController {
    /// Which shelf is showing.
    enum Shelf: Int, CaseIterable {
        case stickers
        case emoji

        var title: String {
            switch self {
            case .stickers: "Stickers"
            case .emoji: "Emoji"
            }
        }
    }

    /// A choice was made.
    var onPick: ((FrameOverlay.Content) -> Void)?

    /// The sheet has gone — by a pick, by the grabber, by a swipe.
    ///
    /// ⚠️ **THE EDITOR UNDERNEATH IS TOLD NOTHING BY UIKIT.** A page sheet does
    /// not remove the presenting view from the hierarchy, so the screen it
    /// covers keeps decoding and composing a clip nobody can see until somebody
    /// says the cover has gone. `viewDidDisappear` is that somebody.
    var onGone: (() -> Void)?

    private(set) var shelf: Shelf = .stickers
    private var query = ""

    private let shelves = UISegmentedControl(items: Shelf.allCases.map(\.title))
    private let search = UISearchBar()
    private lazy var grid = UICollectionView(frame: .zero, collectionViewLayout: Self.layout())
    private var dataSource: UICollectionViewDiffableDataSource<String, String>!

    private enum Metrics {
        static let sticker: CGFloat = 72
        static let emoji: CGFloat = 44
        static let header: CGFloat = 28
    }

    /// Where the emoji come from: the shared catalogue, or a test's own.
    private let emojiLoader: EmojiCatalogLoader
    /// The emoji, once the catalogue is built — nil until then.
    ///
    /// ⚠️ **NEVER `EmojiCatalog.all` FROM HERE.** Read on the main actor it
    /// builds the whole catalogue there, a fifth of a second of a frozen sheet
    /// the first time the Emoji shelf opened (#827). The build starts when the
    /// sheet loads, off the main actor, and has usually landed by the time
    /// the shelf is picked; until it has, the shelf is empty.
    private var emoji: [Emoji]?
    /// Each emoji's spoken name, looked up in one step — a cell asking the
    /// catalogue's list would walk a thousand entries per cell.
    private var names: [String: String] = [:]

    init(emojiLoader: EmojiCatalogLoader = EmojiCatalog.loader) {
        self.emojiLoader = emojiLoader
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        onGone?()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Surface.sheet(.systemBackground)

        shelves.selectedSegmentIndex = shelf.rawValue
        shelves.addAction(UIAction { [weak self] _ in self?.shelfChanged() }, for: .valueChanged)
        search.placeholder = "Search emoji"
        search.searchBarStyle = .minimal
        search.delegate = self
        search.isHidden = true

        grid.backgroundColor = .clear
        grid.keyboardDismissMode = .onDrag
        grid.delegate = self
        grid.register(StickerCell.self, forCellWithReuseIdentifier: StickerCell.identifier)
        grid.register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.identifier)
        grid.register(
            SectionTitle.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
            withReuseIdentifier: SectionTitle.identifier
        )
        dataSource = UICollectionViewDiffableDataSource(collectionView: grid) { [weak self] grid, path, id in
            guard let self else { return nil }
            switch shelf {
            case .stickers:
                let cell = grid.dequeueReusableCell(withReuseIdentifier: StickerCell.identifier, for: path) as? StickerCell
                if let sticker = StickerCatalog.sticker(id: id) { cell?.show(sticker) }
                return cell
            case .emoji:
                let cell = grid.dequeueReusableCell(withReuseIdentifier: EmojiCell.identifier, for: path) as? EmojiCell
                cell?.show(id, name: names[id] ?? id)
                return cell
            }
        }
        dataSource.supplementaryViewProvider = { [weak self] grid, kind, path in
            let header = grid.dequeueReusableSupplementaryView(
                ofKind: kind, withReuseIdentifier: SectionTitle.identifier, for: path
            ) as? SectionTitle
            let section = self?.dataSource.snapshot().sectionIdentifiers[path.section] ?? ""
            header?.label.text = EmojiCatalog.Section(rawValue: section)?.title ?? ""
            return header
        }

        let stack = UIStackView(arrangedSubviews: [shelves, search, grid])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        if let built = emojiLoader.ready {
            emojiLoaded(built)
        } else {
            Task { [weak self, emojiLoader] in
                let built = await emojiLoader.load()
                self?.emojiLoaded(built)
            }
        }
        reload()
    }

    /// The catalogue has landed: the Emoji shelf fills if it is showing.
    private func emojiLoaded(_ built: [Emoji]) {
        guard emoji == nil else { return }
        emoji = built
        names = Dictionary(built.map { ($0.glyph, $0.name) }, uniquingKeysWith: { first, _ in first })
        if shelf == .emoji { reload() }
    }

    private func shelfChanged() {
        shelf = Shelf(rawValue: shelves.selectedSegmentIndex) ?? .stickers
        search.isHidden = shelf != .emoji
        if shelf != .emoji { search.resignFirstResponder() }
        reload()
    }

    /// What the grid shows for the shelf and the search.
    ///
    /// ⚠️ **EMOJI ARE ONE SECTION PER CATEGORY — OR ONE SECTION OF RESULTS.**
    func reload() {
        var snapshot = NSDiffableDataSourceSnapshot<String, String>()
        switch shelf {
        case .stickers:
            snapshot.appendSections(["stickers"])
            snapshot.appendItems(StickerCatalog.stickers.map(\.id))
        case .emoji:
            // Empty until the catalogue lands — see `emoji`.
            guard let emoji else { break }
            let trimmed = query.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                for section in EmojiCatalog.Section.allCases {
                    let glyphs = emoji.filter { $0.section == section }.map(\.glyph)
                    guard !glyphs.isEmpty else { continue }
                    snapshot.appendSections([section.rawValue])
                    snapshot.appendItems(glyphs, toSection: section.rawValue)
                }
            } else {
                snapshot.appendSections(["results"])
                snapshot.appendItems(Array(Set(EmojiCatalog.search(trimmed, in: emoji).map(\.glyph))).sorted())
            }
        }
        // An empty shelf says why to VoiceOver, rather than being a silent
        // gap where the emoji will be.
        let waiting = shelf == .emoji && emoji == nil
        grid.isAccessibilityElement = waiting
        grid.accessibilityLabel = waiting ? String(localized: "Loading emoji") : nil
        let headed = shelf == .emoji && query.trimmingCharacters(in: .whitespaces).isEmpty
        grid.setCollectionViewLayout(
            Self.layout(side: shelf == .stickers ? Metrics.sticker : Metrics.emoji, headed: headed),
            animated: false
        )
        dataSource?.apply(snapshot, animatingDifferences: false)
    }

    private static func layout(
        side: CGFloat = Metrics.sticker, headed: Bool = false
    ) -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { _, _ in
            let item = NSCollectionLayoutItem(layoutSize: .init(
                widthDimension: .absolute(side), heightDimension: .absolute(side)
            ))
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(side)),
                subitems: [item]
            )
            group.interItemSpacing = .flexible(4)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = 4
            if headed {
                section.boundarySupplementaryItems = [NSCollectionLayoutBoundarySupplementaryItem(
                    layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(Metrics.header)),
                    elementKind: UICollectionView.elementKindSectionHeader, alignment: .top
                )]
            }
            return section
        }
    }

    private func pick(_ id: String) {
        let content: FrameOverlay.Content
        switch shelf {
        case .stickers: content = .sticker(id: id)
        case .emoji: content = .emoji(id)
        }
        onPick?(content)
        closePresentation()
    }

    // MARK: - Cells

    private final class StickerCell: UICollectionViewCell {
        static let identifier = "sticker"
        private let picture = UIImageView()
        private var shown: String?

        override init(frame: CGRect) {
            super.init(frame: frame)
            picture.contentMode = .scaleAspectFit
            picture.frame = contentView.bounds
            picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            contentView.addSubview(picture)
            isAccessibilityElement = true
            accessibilityTraits = .button
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        func show(_ sticker: Sticker) {
            shown = sticker.id
            accessibilityLabel = sticker.label
            picture.image = nil
            StickerCatalog.firstFrame(for: sticker, size: CGSize(width: 88, height: 88)) { [weak self] image in
                guard let self, shown == sticker.id else { return }
                picture.image = image
            }
        }
    }

    private final class EmojiCell: UICollectionViewCell {
        static let identifier = "emoji"
        private let glyph = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            glyph.font = .systemFont(ofSize: 32)
            glyph.textAlignment = .center
            glyph.frame = contentView.bounds
            glyph.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            contentView.addSubview(glyph)
            isAccessibilityElement = true
            accessibilityTraits = .button
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        func show(_ emoji: String, name: String) {
            glyph.text = emoji
            accessibilityLabel = name.capitalized
        }
    }

    private final class SectionTitle: UICollectionReusableView {
        static let identifier = "title"
        let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.font = .appFont(forTextStyle: .footnote)
            label.textColor = .secondaryLabel
            label.frame = bounds
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(label)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    }
}

extension MediaStickerPickerViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: indexPath) else { return }
        pick(id)
    }
}

extension MediaStickerPickerViewController: UISearchBarDelegate {
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        query = searchText
        reload()
    }
}

#if DEBUG
extension MediaStickerPickerViewController {
    /// Internal for tests: what the grid holds, section by section.
    var debugItems: [String] { dataSource?.snapshot().itemIdentifiers ?? [] }
    var debugSections: [String] { dataSource?.snapshot().sectionIdentifiers ?? [] }
    /// What VoiceOver reads on the grid itself: nil when its cells speak.
    var debugGridAccessibilityLabel: String? { grid.isAccessibilityElement ? grid.accessibilityLabel : nil }
    func debugShow(_ shelf: Shelf) {
        shelves.selectedSegmentIndex = shelf.rawValue
        shelfChanged()
    }
    func debugSearch(_ text: String) { searchBar(search, textDidChange: text) }
    func debugPick(_ id: String) { pick(id) }
}
#endif

/// Medium and large over the media editor (#1970), whose playback is its own
/// (no clip host's `ViewportShare`): it never pauses one.
extension MediaStickerPickerViewController: ScreenCovering {
    var coversScreen: Bool { false }
}
