import CoreModels
import CoreStorage
import DesignSystem
import FeedInterface
import UIKit
import VoiceKitUI

/// The author's drafts, ONE LIST FOR EVERY KIND (#3106): words, voices, and
/// posts with photos and videos, newest first. Pushed from the Text Post
/// sheet's "Drafts" and from the media picker's, which reaches it through
/// `TextPostScreenBuilding.makeDraftsScreen`.
///
/// A tap takes the draft up again where it stopped; a swipe deletes it, with
/// Undo; Select deletes several.
final class PostDraftsViewController: UIViewController {
    enum Entry: Hashable {
        case text(String)
        case media(String)

        var choice: PostDraftChoice {
            switch self {
            case .text(let id): .text(id: id)
            case .media(let id): .media(id: id)
            }
        }
    }

    private let store: PostDraftStore
    /// Whether the drafts with media are listed: not where nothing could open
    /// one (a builder with no upload flow behind it).
    private let listsMedia: Bool
    /// Takes the draft tapped up again. A draft that cannot be opened throws,
    /// and the list says why.
    private let open: @MainActor (PostDraftChoice) async throws -> Void

    private(set) var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, Entry>!
    private let emptyState = EmptyStateView()
    private let observers = NotificationTokens()
    private var mediaObservation: StoreObservation?
    private let bar = BarItemStore()
    /// The draft being opened: its row says so, and the others wait.
    private var opening: Entry?
    /// The covers read so far, with the save each belongs to.
    private var covers: [String: (savedAtMS: Int64, image: UIImage)] = [:]

