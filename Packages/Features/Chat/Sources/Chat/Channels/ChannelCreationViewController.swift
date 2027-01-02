import CoreModels
import DesignSystem
import Transitions
import UIKit

/// The new channel's screen (#2215): what a channel is, in two lines
/// (#2230), where its photo will go (its initials, no picker yet —
/// `ChannelCreationViewModel`), its name, its description, and who may join —
/// Public or On request, each said in a line. "Create" is in the bar, and the
/// channel opens once it exists (#3270).
///
/// Opened from the "+" menu and the inbox search (#2230): with the
/// Channels tab gone, nothing around it says what a channel is any more,
/// so its header does — the words the empty tab said.
final class ChannelCreationViewController: UIViewController {
    private let viewModel: ChannelCreationViewModel

    /// Cancel: the host closes the full screen. Nil — pushed in the "New
    /// message" sheet (#2411) — and the chevron goes back instead. Set
    /// before it loads.
    var onCancel: (() -> Void)?

    /// What a channel is (#2230), over everything else.
    private let introLabel = UILabel()
    private let disc = MonogramAvatarView(diameter: GroupNameViewController.discDiameter)
    private let nameField = FormField(.init(
        name: "Channel name", placeholder: "Channel name", keyboard: .init(returnKey: .next), ground: .cardOnPlainPage
    ))
    /// It grows with its words, as the owner chose on the mockup (#3185).
    private let descriptionField = FormField(.init(
        kind: .lines(), name: "Description", placeholder: "Description (optional)", ground: .cardOnPlainPage
    ))
    private let visibilityControl = UISegmentedControl()
    private let visibilityNote = UILabel()
    private let errorLabel = UILabel()
    private lazy var createItem = CreateBarItem(
        id: "channelCreation.create", on: self, inputs: [nameField, descriptionField, visibilityControl],
        grey: { [weak self] in self?.setInputsGreyed($0) },
        onTap: { [weak self] in self?.create() }
    )

