import CoreModels
import CoreStorage
import MapsInterface
import UIKit

/// One post's place on the map (#3102), from the row to the publish.
///
/// - **The place** is the author's pick, else where the post's pictures say,
///   else the device's. The last two are followed until the post goes out.
/// - **The level** starts at the author's last one, never Exact place.
/// - **What is shown is what is sent:** the row reads the same rules the
///   publish applies (`PostPlaceRules`).
@MainActor
final class PostPlaceChooser: PostPlaceChoosing {
    /// What a chooser reads of the app.
    struct Dependencies {
        /// The ceilings of the profile posting, and what the server holds.
        /// Nil when they can't be read now.
        var rules: @MainActor () async -> PostPlaceRules?
        /// The ceilings known without asking: shown until `rules` answers.
        var firstRules: PostPlaceRules
        var areas: PostPlaceAreas
        var locator: any PostPlaceLocating
        var namer: any MapAreaNaming
        var defaults: PostPlaceDefaultStore
        var preview: PostPlacePreviewSource
        var viewerEvents: ViewerEvents
        /// Settings → Location Sharing, where the ceilings are the author's
        /// to change.
        var makeLocationSharing: @MainActor () -> UIViewController
        var openAppSettings: @MainActor () -> Void
    }

    let subject: PostPlaceSubject
    let dependencies: Dependencies
    private(set) var choice: PostPlaceChoice {
        didSet {
            guard choice != oldValue else { return }
            nameThePlace()
            refresh()
            onChange?(choice)
        }
    }
    private(set) var rules: PostPlaceRules
    /// The names around the place, once the map's provider gave them.
    private(set) var area: MapArea?
    /// "Exact place" was asked for and the device couldn't give one: the
    /// author sets it on the map or by its name.
    private(set) var awaitsExactPlace = false
    var onChange: ((PostPlaceChoice) -> Void)?
    /// The sheet, while it is up: told of every change.
    var onRefresh: (() -> Void)?

    /// The post went out once: its place is settled (`choiceToPublish`).
    private var isSettled = false
    private let row = PostPlaceRowView()
    private let compactRow = PostPlaceCompactRow()
    private weak var host: UIViewController?
    private var naming: Task<Void, Never>?
    private var viewerObserver: ViewerEventSubscription?
    private var namedPoint: PostPlacePoint?
    /// The profile's ceilings were read: before that, no place is named.
    private var knowsRules = false
    /// The device is asked for its exact position.
    private(set) var isFindingExactPlace = false

    init(subject: PostPlaceSubject, choice: PostPlaceChoice?, dependencies: Dependencies) {
        self.subject = subject
        self.dependencies = dependencies
        rules = dependencies.firstRules
        self.choice = choice ?? Self.freshChoice(dependencies)
        followThePost()
        nameThePlace()
        dependencies.locator.onChange = { [weak self] in
            self?.followThePost()
            self?.refresh()
        }
        viewerObserver = dependencies.viewerEvents.onViewerChange { [weak self] in self?.reloadRules() }
        row.onTap = { [weak self] in self?.openSheet() }
        compactRow.onTap = { [weak self] in self?.openSheet() }
        refresh()
        reloadRules()
    }

    var copy: PostPlaceCopy {
        PostPlaceCopy(choice: choice, rules: rules, areas: dependencies.areas, area: area)
    }

    var permission: LocationPermission { dependencies.locator.permission }

    // MARK: - PostPlaceChoosing

    func makeRow(over host: UIViewController) -> UIView {
        stand(over: host)
        return row
    }

    func makeCompactRow(over host: UIViewController) -> UIView {
        stand(over: host)
        return compactRow
    }

    private func stand(over host: UIViewController) {
        #if DEBUG
        if self.host == nil { runScript() }
        #endif
        self.host = host
    }

    /// The author's default, unless this server can't hold it.
    private static func freshChoice(_ dependencies: Dependencies) -> PostPlaceChoice {
        let level = dependencies.defaults.level
        return PostPlaceChoice(level: dependencies.firstRules.offered.contains(level) ? level : .standard)
    }

