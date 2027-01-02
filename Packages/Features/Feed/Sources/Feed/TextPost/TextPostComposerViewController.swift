import CoreModels
import CoreStorage
import DesignSystem
import EmoteKit
import FeedInterface
import LaunchArguments
import MapsInterface
import MediaCore
import Transitions
import UIKit

/// The "+" menu's Text Post (#3272): a full-screen page that is one free text.
///
/// ```
///   ✕                     Drafts (1)  Post
///   (◉) Nora Martin
///   What's happening?
///
///   [ a channel's card, when it shares one ]
///
///   (📍 Around Bercy)              @  ☺
/// ```
///
/// "Post" stores the post on the phone and closes the page, as a photo's does:
/// it goes out behind the app, which says how it ends (#3107). The page never
/// becomes the post's.
///
/// ⚠️ A CHANNEL'S CARD IS THE EXCEPTION (#2216): nothing stores one yet, so that
/// post goes straight out, and the page stays until it is.
final class TextPostComposerViewController: UIViewController {
    private let publisher: any TextPostPublishing
    let drafts: PostDraftStore
    /// The draft to open on, and the way to a media draft (#3106); nil lists
    /// the text drafts alone. See `TextPostComposerViewController+Drafts`.
    let drafting: TextPostDrafting?
    /// Where the post stands on the map (#3102). Nil: no row, off the map.
    let placeChooser: (any PostPlaceChoosing)?
    private let author: TextPostAuthor
    private let pipeline: ImagePipeline

    private let authorRow: TextPostAuthorRow
    let field: FormField
    private let keyboard: EmoteKeyboard
    private let content = UIStackView()
    /// The card the page was opened with, until its author removes it.
    private(set) var embed: PostEmbed?
    private var card: ShowcaseAttachmentView?

    /// The draft on the page, when it came from one: saving writes over it, and
    /// posting deletes it.
    var editingDraftID: String?
    /// "Post" was tapped: one post, however many taps.
    private(set) var isPosting = false
    private var draftCount = 0
    private var draftCountObservation: DraftCountObservation?

    /// The bar's identities (`dev/BAR_CONTRACT.md`).
    enum ItemID {
        static let cancel = "textpost.cancel"
        static let drafts = "textpost.drafts"
        static let post = "textpost.post"
    }

    private lazy var postItem: UIBarButtonItem = {
        let item = BarItems.title(id: ItemID.post, title: "Post") { [weak self] in self?.post() }
        item.style = .done
        return item
    }()
    private lazy var draftsItem = makeDraftsItem()

