import CoreLocation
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

    /// "Show it after I leave" as the author left it; on until they say no.
    private var wantsToWait = true
    /// The draft this started from was waiting.
    private var keptWait = false
    /// The post went out once: its place is settled (`choiceToPublish`).
    private var isSettled = false
    private let row = PostPlaceRowView()
    private weak var host: UIViewController?
    private var naming: Task<Void, Never>?
    private var viewerObserver: ViewerEventSubscription?
    private var namedPoint: PostPlacePoint?
    /// The profile's ceilings were read: before that, no place is named.
    private var knowsRules = false
    /// The device is asked for its exact position: "Exact place" is the
    /// author's choice already, and its row says it is on its way.
    var isFindingExactPlace: Bool { exactSearch != nil }
    /// Which search is awaited: any other choice, or another place, drops it.
    private var exactSearch: UUID?

    init(subject: PostPlaceSubject, choice: PostPlaceChoice?, dependencies: Dependencies) {
        self.subject = subject
        self.dependencies = dependencies
        rules = dependencies.firstRules
        self.choice = choice ?? Self.freshChoice(dependencies)
        takeTheWait(of: self.choice)
        followThePost()
        settleTheWait()
        nameThePlace()
        dependencies.locator.onChange = { [weak self] in
            self?.followThePost()
            self?.settleTheWait()
            self?.refresh()
        }
        viewerObserver = dependencies.viewerEvents.onViewerChange { [weak self] in self?.reloadRules() }
        row.onTap = { [weak self] in self?.openSheet() }
        refresh()
        reloadRules()
    }

    var copy: PostPlaceCopy {
        var exact = choice
        exact.level = .precise
        return PostPlaceCopy(
            choice: choice, rules: rules, areas: dependencies.areas, area: area,
            exactCanWait: offersToWait(for: exact)
        )
    }

    var permission: LocationPermission { dependencies.locator.permission }

    // MARK: - PostPlaceChoosing

    func makeRow(over host: UIViewController) -> UIView {
        #if DEBUG
        if self.host == nil { runScript() }
        #endif
        self.host = host
        return row
    }

    /// The author's default, unless this server can't hold it.
    private static func freshChoice(_ dependencies: Dependencies) -> PostPlaceChoice {
        let level = dependencies.defaults.level
        return PostPlaceChoice(level: dependencies.firstRules.offered.contains(level) ? level : .standard)
    }

    func restore(_ choice: PostPlaceChoice?) {
        isSettled = false
        awaitsExactPlace = false
        exactSearch = nil
        let start = choice ?? Self.freshChoice(dependencies)
        takeTheWait(of: start)
        self.choice = start
        followThePost()
        settleTheWait()
    }

    func postDidChange() {
        followThePost()
        settleTheWait()
    }

    func choiceToPublish() -> PostPlaceChoice {
        isSettled = true
        // An exact place found now would make a retry another post.
        exactSearch = nil
        return choice
    }

    // MARK: - The place

    /// The place of an author who picked none: their pictures', else the one
    /// already given, else the device's now. A draft taken up elsewhere is
    /// still from where it was made.
    private func followThePost() {
        guard !isSettled, choice.place?.origin != .picked else { return }
        var next = choice
        next.place = subject.mediaPlace() ?? choice.place ?? dependencies.locator.place
        take(next)
    }

    func pick(_ place: PostPlace) {
        isSettled = false
        var next = choice
        next.place = place
        if awaitsExactPlace || isFindingExactPlace { next.level = .precise }
        exactSearch = nil
        awaitsExactPlace = false
        take(next)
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
            guard !isFindingExactPlace else { return }
            let search = UUID()
            exactSearch = search
            refresh()
            let found = await dependencies.locator.exactPlace()
            // The author chose something else meanwhile.
            guard exactSearch == search else { return }
            exactSearch = nil
            guard choice.place?.origin ?? .device == .device else { return refresh() }
            guard let exact = found else {
                awaitsExactPlace = true
                refresh()
                return
            }
            take(PostPlaceChoice(place: exact, level: .precise))
            refresh()
            return
        }
        exactSearch = nil
        var next = choice
        next.level = level
        take(next)
        dependencies.defaults.remember(level)
        refresh()
    }

    // MARK: - After I leave (#3104)

    /// Within this of the device, the post's place is where its author is:
    /// the device's own position is kilometres wide.
    static let hereMetres: CLLocationDistance = 5_000

    /// Whether the sheet offers "Show it after I leave": an exact place,
    /// where the author is now, on a server that can hold it back. A place
    /// picked elsewhere gives nothing away.
    var offersToWait: Bool { offersToWait(for: choice) }

    private func offersToWait(for choice: PostPlaceChoice) -> Bool {
        guard rules.serverKeepsLevels, rules.published(choice.level) == .precise,
              let place = choice.place else { return false }
        // Nothing says the author left since the draft was kept.
        guard let device = dependencies.locator.place else { return keptWait || place.origin == .device }
        let gap = CLLocation(latitude: place.latitude, longitude: place.longitude)
            .distance(from: CLLocation(latitude: device.latitude, longitude: device.longitude))
        return gap <= Self.hereMetres
    }

    func wait(_ isOn: Bool) {
        isSettled = false
        wantsToWait = isOn
        settleTheWait()
        refresh()
    }

    private func takeTheWait(of choice: PostPlaceChoice) {
        keptWait = choice.level == .precise && choice.waitsForDeparture
        wantsToWait = choice.level != .precise || choice.waitsForDeparture
    }

    /// On where it is offered, until the author switches it off; never after
    /// the post went out, or a retry would be another post.
    private func settleTheWait() { take(choice) }

    /// ⚠️ **ONE CHANGE, NEVER TWO.** `next` is told with its wait settled:
    /// told first without it, the sheet's row came in with its switch off,
    /// and was drawn again, on, in the middle of its own arrival.
    private func take(_ next: PostPlaceChoice) {
        var next = next
        if !isSettled { next.waitsForDeparture = offersToWait(for: next) && wantsToWait }
        choice = next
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
            self?.settleTheWait()
            self?.nameThePlace()
            self?.refresh()
        }
    }

    // MARK: - On screen

    private func refresh() {
        row.show(copy.value)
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