    init(
        store: PostDraftStore, listsMedia: Bool,
        open: @escaping @MainActor (PostDraftChoice) async throws -> Void
    ) {
        self.store = store
        self.listsMedia = listsMedia
        self.open = open
        super.init(nibName: nil, bundle: nil)
        title = "Drafts"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        configureList()
        emptyState.configure(
            symbolName: AppSymbol.document.name(role: .mark),
            title: "No drafts",
            subtitle: "Posts you save as drafts appear here."
        )
        emptyState.isUserInteractionEnabled = false
        emptyState.pin(to: view)
        observers.replace(with: [
            NotificationCenter.default.addObserver(
                forName: PostDraftStore.didChangeNotification, object: store, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload(animated: true) }
            },
        ])
        mediaObservation = store.media.changes.observeOnMain { [weak self] in self?.reload(animated: true) }
        reload(animated: false)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // The footer below belongs to the screen this one was pushed from.
        navigationController?.setToolbarHidden(true, animated: animated)
    }

    // MARK: - The list

    private func configureList() {
        var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        configuration.footerMode = .supplementary
        configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            guard let self, !isSelecting, let entry = dataSource.itemIdentifier(for: indexPath) else { return nil }
            let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
                self?.delete([entry])
                done(true)
            }
            return UISwipeActionsConfiguration(actions: [delete])
        }
        collectionView = UICollectionView(
            frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: configuration)
        )
        collectionView.backgroundColor = .systemBackground
        // A titled header: the soft blur covers the bar (#1591) — see
        // `applyTopEdge(for:)`.
        collectionView.applyTopEdge(for: .titled)
        collectionView.allowsMultipleSelectionDuringEditing = true
        collectionView.delegate = self
        collectionView.pin(to: view)

        let row = UICollectionView.CellRegistration<UICollectionViewListCell, Entry> { [weak self] cell, _, entry in
            guard let self, let content = content(of: entry) else { return }
            cell.contentConfiguration = content
            cell.accessories = [
                .multiselect(displayed: .whenEditing),
                entry == opening ? .busy() : .disclosureIndicator(displayed: .whenNotEditing),
            ]
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { list, indexPath, entry in
            list.dequeueConfiguredReusableCell(using: row, for: indexPath, item: entry)
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, _ in
            guard let self else { return }
            var content = UIListContentConfiguration.groupedFooter()
            content.text = Self.footerText(byteCount: store.voiceByteCount + (listsMedia ? store.media.byteCount : 0))
            content.textProperties.numberOfLines = 0
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { list, _, indexPath in
            list.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
    }

    private func content(of entry: Entry) -> UIListContentConfiguration? {
        var content = UIListContentConfiguration.subtitleCell()
        content.textProperties.numberOfLines = 3
        content.secondaryTextProperties.color = .secondaryLabel
        switch entry {
        case .text(let id):
            guard let draft = store.draft(id) else { return nil }
            content.text = draft.text.isEmpty ? "Voice post" : MentionText.shown(draft.text)
            content.secondaryText = Self.secondLine(for: draft, saved: Self.date(draft.updatedAtMS))
            let symbol: AppSymbol = draft.voice == nil ? .alignLeft : .mic
            content.image = symbol.image(role: .mark)
            content.imageProperties.tintColor = .secondaryLabel
        case .media(let id):
            guard let draft = store.media.drafts.first(where: { $0.id == id }) else { return nil }
            // A text or voice post that did not go out waits here too (#3107).
            content.text = draft.text.isEmpty ? (draft.words == nil ? "No caption yet" : draft.itemsText) : draft.text
            if draft.text.isEmpty { content.textProperties.color = .secondaryLabel }
            content.secondaryText = Self.secondLine(for: draft, saved: Self.date(draft.updatedAtMS))
            if let cover = cover(of: draft) {
                content.image = cover
            } else {
                content.image = Self.symbol(for: draft.words).image(role: .mark)
                content.imageProperties.tintColor = .secondaryLabel
            }
        }
        content.imageProperties.maximumSize = Self.coverSize
        content.imageProperties.reservedLayoutSize = Self.coverSize
        content.imageProperties.cornerRadius = 8
        return content
    }

    private static func symbol(for words: MediaDraftSummary.Words?) -> AppSymbol {
        switch words {
        case .text: .alignLeft
        case .voice: .mic
        case nil: .gallery
        }
    }

    private static let coverSize = CGSize(width: 48, height: 48)

    /// The draft's own small JPEG, squared for the row and read once a save.
    private func cover(of draft: MediaDraftSummary) -> UIImage? {
        if let read = covers[draft.id], read.savedAtMS == draft.updatedAtMS { return read.image }
        guard let picture = UIImage(contentsOfFile: store.media.folder(of: draft.id).coverURL.path) else { return nil }
        let side = Self.coverSize
        let scale = max(side.width / max(picture.size.width, 1), side.height / max(picture.size.height, 1))
        let drawn = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
        let square = UIGraphicsImageRenderer(size: side).image { _ in
            picture.draw(in: CGRect(
                x: (side.width - drawn.width) / 2, y: (side.height - drawn.height) / 2,
                width: drawn.width, height: drawn.height
            ))
        }
        covers[draft.id] = (draft.updatedAtMS, square)
        return square
    }

    private static func date(_ milliseconds: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000)
    }

    /// Both kinds in one order: by the date the row shows.
    private var entries: [Entry] {
        let texts = store.drafts.map { (entry: Entry.text($0.id), savedAtMS: $0.updatedAtMS) }
        let media = listsMedia
            ? store.media.drafts.map { (entry: Entry.media($0.id), savedAtMS: $0.updatedAtMS) }
            : []
        return (texts + media).enumerated().sorted { one, other in
            one.element.savedAtMS == other.element.savedAtMS
                ? one.offset < other.offset
                : one.element.savedAtMS > other.element.savedAtMS
        }.map(\.element.entry)
    }

    private func reload(animated: Bool) {
        let entries = entries
        var snapshot = NSDiffableDataSourceSnapshot<Int, Entry>()
        // No section, no footer: "Drafts stay on this iPhone" has nothing to
        // speak of over an empty list.
        if !entries.isEmpty {
            snapshot.appendSections([0])
            snapshot.appendItems(entries)
        }
        // A draft saved in place keeps its id and changes its text: without a
        // reconfigure its row would keep the old words.
        let shown = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(entries.filter(shown.contains))
        dataSource.apply(snapshot, animatingDifferences: animated)
        if !entries.isEmpty, !shown.isEmpty { refreshFooter() }
        emptyState.isHidden = !entries.isEmpty
        if entries.isEmpty { setSelecting(false) }
        updateBar(animated: animated)
    }

    private func refreshFooter() {
        let kind = UICollectionView.elementKindSectionFooter
        guard let footer = collectionView.supplementaryView(
            forElementKind: kind, at: IndexPath(item: 0, section: 0)
        ) as? UICollectionViewListCell, var content = footer.contentConfiguration as? UIListContentConfiguration
        else { return }
        content.text = Self.footerText(byteCount: store.voiceByteCount + (listsMedia ? store.media.byteCount : 0))
        footer.contentConfiguration = content
    }

    // MARK: - Selecting several

    static let selectItemID = "drafts.select"
    static let deleteItemID = "drafts.delete"
    private static let deleteToastID = "drafts.delete"

    var isSelecting: Bool { collectionView.isEditing }

    private var selectedEntries: [Entry] {
        guard isSelecting else { return [] }
        return (collectionView.indexPathsForSelectedItems ?? []).sorted().compactMap(dataSource.itemIdentifier(for:))
    }

    func setSelecting(_ selecting: Bool) {
        guard selecting != isSelecting else { return }
        for path in collectionView.indexPathsForSelectedItems ?? [] {
            collectionView.deselectItem(at: path, animated: false)
        }
        collectionView.isEditing = selecting
        updateBar(animated: view.window != nil)
    }

    /// `[Select]`, then `[Delete (2)] [Done]`: the notifications list's corner
    /// (`NotificationsViewController+Select`), kept by identifier so the bar
    /// morphs one word into the other.
    private func updateBar(animated: Bool) {
        let selecting = isSelecting
        let hasDrafts = !dataSource.snapshot().itemIdentifiers.isEmpty
        let select = bar.item(Self.selectItemID, variant: selecting, make: {
            let word = BarItems.title(
                id: Self.selectItemID, title: selecting ? "Done" : "Select", prominent: selecting
            ) { [weak self] in
                guard let self else { return }
                setSelecting(!isSelecting)
            }
            if selecting { word.tintColor = Palette.prominentGlassTint }
            return word
        }, update: { item in
            item.isEnabled = selecting || hasDrafts
        })
        guard selecting else {
            bar.apply(trailing: [select], to: self, animated: animated)
            return
        }
        let count = selectedEntries.count
        let title = count == 0 ? "Delete" : "Delete (\(count))"
        let deletion = bar.item(Self.deleteItemID, variant: title, make: {
            let word = BarItems.title(id: Self.deleteItemID, title: title) { [weak self] in
                guard let self else { return }
                delete(selectedEntries)
            }
            word.tintColor = .systemRed
            return word
        }, update: { item in
            item.isEnabled = count > 0
            item.accessibilityLabel = count == 1 ? "Delete 1 draft" : "Delete \(count) drafts"
        })
        bar.apply(
            trailing: [select, bar.separator(before: Self.deleteItemID), deletion], to: self, animated: animated
        )
    }

    // MARK: - Deleting

    /// Off the list at once, their files freed when "Undo" has gone.
    func delete(_ entries: [Entry]) {
        guard !entries.isEmpty else { return }
        setSelecting(false)
        let texts = entries.compactMap { if case .text(let id) = $0 { id } else { nil } }
        let media = entries.compactMap { if case .media(let id) = $0 { id } else { nil } }
        let store = store
        let removedTexts = store.remove(texts)
        let removedMedia = store.media.remove(media)
        Feedback.undoable(
            entries.count == 1 ? "Draft deleted" : "\(entries.count) drafts deleted",
            symbol: AppSymbol.trash.name(role: .mark),
            from: self,
            id: Self.deleteToastID,
            commit: {
                store.forget(removedTexts)
                removedMedia.commit()
            },
            undo: {
                store.restore(removedTexts)
                removedMedia.undo()
            }
        )
    }

    // MARK: - Opening

    private func take(_ entry: Entry) {
        guard opening == nil else { return }
        opening = entry
        reconfigure(entry)
        Task { [weak self, open] in
            var failure: (any Error)?
            do { try await open(entry.choice) } catch { failure = error }
            guard let self else { return }
            opening = nil
            reconfigure(entry)
            guard let failure else { return }
            let alert = UIAlertController(
                title: "Couldn't open this draft", message: failure.localizedDescription, preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }

    private func reconfigure(_ entry: Entry) {
        var snapshot = dataSource.snapshot()
        guard snapshot.itemIdentifiers.contains(entry) else { return }
        snapshot.reconfigureItems([entry])
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    #if DEBUG
    /// Internal for tests: the rows, in order, and a tap on one.
    var debugEntries: [Entry] { dataSource.snapshot().itemIdentifiers }
    func debugTap(_ entry: Entry) { take(entry) }
    #endif
}

// MARK: - What the rows say

extension PostDraftsViewController {
    /// "Saved 2 hours ago", and the voice's length when the draft has one
    /// (#2209), in a voice post's seconds (#2294): "Voice 12″ · Saved 2 hours
    /// ago".
    static func secondLine(for draft: PostDraft, saved: Date, now: Date = Date()) -> String {
        let age = TimeText.phrase(.saved, saved, now: now)
        guard let voice = draft.voice else { return age }
        let length = VoiceView.timerText(voice.duration, style: VoiceView.TimerStyle(role: .post(author: nil)))
        return "Voice \(length) \u{00B7} \(age)"
    }

    /// "3 items · Saved 2 hours ago"; a single one by its kind.
    static func secondLine(for draft: MediaDraftSummary, saved: Date, now: Date = Date()) -> String {
        "\(draft.itemsText) \u{00B7} \(TimeText.phrase(.saved, saved, now: now))"
    }

    /// Where the drafts are, and the room they take: said once, at the foot.
    static func footerText(byteCount: Int64) -> String {
        let place = "Drafts stay on this iPhone."
        guard byteCount > 0 else { return place }
        return "\(place) They take \(ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file))."
    }
}

extension PostDraftsViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard !isSelecting else { return updateBar(animated: true) }
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let entry = dataSource.itemIdentifier(for: indexPath) else { return }
        take(entry)
    }

    func collectionView(_ collectionView: UICollectionView, didDeselectItemAt indexPath: IndexPath) {
        guard isSelecting else { return }
        updateBar(animated: true)
    }
}

// MARK: - How it is left (#1144)

extension PostDraftsViewController: StackScreen {
    var leaving: ScreenLeaving { .nativeBack }
}
