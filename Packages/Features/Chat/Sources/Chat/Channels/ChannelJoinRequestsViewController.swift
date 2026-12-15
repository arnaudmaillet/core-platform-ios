import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// The join requests list (#2215): who asked to join the channels the
/// viewer runs, and when, each with Approve and Decline; the bar's menu
/// answers them all. One section per channel, each titled with its name.
final class ChannelJoinRequestsViewController: UIViewController {
    private let viewModel: ChannelJoinRequestsViewModel
    private let imagePipeline: ImagePipeline?

    /// A requester's row: their profile.
    var onOpenProfile: ((ProfileID, String) -> Void)?

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<ConversationID, ProfileID>!
    private let statusView = InboxStatusView()
    private var state = ChannelJoinRequestsViewModel.State()
    private lazy var allItem = UIBarButtonItem(title: "All", menu: allMenu())

    init(viewModel: ChannelJoinRequestsViewModel, imagePipeline: ImagePipeline?) {
        self.viewModel = viewModel
        self.imagePipeline = imagePipeline
        super.init(nibName: nil, bundle: nil)
        navigationItem.title = "Join Requests"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        configureList()
        statusView.isHidden = true
        statusView.pin(to: view, relativeTo: .safeArea)
        navigationItem.rightBarButtonItem = allItem
        viewModel.onStateChange = { [weak self] state in self?.render(state) }
        viewModel.onFailure = { [weak self] message in
            guard let self else { return }
            Feedback.failure(message, from: self)
        }
        render(viewModel.state)
        viewModel.load()
    }

    private func allMenu() -> UIMenu {
        UIMenu(children: [
            UIAction(title: "Approve All", image: AppSymbol.checkCircle.image(role: .control)) { [weak self] _ in
                self?.confirmAll(approve: true)
            },
            UIAction(title: "Decline All", image: AppSymbol.closeCircle.image(role: .control), attributes: .destructive) { [weak self] _ in
                self?.confirmAll(approve: false)
            },
        ])
    }

    private func confirmAll(approve: Bool) {
        let count = state.count
        guard count > 0 else { return }
        let noun = count == 1 ? "1 request" : "\(count) requests"
        let alert = UIAlertController(
            title: approve ? "Approve \(noun)?" : "Decline \(noun)?",
            message: approve ? "They'll subscribe and see every post." : "They can ask again later.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: approve ? "Approve All" : "Decline All", style: approve ? .default : .destructive) {
            [weak self] _ in self?.viewModel.answerAll(approve: approve)
        })
        present(alert, animated: true)
    }

    // MARK: - The list

    private func configureList() {
        let layout = UICollectionViewCompositionalLayout { [weak self] _, environment in
            var section = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            // Every section names its channel, a lone one too (the owner,
            // 2026-11-10): without it nothing on the screen said which
            // channel the requests were for.
            section.headerMode = (self?.state.groups.isEmpty ?? true) ? .none : .supplementary
            return NSCollectionLayoutSection.list(using: section, layoutEnvironment: environment)
        }
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.applyTopEdge(for: .titled)
        collectionView.pin(to: view)

        // A list of people in a grouped list, by channel (#2902): the kind's
        // rows, the list's own cards and headers.
        let cell = PersonListKind.people.rowRegistration(of: ChannelJoinRequestsViewModel.Row.self) {
            [weak self] cell, _, row in
            self?.configure(cell, with: row)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] cell, _, path in
            var content = UIListContentConfiguration.header()
            content.text = self?.state.groups[safe: path.section]?.channel.name
            cell.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] collectionView, path, id in
            guard let row = self?.state.groups[safe: path.section]?.rows.first(where: { $0.id == id }) else { return nil }
            return collectionView.dequeueConfiguredReusableCell(using: cell, for: path, item: row)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, path in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: path)
        }
    }

    private func configure(_ cell: PersonListCell, with row: ChannelJoinRequestsViewModel.Row) {
        let when = RelativeAgeFormatter.short(from: row.requestedAt, to: Date())
        let second = [row.handle.map { "@\($0)" }, when].compactMap(\.self).joined(separator: " · ")
        let id = row.id
        let channel = row.channelID
        // The request's two answers, one slot (#2231): Approve on the row
        // action's tinted ground — repeated on every request — and a ✕.
        cell.configure(
            with: PersonRowContent(
                displayName: row.name, handle: second,
                monogram: MonogramAvatarView.monogram(name: row.name, handle: row.handle ?? "")
            ),
            trailing: .answer(PersonRowAnswer(
                name: row.name,
                onApprove: { [weak self] in self?.viewModel.answer(id, in: channel, approve: true) },
                onDecline: { [weak self] in self?.viewModel.answer(id, in: channel, approve: false) }
            ))
        )
        cell.avatar.setPicture(row.avatarURL, pipeline: imagePipeline)
    }

    // MARK: - Render

    private func render(_ next: ChannelJoinRequestsViewModel.State) {
        guard isViewLoaded else { return }
        let regrouped = (state.groups.count > 1) != (next.groups.count > 1)
        state = next
        allItem.isEnabled = !next.isEmpty && !next.isWorking
        switch next.phase {
        case .loading:
            statusView.isHidden = true
            return
        case .failed(let message):
            statusView.configure(
                symbol: AppSymbol.alertTriangle.name(role: .mark), title: "Something went wrong", message: message,
                actionTitle: "Try Again", action: { [weak self] in self?.viewModel.load() }
            )
            statusView.isHidden = false
            return
        case .loaded:
            statusView.configure(
                symbol: AppSymbol.profileCheck.name(role: .mark), title: "No requests",
                message: "When someone asks to join a channel you run, they wait here."
            )
            statusView.isHidden = !next.isEmpty || next.isWorking
        }
        var snapshot = NSDiffableDataSourceSnapshot<ConversationID, ProfileID>()
        for group in next.groups {
            snapshot.appendSections([group.channel.id])
            snapshot.appendItems(group.rows.map(\.id), toSection: group.channel.id)
        }
        if regrouped { collectionView.collectionViewLayout.invalidateLayout() }
        dataSource.apply(snapshot, animatingDifferences: view.window != nil)
    }
}

extension ChannelJoinRequestsViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let row = state.groups[safe: indexPath.section]?.rows[safe: indexPath.item] else { return }
        onOpenProfile?(row.id, row.name)
    }
}

// MARK: - How it is left (#1144)

extension ChannelJoinRequestsViewController: StackScreen {
    var leaving: ScreenLeaving { .nativeBack }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
