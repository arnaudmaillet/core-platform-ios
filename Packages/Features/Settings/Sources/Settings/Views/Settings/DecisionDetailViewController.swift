import CoreModels
import CoreNetworking
import DesignSystem
import PostGrid
import ProfileData
import UIKit

/// Account Status → a restriction (#390): why it was imposed — the decision's
/// Statement of Reasons (DSA Art. 17) — and a way to appeal it (Art. 20).
/// Once appealed, the appeal's status comes from the server (#576): under
/// review, then upheld or reversed with the reviewer's reasons.
///
/// Opened from the label on one of the viewer's own posts too (#3112): the
/// decision is then looked up from the post, and the page says what it changes.
package final class DecisionDetailViewController: UIViewController {
    package enum Phase: Equatable {
        case loading
        case loaded(DecisionStatement)
        case failed
        /// A post's restriction whose decision the server does not name.
        case unknown
    }

    /// The post this page was opened from (#3112).
    private struct PostSubject {
        let id: PostID
        let standing: PostStanding
        let status: any AccountStatusProviding
    }

    package enum Section: Int, CaseIterable {
        case decision, facts, rule, appeal
    }

    package enum Item: Hashable {
        case restriction
        case detail(title: String, value: String)
        case text(String)
        case appeal
        /// The decision takes no appeal, or takes none any more: why.
        case noAppeal(String)
        case appealStatus(FiledAppeal)
        /// The way on when the decision is not named: Account Status.
        case accountStatus
        case retry
        /// A detail-shaped bone while the statement loads (charter P8).
        case skeleton(Int)
        /// The statement ran past 10 s (#1770): a row a tap retries.
        case takingLonger
    }

    /// The restriction; for a post, a stand-in until it is looked up.
    private var restriction: AccountRestriction
    private var decisionID: String?
    private let subject: PostSubject?
    private let reviewer: any ModerationDecisionReviewing
    private var phase: Phase = .loading {
        didSet { applySnapshot() }
    }
    /// Why the statement couldn't be read, kept beside `.failed` so the
    /// footer can say "You’re offline" when that is the cause (#794). Set
    /// before the phase, so the redraw `.failed` triggers already reads it.
    private var loadFailure: NetworkFailure?
    /// This decision's appeal, as the server holds it; nil before one is filed.
    private var appeal: FiledAppeal?
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!
    /// Whether the decision section last drew bones: leaving them cross-fades
    /// (P10).
    private var isShowingSkeleton = false

    package init(restriction: AccountRestriction, decisionID: String, reviewer: any ModerationDecisionReviewing) {
        self.restriction = restriction
        self.decisionID = decisionID
        self.reviewer = reviewer
        subject = nil
        super.init(nibName: nil, bundle: nil)
        title = restriction.title
        hidesBottomBarWhenPushed = true
    }

    /// What was decided about `post`, looked up among the account's
    /// restrictions.
    package init(
        post: PostID, standing: PostStanding, status: any AccountStatusProviding,
        reviewer: any ModerationDecisionReviewing
    ) {
        let kind: AccountRestriction.Kind = switch standing {
        case .limited: .reducedVisibility
        case .ageRestricted: .ageRestricted
        case .removed: .contentRemoved
        }
        restriction = AccountRestriction(id: post.rawValue, kind: kind, since: nil, until: nil)
        self.reviewer = reviewer
        subject = PostSubject(id: post, standing: standing, status: status)
        super.init(nibName: nil, bundle: nil)
        title = standing.label
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    package override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        var config = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        config.headerMode = .supplementary
        config.footerMode = .supplementary
        collectionView = UICollectionView(
            frame: view.bounds,
            collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config)
        )
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.prefersSoftTopEdge()
        collectionView.delegate = self
        view.addSubview(collectionView)
        configureDataSource()
        applySnapshot()
        load()
    }

    private func load() {
        phase = .loading
        Task { [weak self] in
            guard let self else { return }
            do {
                guard let decisionID = try await resolvedDecisionID() else {
                    phase = .unknown
                    return
                }
                async let appeals = try? reviewer.myAppeals()
                let statement = try await reviewer.statementOfReasons(decisionID: decisionID)
                appeal = await Self.appeal(for: decisionID, in: appeals ?? [])
                phase = .loaded(statement)
            } catch {
                loadFailure = NetworkFailure.of(error)
                phase = .failed
            }
        }
    }

    #if DEBUG
    /// Where the page stands. Tests.
    package var debugPhase: Phase { phase }
    #endif

    /// The decision to read; for a post, found from it first.
    private func resolvedDecisionID() async throws -> String? {
        if let decisionID { return decisionID }
        guard let subject, let found = try await subject.status.restriction(on: subject.id) else { return nil }
        restriction = found
        decisionID = found.decisionID
        return decisionID
    }

    /// Re-reads the appeal after filing one: the server's word, not the
    /// app's guess.
    private func refreshAppeal() {
        Task { [weak self] in
            guard let self, let decisionID, let appeals = try? await reviewer.myAppeals() else { return }
            appeal = Self.appeal(for: decisionID, in: appeals) ?? appeal
            applySnapshot()
        }
    }

    /// The account's own appeal on `decisionID` (a reporter's isn't theirs to see here).
    package static func appeal(for decisionID: String, in appeals: [FiledAppeal]) -> FiledAppeal? {
        appeals.first { $0.decisionID == decisionID && !$0.byReporter }
    }

    package static func decidedBy(automated: Bool) -> String {
        automated ? "An automated system" : "A member of our safety team"
    }

    /// The appeal row's words: what stage it is at, and when.
    package static func appealStatusText(_ appeal: FiledAppeal) -> (title: String, detail: String?) {
        let day = { (date: Date?) in date.map { TimeText.string($0, as: .date) } }
        switch appeal.status {
        case .pending:
            return ("Appeal under review", day(appeal.filedAt).map { "Sent on \($0)" })
        case .upheld:
            return ("Appeal reviewed: the decision stands", day(appeal.resolvedAt).map { "Decided on \($0)" })
        case .overturned:
            return ("Appeal reviewed: the decision was reversed", day(appeal.resolvedAt).map { "Decided on \($0)" })
        }
    }

    package static func appealFooter(_ appeal: FiledAppeal?) -> String {
        switch appeal?.status {
        case nil: "If you think this decision is wrong, tell us why and we'll review it again."
        case .pending?: "We're reviewing the decision again. You'll see the outcome here."
        case .upheld?, .overturned?: appeal.map { $0.reasons.isEmpty ? "" : "Reviewer's reasons: \($0.reasons)" } ?? ""
        }
    }

    private static func headerText(_ section: Section) -> String? {
        switch section {
        case .decision: nil
        case .facts: "What Happened"
        case .rule: "Rule Applied"
        case .appeal: nil
        }
    }

    /// The failed statement's footer, over its retry row: "You’re offline…"
    /// when that is why (#794).
    package static func failedFooter(_ failure: NetworkFailure?) -> String {
        FailureCopy.message(for: failure, fallback: "Couldn't load why this decision was made.")
    }

    private func footerText(_ section: Section) -> String? {
        switch (section, phase) {
        case (.decision, .failed):
            Self.failedFooter(loadFailure)
        case (.decision, .unknown):
            "This decision isn\u{2019}t among your account\u{2019}s restrictions. It may have been lifted."
        case (.rule, .loaded(let statement)) where !statement.policyVersion.isEmpty:
            "Policy version: \(statement.policyVersion)"
        case (.appeal, .loaded(let statement)):
            appeal == nil && statement.appealWindow != .open ? nil : Self.appealFooter(appeal)
        default:
            nil
        }
    }

    private func configureDataSource() {
        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            guard let self else { return }
            cell.accessories = []
            switch item {
            case .restriction:
                cell.contentConfiguration = restrictionContent()
            case .detail(let title, let value):
                var content = UIListContentConfiguration.valueCell()
                content.text = title
                content.secondaryText = value
                content.prefersSideBySideTextAndSecondaryText = false
                cell.contentConfiguration = content
            case .text(let text):
                var content = UIListContentConfiguration.cell()
                content.text = text
                cell.contentConfiguration = content
            case .appeal:
                var content = UIListContentConfiguration.cell()
                content.text = "Appeal This Decision"
                content.textProperties.color = .tintColor
                cell.contentConfiguration = content
            case .noAppeal(let why):
                var content = UIListContentConfiguration.cell()
                content.text = why
                content.textProperties.color = .secondaryLabel
                cell.contentConfiguration = content
            case .accountStatus:
                var content = UIListContentConfiguration.cell()
                content.text = "Account Status"
                cell.contentConfiguration = content
                cell.accessories = [.disclosureIndicator()]
            case .appealStatus(let appeal):
                var content = UIListContentConfiguration.subtitleCell()
                let text = Self.appealStatusText(appeal)
                content.text = text.title
                content.secondaryText = text.detail
                content.secondaryTextProperties.color = .secondaryLabel
                content.image = (appeal.status == .pending ? AppSymbol.clockFace : .checkCircle).image(role: .mark)
                content.imageProperties.tintColor = appeal.status == .overturned ? .systemGreen : .secondaryLabel
                cell.contentConfiguration = content
            case .retry:
                var content = UIListContentConfiguration.cell()
                content.text = "Try Again"
                content.textProperties.color = .tintColor
                cell.contentConfiguration = content
            case .skeleton:
                // Drawn by `SettingsSkeletonRowCell`.
                break
            case .takingLonger:
                var content = UIListContentConfiguration.cell()
                content.text = TakingLongerCopy.row
                content.textProperties.color = .secondaryLabel
                cell.contentConfiguration = content
            }
        }
        let skeletonRegistration = UICollectionView.CellRegistration<SettingsSkeletonRowCell, Int> { cell, _, index in
            cell.configure(redacting: Self.detailPlaceholder(index))
        }
        dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { collectionView, indexPath, item in
            if case .skeleton(let index) = item {
                return collectionView.dequeueConfiguredReusableCell(using: skeletonRegistration, for: indexPath, item: index)
            }
            return collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.header()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section).flatMap(Self.headerText)
            view.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.footer()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section).flatMap { self?.footerText($0) }
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            kind == UICollectionView.elementKindSectionHeader
                ? collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
    }

    /// What was decided: on the account, a warning; on a post, the label the
    /// author tapped, with nothing alarming about it (#3112).
    private func restrictionContent() -> UIListContentConfiguration {
        var content = UIListContentConfiguration.subtitleCell()
        content.secondaryTextProperties.color = .secondaryLabel
        if let standing = subject?.standing {
            content.text = standing.label
            // Nothing to say of when until the decision is found; a post's
            // restriction without an end is not called permanent.
            if restriction.since != nil {
                content.secondaryText = restriction.until == nil
                    ? restriction.since.map { TimeText.phrase(.since, $0) }
                    : AccountStatusViewController.period(of: restriction)
            }
            content.image = standing.symbol.image(role: .mark)
            content.imageProperties.tintColor = .secondaryLabel
        } else {
            content.text = restriction.title
            content.secondaryText = AccountStatusViewController.period(of: restriction)
            content.image = AppSymbol.alertTriangle.image(role: .mark)
            content.imageProperties.tintColor = Warning.glyphTint
        }
        return content
    }

    private func applySnapshot() {
        guard dataSource != nil else { return }
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        // The kit's timing (#1770): nothing for its delay, the bones,
        // "taking longer" past 10 s.
        let shown: ListSkeletonGate.Shown = phase == .loading ? loadingGate.loading() : .nothing
        let layout = Self.layout(phase: phase, appeal: appeal, effect: subject?.standing.detail, shown: shown)
        for (section, items) in layout {
            snapshot.appendSections([section])
            snapshot.appendItems(items, toSection: section)
        }
        snapshot.reloadSections(snapshot.sectionIdentifiers)

        guard phase != .loading else {
            isShowingSkeleton = shown == .bones
            return dataSource.apply(snapshot, animatingDifferences: false)
        }
        // The answer waits out the bones' minimum (#1770).
        loadingGate.landed { [weak self] in
            guard let self else { return }
            let wasShowingSkeleton = isShowingSkeleton
            isShowingSkeleton = false
            if wasShowingSkeleton {
                collectionView.crossfadeSkeleton { [dataSource, snapshot] in
                    dataSource?.apply(snapshot, animatingDifferences: false)
                }
            } else {
                dataSource.apply(snapshot, animatingDifferences: false)
            }
        }
    }

    /// The statement's loading on the kit's timing (#1770). Injectable so a
    /// test steps it.
    package var skeletonClock: LoadingClock = .system
    private lazy var loadingGate: ListSkeletonGate = {
        let gate = ListSkeletonGate(clock: skeletonClock)
        gate.onChange = { [weak self] in self?.applySnapshot() }
        return gate
    }()

    /// The screen's sections and rows for `phase`. While the statement loads
    /// the decision section carries bones in the detail rows' place — the
    /// usual Policy / Decided on / Decided by — rather than nothing at all.
    /// `shown` (#1770): what the gate lets the loading section show.
    ///
    /// `effect` (#3112): what the decision changes, said from the first frame
    /// for a post, whose label already told it.
    package static func layout(
        phase: Phase, appeal: FiledAppeal?, effect: String? = nil, shown: ListSkeletonGate.Shown = .bones
    ) -> [(Section, [Item])] {
        let head: [Item] = [.restriction] + (effect.map { [.text($0)] } ?? [])
        switch phase {
        case .loading:
            switch shown {
            case .bones: return [(.decision, head + [.skeleton(0), .skeleton(1), .skeleton(2)])]
            case .takingLonger: return [(.decision, head + [.takingLonger])]
            case .nothing: return [(.decision, head)]
            }
        case .failed:
            return [(.decision, head + [.retry])]
        case .unknown:
            return [(.decision, head + [.accountStatus])]
        case .loaded(let statement):
            var details: [Item] = head + [.detail(title: "Policy", value: statement.policy)]
            if let decidedAt = statement.decidedAt {
                details.append(.detail(title: "Decided on", value: TimeText.string(decidedAt, as: .date)))
            }
            details.append(.detail(title: "Decided by", value: Self.decidedBy(automated: statement.automated)))
            var layout: [(Section, [Item])] = [(.decision, details)]
            if !statement.facts.isEmpty {
                layout.append((.facts, [.text(statement.facts)]))
            }
            if !statement.legalGround.isEmpty {
                layout.append((.rule, [.text(statement.legalGround)]))
            }
            layout.append((.appeal, [appeal.map(Item.appealStatus) ?? Self.appealOffer(statement.appealWindow)]))
            return layout
        }
    }

    /// Appeal while the server takes one; otherwise why not, rather than a
    /// button it would refuse.
    private static func appealOffer(_ window: DecisionStatement.AppealWindow) -> Item {
        switch window {
        case .open: .appeal
        case .closed: .noAppeal("The time to appeal this decision has passed.")
        case .none: .noAppeal("This kind of decision can\u{2019}t be appealed.")
        }
    }

    /// A detail row with sample words, stacked like the real ones; only the
    /// bones' widths come from them.
    private static func detailPlaceholder(_ index: Int) -> UIListContentConfiguration {
        let samples = [("Policy", "Community guidelines"), ("Decided on", "4 Oct 2026"), ("Decided by", "A member of our safety team")]
        let sample = samples[index % samples.count]
        var content = UIListContentConfiguration.valueCell()
        content.text = sample.0
        content.secondaryText = sample.1
        content.prefersSideBySideTextAndSecondaryText = false
        return content
    }

    // MARK: - Appeal

    private func presentAppeal() {
        let composer = AppealComposerViewController(
            title: subject?.standing.label ?? restriction.title
        ) { [weak self] statement in
            guard let self, let decisionID else { throw AppealError.notFound }
            return try await reviewer.fileAppeal(decisionID: decisionID, statement: statement)
        }
        composer.onFiled = { [weak self] date in
            guard let self, let decisionID else { return }
            // Shown at once as filed; the server's own record follows.
            appeal = FiledAppeal(id: "", decisionID: decisionID, status: .pending, filedAt: date)
            applySnapshot()
            refreshAppeal()
        }
        let sheet = UINavigationController(rootViewController: composer)
        sheet.adoptSheet()
        present(sheet, animated: true)
    }
}

