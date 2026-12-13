import CoreNetworking
import DesignSystem
import MediaCore
import MediaUI
import ProfileData
import UIKit

/// Settings → Safety and Interactions → Blocked Accounts (#389, App Review
/// 1.2): who the active profile has blocked, newest first, and Unblock —
/// from a tap (with confirmation) or a swipe.
package final class BlockedAccountsViewController: UIViewController {
    private enum Item: Hashable {
        case profile(BlockedProfile)
        case loading
        case failed
        case takingLonger
        case empty
    }

    private let viewModel: BlockedAccountsViewModel
    private let imagePipeline: ImagePipeline?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, Item>!

    package init(viewModel: BlockedAccountsViewModel, imagePipeline: ImagePipeline?) {
        self.viewModel = viewModel
        self.imagePipeline = imagePipeline
        super.init(nibName: nil, bundle: nil)
        title = "Blocked Accounts"
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    package override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        configureCollectionView()
        configureDataSource()
        viewModel.onChange = { [weak self] in self?.applySnapshot() }
        applySnapshot()
        Task { await viewModel.load() }
    }

    private func configureCollectionView() {
        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.footerMode = .supplementary
        config.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, case .profile(let profile) = dataSource.itemIdentifier(for: indexPath) else { return nil }
            let action = UIContextualAction(style: .normal, title: "Unblock") { [weak self] _, _, done in
                self?.unblock(profile)
                done(true)
            }
            action.backgroundColor = .systemBlue
            return UISwipeActionsConfiguration(actions: [action])
        }
        collectionView = UICollectionView(
            frame: view.bounds,
            collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config)
        )
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.prefersSoftTopEdge()
        collectionView.delegate = self
        view.addSubview(collectionView)
    }

    /// The rows whose unblock is on its way (#1775): they wear the busy
    /// accessory until the row leaves, or comes back with the error.
    private var busyHandles: Set<String> = []

    private func reconfigureRow(_ profile: BlockedProfile) {
        var snapshot = dataSource.snapshot()
        guard snapshot.indexOfItem(.profile(profile)) != nil else { return }
        snapshot.reconfigureItems([.profile(profile)])
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func configureDataSource() {
        // A list of people in a form (#2902): the kind's rows, the form's card.
        let personRegistration = PersonListKind.people.rowRegistration(of: BlockedProfile.self) { [weak self] cell, _, profile in
            cell.configure(
                with: PersonRowContent(
                    displayName: profile.displayName.isEmpty ? profile.handle : profile.displayName,
                    handle: "@\(profile.handle)",
                    monogram: MonogramAvatarView.monogram(name: profile.displayName, handle: profile.handle)
                ),
                // The unblock under way (#1775).
                trailing: self?.busyHandles.contains(profile.handle) == true ? .busy : .none
            )
            // The avatar keeps its own load and drops a late face for the
            // person the row was before (#780, the avatar contract #1750).
            cell.avatar.setPicture(profile.avatarURL, pipeline: self?.imagePipeline)
        }
        let messageRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            var content = UIListContentConfiguration.cell()
            content.textProperties.color = .secondaryLabel
            switch item {
            case .loading:
                cell.contentConfiguration = SkeletonRowConfiguration(sample: "A row of this list")
                cell.accessories = []
                return
            case .takingLonger:
                // Past 10 s (#1770): a row a tap retries.
                content.text = TakingLongerCopy.row
            case .failed:
                // "You’re offline…" when that is why (#794).
                content.text = FailureCopy.row(
                    for: self?.viewModel.failure, fallback: "Couldn't load blocked accounts. Tap to try again."
                )
            case .empty: content.text = "You haven't blocked anyone."
            case .profile: break
            }
            cell.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource<Int, Item>(collectionView: collectionView) { collectionView, indexPath, item in
            if case .profile(let profile) = item {
                return collectionView.dequeueConfiguredReusableCell(using: personRegistration, for: indexPath, item: profile)
            }
            return collectionView.dequeueConfiguredReusableCell(using: messageRegistration, for: indexPath, item: item)
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { view, _, _ in
            var content = UIListContentConfiguration.footer()
            content.text = "Blocked accounts can't find this profile, see its posts or message it. They aren't told you blocked them."
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
    }

    /// The list's loading on the kit's timing (#1770). Injectable so a test
    /// steps it.
    package var skeletonClock: LoadingClock = .system
    private lazy var loadingGate: ListSkeletonGate = {
        let gate = ListSkeletonGate(clock: skeletonClock)
        gate.onChange = { [weak self] in self?.applySnapshot() }
        return gate
    }()

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Int, Item>()
        snapshot.appendSections([0])
        switch viewModel.phase {
        case .loading:
            // The kit's timing (#1770): nothing for its delay, the bones,
            // "taking longer" past 10 s.
            switch loadingGate.loading() {
            case .bones: snapshot.appendItems([.loading])
            case .takingLonger: snapshot.appendItems([.takingLonger])
            case .nothing: break
            }
        case .failed: snapshot.appendItems([.failed])
        case .loaded(let profiles) where profiles.isEmpty: snapshot.appendItems([.empty])
        case .loaded(let profiles): snapshot.appendItems(profiles.map(Item.profile))
        }
        let animated = view.window != nil
        if case .loading = viewModel.phase {
            dataSource.apply(snapshot, animatingDifferences: animated)
        } else {
            // The answer waits out the bones' minimum (#1770).
            loadingGate.landed { [weak self] in self?.dataSource.apply(snapshot, animatingDifferences: animated) }
        }
    }

    private func confirmUnblock(_ profile: BlockedProfile) {
        let sheet = UIAlertController(
            title: "Unblock @\(profile.handle)?",
            message: "They'll be able to find this profile, see its posts and message it again.",
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "Unblock", style: .default) { [weak self] _ in
            self?.unblock(profile)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 60, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        present(sheet, animated: true)
    }

    private func unblock(_ profile: BlockedProfile) {
        guard !busyHandles.contains(profile.handle) else { return }
        busyHandles.insert(profile.handle)
        reconfigureRow(profile)
        Task { [weak self] in
            guard let self else { return }
            defer {
                busyHandles.remove(profile.handle)
                reconfigureRow(profile)
            }
            do {
                try await viewModel.unblock(profile)
            } catch {
                let alert = UIAlertController(title: nil, message: "Couldn't unblock @\(profile.handle). Try again.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }
}

extension BlockedAccountsViewController: UICollectionViewDelegate {
    package func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .profile, .failed: true
        default: false
        }
    }

    package func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .profile(let profile): confirmUnblock(profile)
        case .failed: Task { await viewModel.load() }
        case .takingLonger:
            loadingGate.retry()
            Task { await viewModel.load() }
        default: break
        }
    }
}

// MARK: - How it is left (#1144)

extension BlockedAccountsViewController: StackScreen {
    package var leaving: ScreenLeaving { .nativeBack }
}
