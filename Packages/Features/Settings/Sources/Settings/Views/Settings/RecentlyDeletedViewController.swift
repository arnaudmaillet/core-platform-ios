import CoreModels
import CoreNetworking
import DesignSystem
import MediaCore
import ProfileData
import UIKit

/// Settings → Your Activity → Recently Deleted (#408, backend #663): the
/// active profile's deleted posts, newest first, each restorable for 30 days
/// after it was deleted. Restore from a tap (with confirmation) or a swipe.
package final class RecentlyDeletedViewController: UIViewController {
    private enum Item: Hashable {
        case post(PostID)
        case loading
        case failed
        case takingLonger
        case empty
    }

    private let viewModel: RecentlyDeletedViewModel
    private let imagePipeline: ImagePipeline?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, Item>!
    /// The posts whose restore is on its way (#1775): their rows wear the
    /// busy accessory until they leave, or come back with the error.
    private var restoring: Set<PostID> = []

    /// The row's accessory, set on the cell on screen — a reconfigure would
    /// draw its thumbnail again.
    private func showRestoring(_ id: PostID) {
        guard let indexPath = dataSource.indexPath(for: .post(id)),
              let cell = collectionView.cellForItem(at: indexPath) as? UICollectionViewListCell else { return }
        cell.accessories = restoring.contains(id) ? [.busy()] : []
    }

    package init(viewModel: RecentlyDeletedViewModel, imagePipeline: ImagePipeline?) {
        self.viewModel = viewModel
        self.imagePipeline = imagePipeline
        super.init(nibName: nil, bundle: nil)
        title = "Recently Deleted"
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    package static let footer = "Deleted posts stay here for 30 days, and only you can see them. After that, they can't be restored."

    package override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.footerMode = .supplementary
        config.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, let deleted = deletedPost(at: indexPath) else { return nil }
            let action = UIContextualAction(style: .normal, title: "Restore") { [weak self] _, _, done in
                self?.restore(deleted)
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
        configureDataSource()
        viewModel.onChange = { [weak self] in self?.applySnapshot() }
        applySnapshot()
        Task { await viewModel.load() }
    }

    private func deletedPost(at indexPath: IndexPath) -> DeletedPost? {
        guard case .post(let id) = dataSource.itemIdentifier(for: indexPath),
              case .loaded(let posts) = viewModel.phase else { return nil }
        return posts.first { $0.post.id == id }
    }

    private func configureDataSource() {
        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, indexPath, item in
            guard let self else { return }
            var content = UIListContentConfiguration.subtitleCell()
            switch item {
            case .post:
                guard let deleted = deletedPost(at: indexPath) else { return }
                content.text = RecentlyDeletedViewModel.title(of: deleted)
                content.textProperties.numberOfLines = 2
                content.secondaryText = RecentlyDeletedViewModel.remaining(deleted)
                content.secondaryTextProperties.color = .secondaryLabel
                // The owner's (#2958), filled: the thumbnail's picture is a mark.
                let glyph = (deleted.post.kind == .text ? AppSymbol.alignLeft : .gallery).image(role: .mark)
                // The thumbnail's place on the media ground while it loads
                // (#1772); the glyph for a post with none, or one that will
                // not come.
                let awaitsThumbnail = deleted.post.thumbnailURL != nil && imagePipeline != nil
                content.image = awaitsThumbnail ? Surface.groundImage(size: CGSize(width: 48, height: 48)) : glyph
                content.imageProperties.tintColor = awaitsThumbnail ? Surface.mediaGround : .secondaryLabel
                content.imageProperties.maximumSize = CGSize(width: 48, height: 48)
                content.imageProperties.reservedLayoutSize = CGSize(width: 48, height: 48)
                content.imageProperties.cornerRadius = 8
                if let url = deleted.post.thumbnailURL, let pipeline = imagePipeline {
                    Self.loadThumbnail(url, pipeline: pipeline, into: cell, title: content.text, glyph: glyph)
                }
                cell.accessories = restoring.contains(deleted.post.id) ? [.busy()] : []
            case .loading:
                cell.contentConfiguration = SkeletonRowConfiguration(sample: "A row of this list")
                cell.accessories = []
                return
            case .takingLonger:
                // Past 10 s (#1770): a row a tap retries.
                content.text = TakingLongerCopy.row
            case .failed:
                content = .cell()
                // "You’re offline…" when that is why (#794).
                content.text = FailureCopy.row(
                    for: viewModel.failure, fallback: "Couldn't load deleted posts. Tap to try again."
                )
                content.textProperties.color = .secondaryLabel
            case .empty:
                content = .cell()
                content.text = "No recently deleted posts."
                content.textProperties.color = .secondaryLabel
            }
            cell.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource<Int, Item>(collectionView: collectionView) { collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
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
        case .loaded(let posts) where posts.isEmpty: snapshot.appendItems([.empty])
        case .loaded(let posts): snapshot.appendItems(posts.map { .post($0.post.id) })
        }
        let animated = view.window != nil
        if case .loading = viewModel.phase {
            dataSource.apply(snapshot, animatingDifferences: animated)
        } else {
            // The answer waits out the bones' minimum (#1770).
            loadingGate.landed { [weak self] in self?.dataSource.apply(snapshot, animatingDifferences: animated) }
        }
    }

    private func confirmRestore(_ deleted: DeletedPost, from indexPath: IndexPath) {
        let sheet = UIAlertController(
            title: "Restore this post?",
            message: "It goes back on your profile where it was.",
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "Restore", style: .default) { [weak self] _ in
            self?.restore(deleted)
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let popover = sheet.popoverPresentationController, let cell = collectionView.cellForItem(at: indexPath) {
            popover.sourceView = cell
            popover.sourceRect = cell.bounds
        }
        present(sheet, animated: true)
    }

    /// The row says so while the post comes back (#1775), then leaves, or
    /// returns to normal with the error.
    private func restore(_ deleted: DeletedPost) {
        let id = deleted.post.id
        guard !restoring.contains(id) else { return }
        restoring.insert(id)
        showRestoring(id)
        Task { [weak self] in
            guard let self else { return }
            defer {
                restoring.remove(id)
                showRestoring(id)
            }
            do {
                try await viewModel.restore(deleted)
                Feedback.success("Post restored", symbol: AppSymbol.undo.name(role: .mark), from: self)
            } catch {
                let message = (error as? PostRestoreError) == .tooLate
                    ? "This post was deleted more than 30 days ago and can't be restored."
                    : "Couldn't restore this post. Try again."
                let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }
}

extension RecentlyDeletedViewController: UICollectionViewDelegate {
    package func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .post, .failed: true
        default: false
        }
    }

    package func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .post: if let deleted = deletedPost(at: indexPath) { confirmRestore(deleted, from: indexPath) }
        case .failed: Task { await viewModel.load() }
        case .takingLonger:
            loadingGate.retry()
            Task { await viewModel.load() }
        default: break
        }
    }
}