extension DecisionDetailViewController: UICollectionViewDelegate {
    package func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .appeal, .retry, .takingLonger, .accountStatus: true
        default: false
        }
    }

    package func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .appeal: presentAppeal()
        case .retry: load()
        case .accountStatus:
            guard let subject else { return }
            navigationController?.pushViewController(
                AccountStatusViewController(status: subject.status, reviewer: reviewer), animated: true
            )
        case .takingLonger:
            loadingGate.retry()
            load()
        default: break
        }
    }
}

/// The appeal itself: the holder says why the decision is wrong. The server
/// refuses an empty statement, so Send waits for some text.
package final class AppealComposerViewController: UIViewController, UITextViewDelegate {
    package static let maximumLength = 2_000

    package var onFiled: ((Date) -> Void)?

    private let intro: String
    private let file: @MainActor (String) async throws -> Date
    private let textView = UITextView()
    private let placeholder = UILabel()
    private var isSending = false

    /// `title`: what was decided, as the page before names it.
    package convenience init(title: String, file: @escaping @MainActor (String) async throws -> Date) {
        self.init(
            intro: "Tell us why you think \"\(title)\" was a mistake. Someone will review the decision again.",
            file: file
        )
    }

    /// `intro`: what is being appealed, and what happens next.
    package init(intro: String, file: @escaping @MainActor (String) async throws -> Date) {
        self.intro = intro
        self.file = file
        super.init(nibName: nil, bundle: nil)
        title = "Appeal"
        isModalInPresentation = true
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    package override func viewDidLoad() {
        super.viewDidLoad()
        // Presented in its own stack, which wants no large title; stated so
        // the Settings guard reads every screen here the same (#1906).
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Surface.sheet(Surface.page)
        // The owner's ✕ (#2958), an image item still called Cancel: the
        // system's `.cancel` draws the SF Symbol.
        navigationItem.leftBarButtonItem = BarItems.icon(
            id: "settings.decision.cancel", image: AppSymbol.closeMark.image(role: .control), label: "Cancel"
        ) { [weak self] in self?.closePresentation() }
        navigationItem.rightBarButtonItem = sendItem()

        let intro = UILabel()
        intro.text = self.intro
        intro.font = .appFont(forTextStyle: .subheadline)
        intro.adjustsFontForContentSizeCategory = true
        intro.textColor = .secondaryLabel
        intro.numberOfLines = 0

        textView.font = .appFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        // The appeal's box is a card (#1497).
        Surface.dressCard(textView)
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8)
        textView.delegate = self
        textView.accessibilityLabel = "Your appeal"

        placeholder.text = "Your reasons"
        placeholder.font = textView.font
        placeholder.adjustsFontForContentSizeCategory = true
        placeholder.textColor = PlaceholderInk.color(on: .page)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        placeholder.isAccessibilityElement = false
        textView.addSubview(placeholder)

        let stack = UIStackView(arrangedSubviews: [intro, textView])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let guide = view.layoutMarginsGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -16),
            placeholder.topAnchor.constraint(equalTo: textView.topAnchor, constant: 12),
            placeholder.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: 13),
        ])
        refresh()
    }

    package override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        textView.becomeFirstResponder()
    }

    /// Send, and the spinner that stands in for it while the statement is
    /// on its way: one identifier, so the bar morphs one into the other
    /// (#1679, R3).
    package static let sendItemID = "settings.decision.send"

    private func sendItem() -> UIBarButtonItem {
        BarItems.title(id: Self.sendItemID, title: "Send", prominent: true) { [weak self] in self?.send() }
    }

    package static func canSend(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && text.count <= maximumLength
    }

    private func refresh() {
        placeholder.isHidden = !textView.text.isEmpty
        ownTrailingBarItems.first?.isEnabled = Self.canSend(textView.text) && !isSending
    }

    package func textViewDidChange(_ textView: UITextView) {
        refresh()
    }

    package func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        let current = textView.text as NSString
        return current.replacingCharacters(in: range, with: text).count <= Self.maximumLength
    }

    @objc private func send() {
        guard Self.canSend(textView.text), !isSending else { return }
        isSending = true
        textView.isEditable = false
        let spinner = AppLoaderView(size: .medium)
        spinner.startAnimating()
        setOwnTrailingBarItems([BarItems.container(id: Self.sendItemID, view: spinner)], animated: view.window != nil)
        let statement = textView.text ?? ""
        Task { [weak self] in
            guard let self else { return }
            do {
                let filedAt = try await file(statement)
                Haptics.play(.success)
                onFiled?(filedAt)
                closePresentation()
            } catch {
                Haptics.play(.error)
                isSending = false
                textView.isEditable = true
                setOwnTrailingBarItems([sendItem()], animated: view.window != nil)
                refresh()
                let failure = Self.failure(error)
                let alert = UIAlertController(title: failure.title, message: failure.message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }

    package static func failure(_ error: Error) -> (title: String, message: String) {
        switch error as? AppealError {
        case .windowClosed:
            ("Too Late to Appeal", "The time to appeal this decision has passed.")
        case .notAppealable:
            ("This Decision Can't Be Appealed", "The law requires this kind of decision, so it can't be reviewed again.")
        case .emptyStatement:
            ("Say Why", "Write a few words about why the decision is wrong.")
        case .notFound:
            ("Decision Not Found", "This decision may have been lifted already.")
        default:
            ("Couldn't Send Your Appeal", "Check your connection and try again.")
        }
    }
}

// MARK: - How it is left (#1144)

extension DecisionDetailViewController: StackScreen {
    package var leaving: ScreenLeaving { .nativeBack }
}