    init(viewModel: ChannelCreationViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
        title = "New Channel"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Full screen it is a page; pushed in "New message", it lies on that sheet.
        view.backgroundColor = onCancel == nil ? Surface.sheet(.systemBackground) : Surface.plainPage
        if onCancel != nil {
            // The owner's ✕ (#2956): the system's `.cancel` draws the SF Symbol.
            navigationItem.leftBarButtonItem = BarItems.icon(
                id: "channelCreation.cancel", image: AppSymbol.closeMark.image(role: .control), label: "Cancel"
            ) { [weak self] in self?.cancelTapped() }
        }
        introLabel.text = ChannelCopy.whatItIs
        introLabel.font = .appFont(forTextStyle: .subheadline)
        introLabel.textColor = .secondaryLabel
        introLabel.numberOfLines = 0
        introLabel.textAlignment = .center
        introLabel.adjustsFontForContentSizeCategory = true
        disc.setMonogram(MonogramAvatarView.monogram(name: "Channel", handle: ""))
        disc.accessibilityLabel = "Channel photo"

        nameField.onChange = { [weak self] _ in self?.nameChanged() }
        nameField.onReturn = { [weak self] in self?.descriptionField.focus() }
        descriptionField.onChange = { [weak self] in self?.viewModel.descriptionChanged($0) }

        for (index, choice) in ChannelCopy.choosableVisibilities.enumerated() {
            visibilityControl.insertSegment(withTitle: ChannelCopy.visibilityTitle(choice), at: index, animated: false)
        }
        visibilityControl.selectedSegmentIndex = ChannelCopy.choosableVisibilities.firstIndex(of: viewModel.visibility) ?? 0
        visibilityControl.accessibilityLabel = "Who can join"
        visibilityControl.addAction(UIAction { [weak self] _ in self?.visibilityChanged() }, for: .valueChanged)
        visibilityNote.font = .appFont(forTextStyle: .footnote)
        visibilityNote.textColor = .secondaryLabel
        visibilityNote.numberOfLines = 0
        visibilityNote.textAlignment = .center
        visibilityNote.adjustsFontForContentSizeCategory = true

        errorLabel.font = .appFont(forTextStyle: .footnote)
        errorLabel.textColor = .systemRed
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center
        errorLabel.isHidden = true

        let stack = UIStackView(arrangedSubviews: [
            introLabel, disc, nameField, descriptionField, visibilityControl, visibilityNote, errorLabel,
        ])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Spacing.lg
        stack.setCustomSpacing(Spacing.md, after: nameField)
        stack.setCustomSpacing(Spacing.sm, after: visibilityControl)
        let scroll = FormScrollView()
        scroll.install(on: view)
        stack.constrain(in: scroll) { _ in
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Spacing.xl)
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Spacing.xl)
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: Spacing.lg)
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -Spacing.lg)
            introLabel.widthAnchor.constraint(equalTo: stack.widthAnchor)
            nameField.widthAnchor.constraint(equalTo: stack.widthAnchor)
            descriptionField.widthAnchor.constraint(equalTo: stack.widthAnchor)
            visibilityControl.widthAnchor.constraint(equalTo: stack.widthAnchor)
            visibilityNote.widthAnchor.constraint(equalTo: stack.widthAnchor)
        }

        viewModel.onPhaseChange = { [weak self] phase in self?.render(phase) }
        viewModel.onCanCreateChange = { [weak self] can in self?.createItem.isEnabled = can }
        createItem.isEnabled = viewModel.canCreate
        renderVisibility()
        render(viewModel.phase)
    }

    /// Once: coming back from a pull let go, UIKit gives the keyboard back to
    /// the field that had it.
    private var hasAppeared = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasAppeared else { return }
        hasAppeared = true
        nameField.focus()
    }

    /// ✕: straight out when nothing is written, and while the channel is being
    /// made: leaving does not call that off, so nothing would be lost.
    private func cancelTapped() {
        guard viewModel.phase != .creating, viewModel.holdsSomething else { return leave() }
        let alert = UIAlertController(title: "Discard this channel?", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Keep Editing", style: .cancel))
        alert.addAction(UIAlertAction(title: "Discard", style: .destructive) { [weak self] _ in self?.leave() })
        present(alert, animated: true)
    }

    private func leave() { onCancel?() }

    private func nameChanged() {
        let text = nameField.text
        viewModel.nameChanged(text)
        let shown = text.trimmingCharacters(in: .whitespaces).isEmpty ? "Channel" : text
        disc.setMonogram(MonogramAvatarView.monogram(name: shown, handle: ""))
    }

    private func visibilityChanged() {
        let index = visibilityControl.selectedSegmentIndex
        guard ChannelCopy.choosableVisibilities.indices.contains(index) else { return }
        viewModel.visibilityChanged(ChannelCopy.choosableVisibilities[index])
        renderVisibility()
    }

    private func renderVisibility() {
        visibilityNote.text = ChannelCopy.visibilityExplanation(viewModel.visibility)
    }

    private func create() {
        view.endEditing(true)
        viewModel.create()
    }

    private func render(_ phase: ChannelCreationViewModel.Phase) {
        errorLabel.isHidden = true
        if phase == .creating { return createItem.start() }
        createItem.stop { [weak self] in
            guard let self, case .failed(let message) = phase else { return }
            errorLabel.text = message
            errorLabel.isHidden = false
        }
    }

    private func setInputsGreyed(_ greyed: Bool) {
        nameField.isEnabled = !greyed
        descriptionField.isEnabled = !greyed
        visibilityControl.isEnabled = !greyed
    }
}

// MARK: - How it is left (#1144)

extension ChannelCreationViewController: StackScreen {
    /// Full screen (#3270): its ✕ alone. Pushed in the
    /// "New message" sheet (#2411, no Cancel): the chevron back to it.
    var leaving: ScreenLeaving { onCancel == nil ? .nativeBack : .controlsOnly }
}

/// Pulled down from its top (#3279), full screen: its ✕'s question.
extension ChannelCreationViewController: PagePullClosing {
    var pagePull: PagePull {
        viewModel.phase == .creating || onCancel == nil ? .stays : viewModel.holdsSomething ? .asks : .closes
    }

    func askBeforeClosing() { cancelTapped() }
}
