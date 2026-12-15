import DesignSystem
import UIKit

/// The third-party software and artwork the app ships with, and the licences
/// they ship under (#1128): Settings → Legal and About → Acknowledgements.
///
/// Read from `Resources/Acknowledgements.json`:
/// - **the software**, written from each package's own LICENSE (and NOTICE)
///   file: GRDB (MIT) and the Apache 2.0 packages, whose licence text is
///   stored once;
/// - **the artwork** (#2959): the round country flags (circle-flags, MIT,
///   from Maps' `Resources/Flags/LICENSE`) and the animated emoji (Noto Emoji
///   Animation, CC BY 4.0, with the changes made, from EmoteKit's
///   `Resources/ACKNOWLEDGEMENTS.md`). Those two files stay beside the art;
///   `SettingsLinksTests` holds the list to them.
///
/// Every glyph the app draws is the owner's (`dev/symbols`): no icon set is
/// credited.
package struct Acknowledgements: Decodable, Equatable {
    /// One credited work: a package of code, or an artwork.
    package struct Entry: Decodable, Hashable {
        package let name: String
        package let license: String
        package let url: String
        /// What the app uses a package for, in a few words; for an artwork,
        /// whose name says what it is in the app, the work and its author.
        package let use: String
        /// The licence's full text when it is the entry's own (MIT, and the
        /// artwork's attribution).
        package let text: String?
        /// The package's NOTICE, which Apache 2.0 asks to be reproduced.
        package let notice: String?
    }

    /// The Apache License 2.0, once for every package under it.
    package let apache2: String
    package let packages: [Entry]
    /// The third-party art the app draws (#2959).
    package let artwork: [Entry]

    /// The bundled list; nil only if the resource is missing.
    package static let bundled: Acknowledgements? = {
        guard let url = Bundle.module.url(forResource: "Acknowledgements", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Acknowledgements.self, from: data)
    }()

    /// The text an entry's page shows: its notice, then its licence, each
    /// paragraph reflowed to the screen's width.
    package func licenseText(for entry: Entry) -> String {
        var parts: [String] = [entry.url]
        if let notice = entry.notice { parts.append(Self.reflowed(notice)) }
        parts.append(Self.reflowed(entry.text ?? apache2))
        return parts.joined(separator: "\n\n")
    }

    /// A licence file is hard-wrapped at 80 columns, which wraps raggedly a
    /// second time on a phone: each paragraph's lines are joined into one.
    package static func reflowed(_ text: String) -> String {
        text.components(separatedBy: "\n\n")
            .map { paragraph in
                paragraph.split(separator: "\n")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
            }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}

/// The list: the software, then the artwork, one row per entry with its
/// licence beside it; a row opens the text.
package final class AcknowledgementsViewController: UIViewController {
    package nonisolated static let title = "Acknowledgements"

    package enum Section: Hashable, CaseIterable {
        case software, artwork

        package var header: String {
            switch self {
            case .software: "Open-Source Software"
            case .artwork: "Artwork"
            }
        }
    }

    private let acknowledgements: Acknowledgements
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Acknowledgements.Entry>!

    package init(acknowledgements: Acknowledgements) {
        self.acknowledgements = acknowledgements
        super.init(nibName: nil, bundle: nil)
        title = Self.title
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    package override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        // Each section names itself; the thanks close the page, under the last.
        let last = Section.allCases.count - 1
        let layout = UICollectionViewCompositionalLayout { index, environment in
            var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            config.headerMode = .supplementary
            config.footerMode = index == last ? .supplementary : .none
            return .list(using: config, layoutEnvironment: environment)
        }
        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.prefersSoftTopEdge()
        collectionView.delegate = self
        view.addSubview(collectionView)
        configureDataSource()
        var snapshot = NSDiffableDataSourceSnapshot<Section, Acknowledgements.Entry>()
        snapshot.appendSections(Section.allCases)
        snapshot.appendItems(acknowledgements.packages, toSection: .software)
        snapshot.appendItems(acknowledgements.artwork, toSection: .artwork)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func configureDataSource() {
        typealias Registration = UICollectionView.CellRegistration<UICollectionViewListCell, Acknowledgements.Entry>
        let registration = Registration { cell, _, entry in
            var content = UIListContentConfiguration.subtitleCell()
            content.text = entry.name
            content.secondaryText = "\(entry.license) · \(entry.use)"
            content.secondaryTextProperties.color = .secondaryLabel
            cell.contentConfiguration = content
            cell.accessories = [.disclosureIndicator()]
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { list, indexPath, entry in
            list.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: entry)
        }
        let headerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.header()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section)?.header
            view.contentConfiguration = content
        }
        let footerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { view, _, _ in
            var content = UIListContentConfiguration.footer()
            content.text = "This app is built with the open-source software and the artwork above. "
                + "Thank you to their authors."
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionHeader
                ? collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: footerRegistration, for: indexPath)
        }
    }
}

extension AcknowledgementsViewController: UICollectionViewDelegate {
    package func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let entry = dataSource.itemIdentifier(for: indexPath) else { return }
        navigationController?.pushViewController(
            LicenseTextViewController(title: entry.name, text: acknowledgements.licenseText(for: entry)),
            animated: true
        )
    }
}

/// One entry's licence, as plain selectable text.
package final class LicenseTextViewController: UIViewController {
    private let text: String

    package init(title: String, text: String) {
        self.text = text
        super.init(nibName: nil, bundle: nil)
        self.title = title
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    package override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemBackground
        let textView = UITextView(frame: view.bounds)
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.isEditable = false
        textView.dataDetectorTypes = .link
        textView.font = .appFont(forTextStyle: .footnote)
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = .label
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 32, right: 12)
        textView.text = text
        view.addSubview(textView)
    }
}

// MARK: - How it is left (#1144)

extension AcknowledgementsViewController: StackScreen {
    package var leaving: ScreenLeaving { .nativeBack }
}

// MARK: - How it is left (#1144)

extension LicenseTextViewController: StackScreen {
    package var leaving: ScreenLeaving { .nativeBack }
}
