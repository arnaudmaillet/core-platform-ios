import CoreModels
import CoreNetworking
import DesignSystem
import MediaCore
import MediaUI
import ProfileData
import UIKit

/// Settings → Privacy → Follow Requests (#396): who asked to follow the
/// active profile, newest first. Confirm makes them a follower; Delete drops
/// the request without telling them. From a tap (a sheet with both) or a
/// swipe (Confirm leading, Delete trailing).
package final class FollowRequestsViewController: UIViewController {
    private enum Item: Hashable {
        case request(FollowRequest)
        case loading
        case failed
        case takingLonger
        case empty
    }

    private let viewModel: FollowRequestsViewModel
    private let imagePipeline: ImagePipeline?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, Item>!

    package init(viewModel: FollowRequestsViewModel, imagePipeline: ImagePipeline?) {
        self.viewModel = viewModel
        self.imagePipeline = imagePipeline
        super.init(nibName: nil, bundle: nil)
        title = "Follow Requests"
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

    package static let footer = "Tap a request to confirm or delete it. Confirming lets them see this profile's posts and lists. If you delete it, they aren't told."

    private func configureCollectionView() {
        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.footerMode = .supplementary
        config.leadingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, case .request(let request) = dataSource.itemIdentifier(for: indexPath) else { return nil }
            let action = UIContextualAction(style: .normal, title: "Confirm") { [weak self] _, _, done in
                self?.answer(request, confirm: true)
                done(true)
            }
            action.backgroundColor = .systemBlue
            return UISwipeActionsConfiguration(actions: [action])
        }
        config.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, case .request(let request) = dataSource.itemIdentifier(for: indexPath) else { return nil }
            let action = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
                self?.answer(request, confirm: false)
                done(true)
            }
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

    /// The requests whose answer is on its way (#1775): they wear the busy
    /// accessory until the row leaves, or comes back with the error.
    private var busyIDs: Set<ProfileID> = []

    private func reconfigureRow(_ request: FollowRequest) {
        var snapshot = dataSource.snapshot()
        guard snapshot.indexOfItem(.request(request)) != nil else { return }
        snapshot.reconfigureItems([.request(request)])
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func configureDataSource() {
        // A list of people in a form (#2902): the kind's rows, the form's card.
        let personRegistration = PersonListKind.people.rowRegistration(of: FollowRequest.self) { [weak self] cell, _, request in
            cell.configure(
                with: PersonRowContent(
                    displayName: request.displayName.isEmpty ? request.handle : request.displayName,
                    handle: "@\(request.handle)",
                    monogram: MonogramAvatarView.monogram(name: request.displayName, handle: request.handle)
                ),
                // The answer under way (#1775).
                trailing: self?.busyIDs.contains(request.id) == true ? .busy : .none
            )
            cell.accessibilityHint = "Confirm or delete this follow request."
            // The avatar keeps its own load and drops a late face for the
            // person the row was before (#780, the avatar contract #1750).
            cell.avatar.setPicture(request.avatarURL, pipeline: self?.imagePipeline)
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
                    for: self?.viewModel.failure, fallback: "Couldn't load follow requests. Tap to try again."
                )
            case .empty: content.text = "No follow requests."
            case .request: break
            }
            cell.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource<Int, Item>(collectionView: collectionView) { collectionView, indexPath, item in
            if case .request(let request) = item {
                return collectionView.dequeueConfiguredReusableCell(using: personRegistration, for: indexPath, item: request)
            }
            return collectionView.dequeueConfiguredReusableCell(using: messageRegistration, for: indexPath, item: item)
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { view, _, _ in
            var content = UIListContentConfiguration.footer()
            content.text = Self.footer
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
        case .loaded(let requests) where requests.isEmpty: snapshot.appendItems([.empty])
        case .loaded(let requests): snapshot.appendItems(requests.map(Item.request))
        }
        let animated = view.window != nil
        if case .loading = viewModel.phase {
            dataSource.apply(snapshot, animatingDifferences: animated)
        } else {
            // The answer waits out the bones' minimum (#1770).
            loadingGate.landed { [weak self] in self?.dataSource.apply(snapshot, animatingDifferences: animated) }
        }
    }

    private func presentChoices(for request: FollowRequest, from indexPath: IndexPath) {
        let sheet = UIAlertController(
            title: "@\(request.handle) wants to follow you",
            message: nil,
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "Confirm", style: .default) { [weak self] _ in
            self?.answer(request, confirm: true)
        })
        sheet.addAction(UIAlertAction(title: "Delete Request", style: .destructive) { [weak self] _ in
            self?.answer(request, confirm: false)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = sheet.popoverPresentationController, let cell = collectionView.cellForItem(at: indexPath) {
            popover.sourceView = cell
            popover.sourceRect = cell.bounds
        }
        present(sheet, animated: true)
    }

    private func answer(_ request: FollowRequest, confirm: Bool) {
        guard !busyIDs.contains(request.id) else { return }
        busyIDs.insert(request.id)
        reconfigureRow(request)
        Task { [weak self] in
            guard let self else { return }
            defer {
                busyIDs.remove(request.id)
                reconfigureRow(request)
            }
            do {
                if confirm {
                    try await viewModel.confirm(request)
                } else {
                    try await viewModel.delete(request)
                }
                Haptics.play(.success)
            } catch {
                // The viewer's own action refused, as its alert appears (#1886).
                Haptics.play(.error)
                let verb = confirm ? "confirm" : "delete"
                let alert = UIAlertController(title: nil, message: "Couldn't \(verb) @\(request.handle)'s request. Try again.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }
}

extension FollowRequestsViewController: UICollectionViewDelegate {
    package func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .request, .failed: true
        default: false
        }
    }

    package func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .request(let request): presentChoices(for: request, from: indexPath)
        case .failed: Task { await viewModel.load() }
        case .takingLonger:
            loadingGate.retry()
            Task { await viewModel.load() }
        default: break
        }
    }
}

// MARK: - How it is left (#1144)

extension FollowRequestsViewController: StackScreen {
    package var leaving: ScreenLeaving { .nativeBack }
}