    init(
        publisher: any TextPostPublishing, drafts: PostDraftStore, drafting: TextPostDrafting?,
        author: TextPostAuthor, placeChooser: (any PostPlaceChoosing)?, attaching embed: PostEmbed?,
        pipeline: ImagePipeline
    ) {
        self.publisher = publisher
        self.drafts = drafts
        self.drafting = drafting
        self.author = author
        self.placeChooser = placeChooser
        self.embed = embed
        self.pipeline = pipeline
        authorRow = TextPostAuthorRow(pipeline: pipeline)
        (field, keyboard) = FormField.emotesWithKeyboard(FormField.Configuration(
            kind: .lines(minimum: 1), name: "Your post", textStyle: .title3, placeholder: "What's happening?",
            ground: .page
        ))
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - The page

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Surface.plainPage
        navigationItem.leftBarButtonItem = BarItems.icon(
            id: ItemID.cancel, image: AppSymbol.closeMark.image(role: .control), label: "Cancel"
        ) { [weak self] in self?.cancelTapped() }
        setOwnTrailingBarItems(trailingItems, animated: false)
        layOut()
        field.inputIdentifier = "textpost.text"
        field.onChange = { [weak self] _ in self?.refreshPost() }
        authorRow.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            author.openSwitcher(from: authorRow.face, over: self)
        }, for: .primaryActionTriggered)
        author.onChange = { [weak self] in self?.showAuthor() }
        showAuthor()
        author.start()
        showCard()
        draftCountObservation = DraftCountObservation(drafts) { [weak self] count in self?.draftCountChanged(count) }
        openTheFirstDraft()
        refreshPost()
    }

    private var hasAppeared = false

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // ⚠️ HERE, NOT ONCE IT HAS APPEARED: the keyboard then rises with the
        // page, in one movement. At the words' end the first time; back from a
        // pull let go (#3279) or from the drafts, where the cursor was.
        if !isPosting { hasAppeared ? field.focus() : field.focusAtEnd() }
        hasAppeared = true
        #if DEBUG
        runDebugHooks()
        #endif
    }

    private func layOut() {
        let line = TextPostKeyboardLine(place: placeChooser?.makeCompactRow(over: self), keyboard: keyboard)
        line.constrain(in: view) { _ in
            line.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor)
            line.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
            line.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        }
        let scroll = FormScrollView()
        scroll.install(on: view, above: line)
        content.axis = .vertical
        content.spacing = Spacing.md
        content.addArrangedSubview(authorRow)
        content.addArrangedSubview(field)
        content.constrain(in: scroll) { _ in
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Spacing.sm)
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Spacing.xl)
            content.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Spacing.lg)
            content.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Spacing.lg)
        }
        // The page is the text: the empty room under it writes too.
        let tap = UITapGestureRecognizer(target: self, action: #selector(pageTapped))
        tap.delegate = self
        scroll.addGestureRecognizer(tap)
        // Over the line, and over the text: the people and the emotes offered
        // while a word is typed.
        keyboard.embedSuggestions(
            in: view, leading: content.leadingAnchor, trailing: content.trailingAnchor, bottom: line.topAnchor
        )
    }

    @objc private func pageTapped() {
        guard !isPosting else { return }
        field.focusAtEnd()
    }

    private func showAuthor() { authorRow.show(author.shown, canSwitch: author.canSwitch) }

    // MARK: - The bar

    /// The edge first: "Post", then "Drafts", as the gallery has them.
    private var trailingItems: [UIBarButtonItem] { [postItem, draftsItem] }

    private func makeDraftsItem() -> UIBarButtonItem {
        BarItems.drafts(id: ItemID.drafts, count: draftCount) { [weak self] in self?.showDrafts() }
    }

    private func draftCountChanged(_ count: Int) {
        guard count != draftCount else { return }
        draftCount = count
        draftsItem = makeDraftsItem()
        guard !isPosting else { return }
        setOwnTrailingBarItems(trailingItems, animated: viewIfLoaded?.window != nil)
    }

    func refreshPost() { postItem.isEnabled = canPost }

    private var canPost: Bool { !isPosting && (!words.isEmpty || embed != nil || keptVoice != nil) }

    var words: String { field.text.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: - A channel's card (#2216)

    private func showCard() {
        guard let embed else { return }
        let card = ShowcaseAttachmentView()
        card.show(embed, pipeline: pipeline)
        card.onRemove = { [weak self] in self?.removeCard() }
        content.addArrangedSubview(card)
        self.card = card
    }

    /// The card's ✕: the words are then a plain text post.
    func removeCard() {
        guard !isPosting else { return }
        embed = nil
        card?.removeFromSuperview()
        card = nil
        refreshPost()
    }

    // MARK: - Posting

    func post() {
        guard canPost else { return }
        isPosting = true
        refreshPost()
        view.endEditing(true)
        // What is on the page at the tap.
        let (text, embed, place) = (field.text, embed, placeChooser?.choiceToPublish() ?? PostPlaceChoice())
        let voice = keptVoice
        // A card's post goes straight out, so it can ask who it is by.
        let known = embed == nil ? author.known : nil
        if embed != nil { holdPage(true) }
        Task {
            do {
                var by = known
                if by == nil { by = await author.current() }
                guard let by else { throw NoAuthor() }
                if let embed {
                    try await publisher.publishShowcase(text, embed: embed, place: place, as: by)
                } else {
                    try await publisher.post(text, voice: voice, place: place, as: by)
                }
                // The post is stored, or out: the draft it came from is that.
                if let editingDraftID { drafts.delete(editingDraftID) }
                close()
            } catch {
                isPosting = false
                if embed != nil { holdPage(false) }
                refreshPost()
                say(error)
            }
        }
    }

    /// While a card's post is on its way: the word gives way to the bar's
    /// loader, and the page takes nothing more.
    private func holdPage(_ held: Bool) {
        navigationItem.leftBarButtonItem?.isEnabled = !held
        content.isUserInteractionEnabled = !held
        let items = held ? [BarItems.busy(id: ItemID.post, label: "Posting")] : trailingItems
        setOwnTrailingBarItems(items, animated: view.window != nil)
    }

    private struct NoAuthor: Error {}

    private func say(_ error: any Error) {
        let alert = UIAlertController(
            title: "Couldn't Post",
            message: (error as? any LocalizedError)?.errorDescription
                ?? "Your post wasn't sent. Your text is still here, so you can try again.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak self] _ in self?.field.focusAtEnd() })
        (navigationController ?? self).present(alert, animated: true)
    }

    // MARK: - Leaving

    private func cancelTapped() {
        guard !isPosting else { return }
        guard hasUnsavedChanges else { return close() }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Save Draft", style: .default) { [weak self] _ in
            self?.saveDraftAndClose()
        })
        sheet.addAction(UIAlertAction(title: "Delete Draft", style: .destructive) { [weak self] _ in
            self?.deleteDraftAndClose()
        })
        sheet.addAction(UIAlertAction(title: "Keep Editing", style: .cancel))
        sheet.popoverPresentationController?.sourceItem = navigationItem.leftBarButtonItem
        (navigationController ?? self).present(sheet, animated: true)
    }

    func close() {
        view.endEditing(true)
        closePresentation()
        #if DEBUG
        debugOnClose?()
        #endif
    }

    #if DEBUG
    /// The page closed: a test's window presents nothing.
    var debugOnClose: (() -> Void)?
    private var didRunDebugHooks = false

    /// `-text-post-type <text>`: the page opens with this written.
    /// `-text-post-send <text>`: writes it, then posts. The simulator cannot
    /// type into a field.
    private func runDebugHooks() {
        guard !didRunDebugHooks else { return }
        didRunDebugHooks = true
        if let text = LaunchArgument.textPostType.value() {
            field.text = text
            refreshPost()
        }
        if let text = LaunchArgument.textPostSend.value() {
            field.text = text
            refreshPost()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.post() }
        }
    }
    #endif
}

extension TextPostComposerViewController: UIGestureRecognizerDelegate {
    /// The empty room only: the text, the author and the card answer their own
    /// touches.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touch.view is UIScrollView && !(touch.view is UITextView) || touch.view === content
    }
}

extension TextPostComposerViewController: StackScreen {
    /// Its ✕ alone, which asks before it loses anything.
    var leaving: ScreenLeaving { .controlsOnly }
}

/// Pulled down from its top (#3279): its ✕'s question, or the keyboard and the
/// page together.
extension TextPostComposerViewController: PagePullClosing {
    var pagePull: PagePull { isPosting ? .stays : hasUnsavedChanges ? .asks : .closes }
    func askBeforeClosing() { cancelTapped() }
}
