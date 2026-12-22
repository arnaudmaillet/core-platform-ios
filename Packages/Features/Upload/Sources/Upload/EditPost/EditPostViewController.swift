import CoreModels
import CoreNetworking
import DesignSystem
import MediaCore
import UIKit

/// "Edit post" (#3109): a sheet with the post's picture and its words in the
/// app's composer, `@` and `#` completion included. Save is off until something
/// changed, and becomes the loader while it works; a failure keeps the sheet
/// and the words, and offers to try again.
///
/// What cannot change (media, order, sound, voice, card) is said in one quiet
/// line under the words, rather than drawn as controls that do nothing.
///
/// ⚠️ ROOM FOR MORE, ON PURPOSE: the post's place and level on the map (#3098)
/// and its settings (#3110) come as sections of this same list, once the server
/// can change them. Until then nothing here stands for them.
final class EditPostViewController: UIViewController {
    private enum Section: Hashable {
        case cover, words
    }

    private enum Row: Hashable {
        case cover, words, failure
    }

    private static let saveID = "upload.editPost.save"

    private let postID: PostID
    private let model: EditPostViewModel
    private let imagePipeline: ImagePipeline
    /// The post was saved: whose it is.
    private let onSaved: (ProfileID) -> Void
    private var list: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Row>!
    private let loader = AppLoaderView(size: .large)
    /// Whether the bar shows the loader in Save's place.
    private var barIsSaving = false
    private var hasFocused = false
    /// False in a test: a real focus raises the system's keyboard over it.
    var focusesOnOpening = true