extension RecentlyDeletedViewController {
    /// A post's thumbnail over its ground (#1772): it dissolves in when it
    /// lands; a failed one gives the glyph back.
    package static func loadThumbnail(
        _ url: URL, pipeline: ImagePipeline, into cell: UICollectionViewListCell, title: String?, glyph: UIImage?
    ) {
        Task { [weak cell] in
            let image = try? await pipeline.image(for: url, size: .px256)
            guard let cell, var current = cell.contentConfiguration as? UIListContentConfiguration,
                  current.text == title else { return }
            current.image = image ?? glyph
            current.imageProperties.tintColor = image == nil ? .secondaryLabel : nil
            UIView.transition(with: cell, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                cell.contentConfiguration = current
            }
        }
    }
}

#if DEBUG
extension RecentlyDeletedViewController {
    /// Internal for tests: restores the post at `index`, as the swipe does.
    package func debugRestore(at index: Int) {
        guard case .loaded(let posts) = viewModel.phase, posts.indices.contains(index) else { return }
        restore(posts[index])
    }

    /// Internal for tests: whether `id`'s row is on screen, and wears the
    /// loader (#1775).
    package func debugRow(_ id: PostID) -> (shown: Bool, busy: Bool) {
        collectionView.layoutIfNeeded()
        guard let indexPath = dataSource.indexPath(for: .post(id)),
              let cell = collectionView.cellForItem(at: indexPath) else { return (false, false) }
        func descendants(_ view: UIView) -> [UIView] { view.subviews + view.subviews.flatMap(descendants) }
        return (true, descendants(cell).contains { $0.accessibilityLabel == "In progress" })
    }
}
#endif

// MARK: - How it is left (#1144)

extension RecentlyDeletedViewController: StackScreen {
    package var leaving: ScreenLeaving { .nativeBack }
}
