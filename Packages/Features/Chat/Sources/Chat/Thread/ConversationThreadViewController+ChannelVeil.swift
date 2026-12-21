import DesignSystem
import UIKit

// A channel the viewer can't read (#3053): the card centred over placeholder
// messages in the history's place, only their content blurred — on request
// and never asked, a request waiting — or over nothing, saying why (banned,
// deleted, private). Let in with the thread open, the veil fades out in place and
// the history loads under it, as a first load does.

extension ConversationThreadViewController {
    /// The veil follows the group's card: shown for a card, lifted without
    /// one. Called with every standing (`applyReaderStanding`).
    func renderChannelVeil() {
        guard mode == .full else { return }
        guard let card = group?.channelCard else { return liftChannelVeil() }
        let veil = channelVeil ?? installChannelVeil()
        veil.show(card, pipeline: imagePipeline)
        veil.isHidden = false
        veil.alpha = 1
        placeChannelCard(in: veil)
        // The stream under it reads nothing: no rows for VoiceOver, no
        // bones, no "taking longer" over a history that is never asked for.
        collectionView.accessibilityElementsHidden = true
        statusView.isHidden = true
        skeletonGate.finish()
    }

    /// Above the bottom bar while it shows (the button the card leads to),
    /// above the home indicator otherwise — and always above the keyboard.
    private func placeChannelCard(in veil: ConversationChannelVeilView) {
        veil.barLimit?.isActive = false
        veil.barLimit = nil
        guard readerBarShown, let readerBar else { return }
        let limit = veil.cardArea.bottomAnchor.constraint(
            lessThanOrEqualTo: readerBar.topAnchor, constant: -ConversationChannelVeilView.Metrics.margin
        )
        limit.isActive = true
        veil.barLimit = limit
    }

    private func installChannelVeil() -> ConversationChannelVeilView {
        let veil = ConversationChannelVeilView()
        // Over the stream and its status, under the bars, the way back and
        // the bottom edge, which the composer's place keeps.
        view.insertSubview(veil, aboveSubview: collectionView)
        veil.translatesAutoresizingMaskIntoConstraints = false
        let margin = ConversationChannelVeilView.Metrics.margin
        // As low as the bars and the keyboard let it reach: the card is
        // centred between the top bar and whatever stands at the bottom.
        let reach = veil.cardArea.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        reach.priority = .defaultLow
        NSLayoutConstraint.activate([
            veil.topAnchor.constraint(equalTo: view.topAnchor),
            veil.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            veil.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            veil.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            veil.cardArea.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: margin),
            veil.cardArea.bottomAnchor.constraint(
                lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor, constant: -margin
            ),
            veil.cardArea.bottomAnchor.constraint(
                lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -margin
            ),
            reach,
        ])
        channelVeil = veil
        return veil
    }

    /// Let in (#3053): the veil fades out in place — at most 0.3 s, a plain
    /// cross-fade under Reduce Motion — and the stream under it is the
    /// thread's again. A card back mid-fade keeps the veil.
    private func liftChannelVeil() {
        guard let veil = channelVeil, !veil.isHidden else { return }
        collectionView.accessibilityElementsHidden = false
        let animated = view.window != nil && transitionCoordinator == nil
        veil.fadeOut(animated: animated) { [weak self, weak veil] in
            guard let veil, self?.group?.channelCard == nil else { return }
            veil.isHidden = true
        }
    }

    #if DEBUG
    /// The reader bar, once built. Tests.
    var debugReaderBar: ConversationReaderBar? { readerBar }
    /// The veil, nil while none shows. Tests.
    var debugChannelVeil: ConversationChannelVeilView? {
        guard let channelVeil, !channelVeil.isHidden, channelVeil.alpha > 0 else { return nil }
        return channelVeil
    }
    #endif
}