    init(
        postID: PostID, editor: any PostCaptionEditing, imagePipeline: ImagePipeline,
        onSaved: @escaping (ProfileID) -> Void
    ) {
        self.postID = postID
        self.onSaved = onSaved
        self.model = EditPostViewModel(id: postID, editor: editor)
        self.imagePipeline = imagePipeline
        super.init(nibName: nil, bundle: nil)
        title = "Edit Post"
        navigationItem.leftBarButtonItem = BarItems.icon(
            id: "upload.editPost.cancel", image: AppSymbol.closeMark.image(role: .control), label: "Cancel"
        ) { [weak self] in self?.cancel() }
        setOwnTrailingBarItems([saveItem], animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private lazy var saveItem = BarItems.title(id: Self.saveID, title: "Save", prominent: true) { [weak self] in
        self?.save()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Surface.sheet(Surface.page)
        configureList()
        loader.constrain(in: view) { parent in
            loader.centerXAnchor.constraint(equalTo: parent.centerXAnchor)
            loader.centerYAnchor.constraint(equalTo: parent.safeAreaLayoutGuide.centerYAnchor)
        }
        model.onChange = { [weak self] in self?.render() }
        model.start()
        render()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        focusOnce()
    }

    // MARK: - The list

    private func configureList() {
        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.backgroundColor = .clear
        config.footerMode = .supplementary
        list = UICollectionView(
            frame: view.bounds, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config)
        )
        list.backgroundColor = .clear
        list.keyboardDismissMode = .interactive
        list.delegate = self
        list.prefersSoftTopEdge()
        list.constrain(in: view) { parent in
            list.topAnchor.constraint(equalTo: parent.topAnchor)
            list.leadingAnchor.constraint(equalTo: parent.leadingAnchor)
            list.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
            list.bottomAnchor.constraint(equalTo: parent.keyboardLayoutGuide.topAnchor)
        }

        let cover = UICollectionView.CellRegistration<EditPostCoverCell, Row> { [weak self] cell, _, _ in
            guard let self, let face = model.face else { return }
            cell.configure(face, item: postID, pipeline: imagePipeline)
        }
        // The new post's own caption field: its emote panel, its `@` and `#`
        // completion, its growth.
        let words = UICollectionView.CellRegistration<NewPostCaptionCell, Row> { [weak self] cell, _, _ in
            guard let self else { return }
            cell.placeholder.text = model.face?.content == .text ? "Write something\u{2026}" : "Write a caption\u{2026}"
            cell.configure(text: model.caption) { [weak self] text in self?.model.type(text) }
        }
        let failure = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { cell, _, _ in
            var content = UIListContentConfiguration.cell()
            content.text = TakingLongerCopy.action
            content.textProperties.color = .tintColor
            cell.contentConfiguration = content
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: list) { list, path, row in
            switch row {
            case .cover: list.dequeueConfiguredReusableCell(using: cover, for: path, item: row)
            case .words: list.dequeueConfiguredReusableCell(using: words, for: path, item: row)
            case .failure: list.dequeueConfiguredReusableCell(using: failure, for: path, item: row)
            }
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, path in
            var content = UIListContentConfiguration.footer()
            content.text = self?.footer(ofSectionAt: path.section)
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { list, _, path in
            list.dequeueConfiguredReusableSupplementary(using: footer, for: path)
        }
    }

    // MARK: - Rendering

    private func render() {
        isModalInPresentation = model.hasChanges || model.phase == .saving
        let isLoading = model.phase == .loading
        if isLoading { loader.startAnimating() } else { loader.stopAnimating() }
        renderBar()
        renderRows()
        list.isUserInteractionEnabled = model.phase != .saving
        focusOnce()
    }

    private func renderBar() {
        let isSaving = model.phase == .saving
        saveItem.isEnabled = model.canSave
        guard isSaving != barIsSaving else { return }
        barIsSaving = isSaving
        // One identifier: the bar turns the word into the loader and back.
        setOwnTrailingBarItems(
            [isSaving ? BarItems.busy(id: Self.saveID, label: "Saving") : saveItem], animated: view.window != nil
        )
    }

    private func renderRows() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        switch model.phase {
        case .loading: break
        case .failed:
            snapshot.appendSections([.words])
            snapshot.appendItems([.failure])
        case .editing, .saving:
            if case .media? = model.face?.content {
                snapshot.appendSections([.cover])
                snapshot.appendItems([.cover])
            }
            snapshot.appendSections([.words])
            snapshot.appendItems([.words])
        }
        let current = dataSource.snapshot()
        if snapshot.itemIdentifiers != current.itemIdentifiers {
            dataSource.apply(snapshot, animatingDifferences: false)
        }
        syncWords()
        syncFooter()
    }

    /// The server's words in the field when they replaced the held copy's.
    /// ⚠️ NEVER A RECONFIGURE WHILE THE AUTHOR TYPES: the field is the source
    /// then, and re-reading it would move the caret.
    private func syncWords() {
        guard let cell = wordsCell, cell.text != model.caption else { return }
        cell.configure(text: model.caption) { [weak self] text in self?.model.type(text) }
    }

    private var wordsCell: NewPostCaptionCell? {
        dataSource.indexPath(for: .words).flatMap { list.cellForItem(at: $0) as? NewPostCaptionCell }
    }

    /// The words' footer, in place: it counts while the author types.
    private func syncFooter() {
        guard let section = dataSource.snapshot().indexOfSection(.words) else { return }
        let path = IndexPath(item: 0, section: section)
        guard let view = list.supplementaryView(
            forElementKind: UICollectionView.elementKindSectionFooter, at: path
        ) as? UICollectionViewListCell else { return }
        let text = footer(ofSectionAt: section)
        guard var content = view.contentConfiguration as? UIListContentConfiguration, content.text != text
        else { return }
        content.text = text
        view.contentConfiguration = content
    }

    private func footer(ofSectionAt index: Int) -> String? {
        guard dataSource.sectionIdentifier(for: index) == .words else { return nil }
        if case .failed(let message) = model.phase { return message }
        guard let face = model.face else { return nil }
        return Self.footer(for: face, isEmpty: model.isEmpty, remaining: model.remaining)
    }

    /// What stops the save, when something does; else what stays as posted.
    static func footer(for face: EditedPostFace, isEmpty: Bool, remaining: Int) -> String? {
        if remaining < 0 { return remaining == -1 ? "1 character too many." : "\(-remaining) characters too many." }
        if isEmpty, !face.allowsEmptyCaption { return "A text post can\u{2019}t be empty." }
        if remaining < EditPostViewModel.remainingShownFrom {
            return remaining == 1 ? "1 character left." : "\(remaining) characters left."
        }
        return switch face.content {
        case .media: "The media, its order and its sound stay as posted."
        case .voice: "The voice stays as posted."
        case .showcase: "The channel\u{2019}s card stays as posted."
        case .text: nil
        }
    }

    /// The keys come up on the words, once, when both the sheet and the words
    /// are there: changing them is all this sheet is for.
    private func focusOnce() {
        guard focusesOnOpening, !hasFocused, view.window != nil, presentedViewController == nil,
              model.phase == .editing else { return }
        list.layoutIfNeeded()
        guard let cell = wordsCell else { return }
        hasFocused = true
        cell.beginEditing()
    }

    // MARK: - Leaving

    /// Nothing changed: it closes. Otherwise it asks first.
    private func cancel() {
        guard model.phase != .saving else { return }
        guard model.hasChanges else {
            closePresentation()
            return
        }
        let alert = UIAlertController(title: "Discard changes?", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Keep Editing", style: .cancel))
        alert.addAction(UIAlertAction(title: "Discard", style: .destructive) { [weak self] _ in
            self?.closePresentation()
        })
        present(alert, animated: true)
    }

    /// Escape (two-finger Z) is Cancel's.
    override func accessibilityPerformEscape() -> Bool {
        cancel()
        return true
    }

    // MARK: - Saving

    private func save() {
        guard model.canSave else { return }
        Task { [weak self] in
            guard let self else { return }
            let failure = await model.save()
            if let failure { saveFailed(failure) } else { saved() }
        }
    }

    /// The change may not be in sight (a tile draws no caption), so the screen
    /// under the sheet says it.
    private func saved() {
        if let author = model.authorID { onSaved(author) }
        let host = navigationController?.presentingViewController ?? presentingViewController
        closePresentation { [weak host] in
            guard let host else { return }
            Feedback.success("Post updated", symbol: AppSymbol.checkCircle.name(role: .mark), from: host)
        }
    }

    private func saveFailed(_ error: any Error) {
        Haptics.play(.error)
        guard view.window != nil else { return }
        present(Self.failureAlert(error) { [weak self] in self?.save() }, animated: true)
    }

    static func failureAlert(_ error: any Error, retry: @escaping () -> Void) -> UIAlertController {
        // A refused mention won't be accepted by asking again: the words have
        // to change first.
        let refusal = (error as? ComposeError) == .mentionRefused ? ComposeError.mentionRefused.errorDescription : nil
        let alert = UIAlertController(
            title: "Couldn\u{2019}t save your changes",
            message: refusal ?? FailureCopy.message(for: error, fallback: "Your post is as it was. Try again."),
            preferredStyle: .alert
        )
        guard refusal == nil else {
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            return alert
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        let tryAgain = UIAlertAction(title: TakingLongerCopy.action, style: .default) { _ in retry() }
        alert.addAction(tryAgain)
        alert.preferredAction = tryAgain
        return alert
    }
}

extension EditPostViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath) == .failure
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        dataSource.itemIdentifier(for: indexPath) == .failure
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        model.reload()
    }
}

extension EditPostViewController: UIAdaptivePresentationControllerDelegate {
    /// A pull on a sheet with changes: the same question as Cancel.
    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        cancel()
    }
}
