import CoreModels
import CoreNavigation
import DesignSystem
import MapsInterface
import UIKit

/// "View on map" beside each person result (#2713, the owner 2026-12-04):
/// the map on their posts, as a tap on them in the map's row.
///
/// ⚠️ ASKED BEFORE LEAVING (the owner's choice): a person with no post on the
/// map gets the row's message HERE, and the search stays — the trip to the
/// map would show nothing. The button spins while the answer is on its way
/// (the loading kit's grace and minimum, `LoaderGate`), and the route runs
/// once the spinner has had its minimum.
///
/// People only: `search.v1` indexes no place, so the place results the issue
/// names do not exist yet.
///
/// One for the search screen and the results it pushes: both list people,
/// and a spinner belongs to the person, whichever list shows them.
@MainActor
final class SearchMapAction {
    private let presence: any MapPresenceChecking
    private let router: any Router
    /// The person whose answer is on its way.
    private(set) var pending: ProfileID?
    /// The person whose button spins: `pending`, once the grace ran out.
    private(set) var spinning: ProfileID?
    private var check: Task<Void, Never>?
    private var observers: [(owner: () -> AnyObject?, handler: ([ProfileID]) -> Void)] = []
    private lazy var gate = LoaderGate(clock: clock) { [weak self] showing in
        self?.setSpinning(showing ? self?.pending : nil)
    }
    private let clock: LoadingClock

    init(presence: any MapPresenceChecking, router: any Router, clock: LoadingClock = .system) {
        self.presence = presence
        self.router = router
        self.clock = clock
    }

    /// The row's button for `person`; `source` shows the no-post message.
    func trailing(for person: ProfileID, from source: UIViewController) -> PersonRowTrailingAction {
        PersonRowTrailingAction(
            image: AppSymbol.home.image(), tint: .secondaryLabel, accessibilityLabel: "View on map",
            isBusy: spinning == person
        ) { [weak self, weak source] in
            guard let self, let source else { return }
            showOnMap(person, from: source)
        }
    }

    /// Tells `handler` the people whose button changed (the one that stopped
    /// spinning, the one that started), while `owner` lives: the lists
    /// reconfigure those rows.
    func observe(_ owner: AnyObject, _ handler: @escaping ([ProfileID]) -> Void) {
        observers.removeAll { $0.owner() == nil }
        observers.append(({ [weak owner] in owner }, handler))
    }

    /// Asks, then the map or the message. A second tap on the same person
    /// while it asks does nothing; a tap on another supersedes it. Returns
    /// the check, for tests to await.
    @discardableResult
    func showOnMap(_ person: ProfileID, from source: UIViewController) -> Task<Void, Never>? {
        guard pending != person else { return nil }
        check?.cancel()
        // The previous person's spinner goes at once, minimum or not.
        gate.cancel()
        pending = person
        gate.begin { [weak self] in self?.pending == person }
        let task = Task { [weak self, presence] in
            let hasPosts = await presence.hasPostsOnMap(person)
            guard let self, !Task.isCancelled, pending == person else { return }
            gate.end { [weak self, weak source] in
                guard let self, pending == person else { return }
                pending = nil
                setSpinning(nil)
                if hasPosts {
                    router.route(to: .personOnMap(person))
                } else if let source {
                    Feedback.info(MapPresenceMessage.noPosts, from: source, id: "search.noPostsOnMap")
                }
            }
        }
        check = task
        return task
    }

    private func setSpinning(_ person: ProfileID?) {
        guard spinning != person else { return }
        let previous = spinning
        spinning = person
        for observer in observers where observer.owner() != nil {
            observer.handler([previous, person].compactMap { $0 })
        }
    }
}
