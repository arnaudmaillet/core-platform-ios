import DesignSystem
import UIKit

// The sheet's actions: the system share, a send to someone, a screen's own
// chips, Copy Link — and a post's selection and Send (#2719).
extension ShareSheetViewController {
    // MARK: - Actions

    /// Dismisses first, then asks the presenter to open the system sheet.
    ///
    /// Presenting it from here would stack a second sheet on this one — iOS
    /// pushes the underlying card back and shrinks it, so the viewer watches
    /// the QR they just opened slide away behind the thing they asked for.
    /// The card image is rendered BEFORE dismissing: after it, this controller
    /// is on its way out and its trait collection (which supplies the render
    /// scale) is no longer meaningful.
    func handOffToSystemShare() {
        let image = ShareCardImage.render(
            ShareQRCardView(imagePipeline: imagePipeline).configured(with: card),
            width: 320,
            scale: traitCollection.displayScale
        )
        let card = card
        closeSheet { [onSystemShare] in
            onSystemShare?(card, image)
        }
    }

    /// Same handoff shape as the system share: the thread is pushed onto the
    /// stack this sheet is covering, so the sheet has to be gone first.
    func send(to target: ShareTarget) {
        let card = card
        closeSheet { [onSendToTarget] in
            onSendToTarget?(target, card)
        }
    }

    /// A screen's extra action: run in place, or once the sheet is gone when
    /// it leaves (`dismissesSheet`).
    func perform(_ action: ShareSheetAction) {
        // Under way, its chip is a stop button (#3111).
        if let progress = action.progress, progress.isRunning { return progress.stop() }
        guard action.dismissesSheet else { return action.handler() }
        closeSheet { action.handler() }
    }

    func copyLink() {
        UIPasteboard.general.url = card.url
        UIPasteboard.general.string = card.url.absoluteString
        // Stays put: copying is done, and the sheet is still useful (the QR is
        // right there). Only the actions that LEAVE dismiss first.
        Feedback.success("Link copied", symbol: "core.link", from: self)
    }

    // MARK: - A post's selection (#2719)

    /// A face or a result tapped: a post's sheet selects or deselects it;
    /// any other sends to that one person at once.
    func tapped(_ target: ShareTarget) {
        guard configuration.sendsSelection != nil else { return send(to: target) }
        let selecting = !selectedTargets.contains(target)
        if selecting { selectedTargets.append(target) } else { selectedTargets.removeAll { $0 == target } }
        // Someone found only by search joins the row, at its head, so the
        // selection is all in view on the way back.
        if selecting, !suggestedTargets.contains(target) { targetsView.render(rowTargets) }
        targetsView.setSelected(selecting, for: target, animated: true)
        reconfigureResult(target)
        sendSection.setCount(selectedTargets.count)
        let shows = !selectedTargets.isEmpty && !isSearching
        guard sendSection.isHidden == shows else { return }
        if !shows { sendSection.endEditing() }
        resizeSheet { self.sendSection.isHidden = !shows }
    }

    /// The row: the people picked from search first, then the suggestions.
    var rowTargets: [ShareTarget] {
        selectedTargets.filter { !suggestedTargets.contains($0) } + suggestedTargets
    }

    func makeSendSection() -> ShareSendSection {
        let section = ShareSendSection(margin: Self.margin)
        section.onSend = { [weak self] note in self?.sendSelection(note: note) }
        // A line more or less of note: the sheet follows its content.
        section.onHeightChange = { [weak self] in self?.resizeSheet {} }
        section.onEditingChange = { [weak self] editing in self?.setComposing(editing) }
        return section
    }

    /// The note being written: the card and the actions step aside, so the
    /// row, the note and Send sit above the keyboard — as search clears the
    /// sheet for its field. They come back with the keyboard's leaving.
    ///
    /// They fade as they go: only hidden, a section draws over its
    /// neighbours while the column's animated resize closes it up.
    private func setComposing(_ composing: Bool) {
        let aside = nonSearchSections.filter { $0 !== targetsView }
        // Search took the keyboard: it hides them itself, and must find them
        // opaque when it brings them back.
        guard !isSearching else { return aside.forEach { $0.alpha = 1 } }
        keyboardTap.setArmed(composing)
        guard aside.contains(where: { $0.isHidden != composing }) else { return }
        resizeSheet {
            for section in aside {
                section.isHidden = composing
                section.alpha = composing ? 0 : 1
            }
        }
    }

    /// Send: the sheet goes at once, and the people and the note go to the
    /// screen, which sends in the background and says how it went.
    private func sendSelection(note: String?) {
        guard let sendsSelection = configuration.sendsSelection, !selectedTargets.isEmpty else { return }
        let targets = selectedTargets
        // Closing: the card stays aside as the keyboard leaves.
        sendSection.onEditingChange = nil
        closeSheet { sendsSelection(targets, note) }
    }

    /// Re-measures the content-sized detent around `changes`, animated with
    /// the sheet — never from `viewDidLayoutSubviews` (see
    /// `fittedContentHeight`).
    private func resizeSheet(_ changes: @escaping () -> Void) {
        guard let sheet = sheetPresentationController, view.window != nil else { return changes() }
        sheet.animateOnPace {
            changes()
            self.view.layoutIfNeeded()
            sheet.invalidateDetents()
        }
    }

    private func reconfigureResult(_ target: ShareTarget) {
        var snapshot = resultsSource.snapshot()
        guard snapshot.indexOfItem(target) != nil else { return }
        snapshot.reconfigureItems([target])
        resultsSource.apply(snapshot, animatingDifferences: false)
    }

    #if DEBUG
    /// Taps `target` as the row or a result would. Tests.
    public func qaTap(_ target: ShareTarget) { tapped(target) }
    /// Who is selected, in order. Tests.
    public var qaSelectedTargets: [ShareTarget] { selectedTargets }
    /// The faces wearing a check. Tests.
    public var qaCheckedTargets: [ShareTarget] { targetsView.debugCheckedTargets }
    /// Whether the note and Send stand in the sheet. Tests.
    public var qaShowsSendSection: Bool { !sendSection.isHidden }
    /// The Send button's words. Tests.
    public var qaSendTitle: String? { sendSection.debugSendTitle }
    /// Whether the results list shows `target`. Tests.
    public func qaHasResult(_ target: ShareTarget) -> Bool { resultsSource.snapshot().indexOfItem(target) != nil }
    /// The row's people and groups, in order. QA.
    public var qaRowTargets: [ShareTarget] { rowTargets }
    /// Focuses the note and types `note` in it. QA.
    public func qaTypeNote(_ note: String) { sendSection.debugType(note, focusing: true) }
    /// Types a note, then taps Send. Tests.
    public func qaSend(note: String?) {
        if let note { sendSection.debugType(note) }
        sendSection.debugTapSend()
    }
    #endif
}
