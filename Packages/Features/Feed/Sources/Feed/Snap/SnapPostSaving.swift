import CoreModels
import CoreNavigation
import PostSurfaces
import ShareSheet
import UIKit

/// "Save to Photos" in a post's share sheet (#3111): one chip, or two on a
/// collection, for the page in front. The rule is every surface's
/// (`PostSaveOffer`), and the save itself the app's (`PostMediaSaves`, read from
/// the screen's traits); this only shows it on the chips.
@MainActor
enum SnapPostSaving {
    /// The chips for `model`, whose page `page` is in front; none where its
    /// author keeps it from being saved, or where nobody saves.
    static func actions(for model: FeedItemDisplayModel, page: Int, on screen: UIViewController) -> [ShareSheetAction] {
        guard let saves = screen.traitCollection.postMediaSaves else { return [] }
        return PostSaveOffer.rows(allowed: model.allowsSaving, pages: model.mediaPages, page: page).map { offer in
            let progress = ShareActionProgress()
            // The sheet was closed on a save that went on: its chip says so.
            if let run = saves.run(of: offer.choice, for: model.id) { follow(run, on: progress) }
            return ShareSheetAction(
                title: offer.title, symbol: PostSaveOffer.symbol, dismissesSheet: false, progress: progress
            ) { [weak screen] in
                guard let screen else { return }
                // The gate is found up the screen's chain; its sheet stands over this one.
                MemberGates.perform(.save, from: screen) {
                    follow(saves.save(offer.choice, of: model.id, from: screen, progress: .onControl), on: progress)
                }
            }
        }
    }

    private static func follow(_ run: PostSaveRun, on progress: ShareActionProgress) {
        func show(_ state: PostSaveRun.State) {
            switch state {
            case .running(let fraction): progress.state = .running(fraction)
            case .saved: progress.state = .done
            case .ended: progress.state = .idle
            }
        }
        progress.onStop = { [weak run] in run?.cancel() }
        run.onChange = show
        show(run.state)
    }
}