    func restore(_ choice: PostPlaceChoice?) {
        isSettled = false
        awaitsExactPlace = false
        self.choice = choice ?? Self.freshChoice(dependencies)
        followThePost()
    }

    func postDidChange() { followThePost() }

    func choiceToPublish() -> PostPlaceChoice {
        isSettled = true
        return choice
    }

    // MARK: - The place

    /// The place of an author who picked none: their pictures', else the one
    /// already given, else the device's now. A draft taken up elsewhere is
    /// still from where it was made.
    private func followThePost() {
        guard !isSettled, choice.place?.origin != .picked else { return }
        choice.place = subject.mediaPlace() ?? choice.place ?? dependencies.locator.place
    }

    func pick(_ place: PostPlace) {
        isSettled = false
        var next = choice
        next.place = place
        if awaitsExactPlace { next.level = .precise }
        awaitsExactPlace = false
        choice = next
        refresh()
    }

    /// The point touched on the preview.
    func pick(latitude: Double, longitude: Double) {
        pick(PostPlace(latitude: latitude, longitude: longitude))
    }

    // MARK: - The level

    func choose(_ level: PostPlacePrecision) async {
        guard rules.cap(on: level) == nil else { return }
        // Another choice is another post.
        isSettled = false
        awaitsExactPlace = false
        // The device's position is kilometres wide: never an exact place.
        if level == .precise, choice.place?.origin ?? .device == .device {
            let before = choice
            isFindingExactPlace = true
            refresh()
            let found = await dependencies.locator.exactPlace()
            isFindingExactPlace = false
            // The author chose something else meanwhile.
            guard choice.level == before.level, choice.place?.origin ?? .device == .device else { return refresh() }
            guard let exact = found else {
                awaitsExactPlace = true
                refresh()
                return
            }
            choice = PostPlaceChoice(place: exact, level: .precise)
            return
        }
        choice.level = level
        dependencies.defaults.remember(level)
        refresh()
    }

    // MARK: - The names

    /// ⚠️ **ASKED FOR THE POINT THE LEVEL SENDS, AND FOR NO FINER ONE.** The
    /// provider is told the neighbourhood's centre, never the exact place, and
    /// nothing at all while the author stays at City, Country or off the map,
    /// or before their profile's ceilings are known.
    private func nameThePlace() {
        let level = rules.published(choice.level)
        guard knowsRules, level == .precise || level == .neighbourhood, let place = choice.place,
              let point = dependencies.areas.point(
                  latitude: place.latitude, longitude: place.longitude, at: .neighbourhood
              ), point != namedPoint else { return }
        namedPoint = point
        area = nil
        naming?.cancel()
        naming = Task { [weak self, namer = dependencies.namer] in
            let found = await namer.area(at: .init(latitude: point.latitude, longitude: point.longitude))
            guard let self, !Task.isCancelled, namedPoint == point else { return }
            area = found
            refresh()
        }
    }

    // MARK: - The rules

    /// Read again whenever the sheet comes up: Settings may have changed.
    func reloadRules() {
        Task { [weak self] in
            guard var read = await self?.dependencies.rules() else { return }
            #if DEBUG
            read = Self.scripted(read)
            #endif
            self?.rules = read
            self?.knowsRules = true
            self?.nameThePlace()
            self?.refresh()
        }
    }

    // MARK: - On screen

    private func refresh() {
        row.show(copy.value)
        compactRow.show(copy.value, isOnTheMap: copy.isOnTheMap)
        onRefresh?()
    }

    func openSheet() {
        guard let host, host.presentedViewController == nil else { return }
        reloadRules()
        let sheet = PostPlaceSheetViewController(
            chooser: self, explains: dependencies.defaults.takeExplanationIfDue()
        )
        host.present(sheet.wrappedInSheet(), animated: true)
        // ⚠️ HERE, IN CONTEXT, AND NOWHERE ELSE: the author opened the row,
        // and no place is known.
        if choice.place == nil { dependencies.locator.requestPermission() }
    }

    #if DEBUG
    var debugRowValue: String? { row.value }
    #endif
}
