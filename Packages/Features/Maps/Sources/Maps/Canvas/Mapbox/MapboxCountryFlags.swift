#if DEBUG
import CoreLocation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

/// The empty countries' round flags on a live Mapbox map (#2613): who wears
/// one (`CountryFlagRules`, the rule MapKit's `CountryLayer` follows), their
/// pictures and their features (`MapboxCountryFlagSpec`).
///
/// ## A disc's picture is MapKit's disc
/// One `CountryFlagAnnotationView`, used as a plain view off screen, is
/// dressed for each country in turn and drawn to a bitmap
/// (`MapboxMarkerStore.render`) — the round flag, its hairline, the locked
/// veil and lock, the pin's shadow — so the two engines' discs are twins by
/// construction, as the markers' bitmaps are their MapKit views'.
///
/// ## Only the discs worn, a few per frame
/// - **Only the flags needed are drawn**: the countries that wear a disc now,
///   each in the one variant it wears (open or locked) — not 237 × 2. A lock
///   change draws the other variant and drops the first.
/// - **Decoded off the main thread first** (`FlagPalette.warm`, as MapKit's
///   layer does): the main thread only dresses the view and draws it.
/// - **A few per frame, busiest first** (`MapMarkerRedrawQueue`): the world
///   zoom asks for over a hundred discs at once, and drawing them in one turn is
///   a stall the viewer sees. A disc joins the source once its picture is in,
///   so Mapbox never draws a feature without one.
/// - `-maps-flag-log` prints what it cost on the main thread.
@MainActor
final class MapboxCountryFlags {
    /// Discs drawn per frame at most. Measured on the simulator (Debug,
    /// 2026-11-30): 130 discs at the Europe framing cost 397 ms on the main
    /// thread, ≈ 3 ms each with the pin's shadow, and 6 per frame made a
    /// 34 ms frame; 3 keeps a frame near 10 ms, the markers' own budget.
    static let perFrame = MapMarkerRedrawQueue.defaultBudget

    private weak var map: MapboxMap?
    private let atlas: CountryAtlas
    private var rules: CountryFlagRules?
    private var countries: [CountryAtlas.Country] = []
    private var countriesWithMarkers: Set<String> = []
    /// The disc each country should wear now.
    private var wanted: [String: CountryFlagChoice] = [:]
    /// The disc each country's feature carries now.
    private var drawn: [String: CountryFlagChoice] = [:]
    /// The picture each country has in the style now, by image id.
    private var images: [String: String] = [:]
    private var queue = MapMarkerRedrawQueue(budget: perFrame)
    private var ticker: CADisplayLink?
    private var isWarm = false
    private(set) var isInstalled = false
    /// Every queued disc is drawn: what VoiceOver reads changed.
    var onSettled: (() -> Void)?
    private var isDark = false
    /// The disc the pictures are drawn from.
    private lazy var model = CountryFlagAnnotationView(annotation: nil, reuseIdentifier: nil)
    private var cost = DrawCost()

    init(map: MapboxMap, atlas: CountryAtlas) {
        self.map = map
        self.atlas = atlas
    }

    /// The disc `code`'s feature carries — what a tap on it means.
    func choice(for code: String) -> CountryFlagChoice? { drawn[code] }

    // MARK: - Set-up

    /// The atlas is decoded: every flag is warmed off the main thread, and
    /// the discs follow once they are.
    func atlasReady(_ countries: [CountryAtlas.Country], access: (any CountryAccess)?) {
        self.countries = countries
        rules = CountryFlagRules(countries: countries)
        cost.start = CACurrentMediaTime()
        let codes = countries.map(\.code)
        Task { [weak self] in
            await Task.detached(priority: .utility) { FlagPalette.warm(codes) }.value
            guard let self else { return }
            isWarm = true
            refresh(access: access)
        }
    }

    /// The style loaded (again): the source and the layer go in at
    /// `position`, and every disc is drawn again into them.
    func install(at position: LayerPosition?, dark: Bool, access: (any CountryAccess)?) throws {
        guard let map else { return }
        isDark = dark
        if !map.sourceExists(withId: MapboxCountryFlagSpec.sourceID) {
            try map.addSource(MapboxCountryFlagSpec.source())
            try map.addLayer(MapboxCountryFlagSpec.layer(), layerPosition: position)
            // A new style: nothing of the old one's features or pictures.
            drawn.removeAll()
            images.removeAll()
        }
        isInstalled = true
        refresh(access: access)
    }

    /// Light or dark: every disc's hairline (and an emoji's ground) changes,
    /// so every picture is drawn again under its own id.
    func setDark(_ dark: Bool) {
        guard dark != isDark else { return }
        isDark = dark
        images.removeAll()
        for code in drawn.keys.sorted(by: rankOrder) { queue.enqueue(code) }
        startTicking()
    }

    // MARK: - Who wears a disc

    /// The countries a post marker stands for: no disc for those.
    func setCountriesWithMarkers(_ codes: Set<String>, access: (any CountryAccess)?) {
        guard codes != countriesWithMarkers else { return }
        countriesWithMarkers = codes
        refresh(access: access)
    }

    /// Asks every country again — after an unlock, or a marker change.
    func refresh(access: (any CountryAccess)?) {
        guard let rules, isWarm, isInstalled else { return }
        var next: [String: CountryFlagChoice] = [:]
        for country in countries {
            next[country.code] = rules.flag(for: country, access: access, countriesWithMarkers: countriesWithMarkers)
        }
        wanted = next
        let gone = drawn.keys.filter { wanted[$0] == nil }
        remove(gone)
        let changed = wanted.filter { drawn[$0.key] != $0.value }.map(\.key)
        for code in changed.sorted(by: rankOrder) { queue.enqueue(code) }
        startTicking()
    }

    private func rankOrder(_ lhs: String, _ rhs: String) -> Bool {
        (wanted[lhs] ?? drawn[lhs])?.rank ?? .max < (wanted[rhs] ?? drawn[rhs])?.rank ?? .max
    }

    private func remove(_ codes: [String]) {
        guard !codes.isEmpty, let map else { return }
        map.removeGeoJSONSourceFeatures(forSourceId: MapboxCountryFlagSpec.sourceID, featureIds: codes)
        for code in codes {
            drawn[code] = nil
            queue.remove(code)
            if let image = images.removeValue(forKey: code) { try? map.removeImage(withId: image) }
        }
    }

    // MARK: - Drawing, a few per frame

    private func startTicking() {
        guard ticker == nil, !queue.isEmpty else { return }
        let link = CADisplayLink(target: MapboxFlagTicker(self), selector: #selector(MapboxFlagTicker.tick(_:)))
        link.add(to: .main, forMode: .common)
        ticker = link
    }

    fileprivate func step() {
        let started = CACurrentMediaTime()
        var added: [Feature] = []
        var updated: [Feature] = []
        for code in queue.nextBatch() {
            guard let feature = draw(code) else { continue }
            if drawn[code] == nil { added.append(feature) } else { updated.append(feature) }
            drawn[code] = wanted[code]
        }
        if !added.isEmpty {
            map?.addGeoJSONSourceFeatures(forSourceId: MapboxCountryFlagSpec.sourceID, features: added)
        }
        if !updated.isEmpty {
            map?.updateGeoJSONSourceFeatures(forSourceId: MapboxCountryFlagSpec.sourceID, features: updated)
        }
        cost.note(seconds: CACurrentMediaTime() - started, discs: added.count + updated.count)
        guard queue.isEmpty else { return }
        ticker?.invalidate()
        ticker = nil
        cost.report(shown: drawn.count, images: images.count)
        onSettled?()
    }

    /// `code`'s feature, its picture added first if it has none in its
    /// current variant; nil when it wears no disc any more.
    private func draw(_ code: String) -> Feature? {
        guard let map, let choice = wanted[code], let country = atlas.country(code: code) else { return nil }
        let imageID = MapboxCountryFlagSpec.imageID(code: code, isLocked: choice.isLocked)
        if images[code] != imageID {
            do {
                try map.addImage(picture(of: country, choice: choice), id: imageID)
            } catch {
                print("[mapbox] flag picture not taken: \(error)")
                return nil
            }
            if let old = images[code], old != imageID { try? map.removeImage(withId: old) }
            images[code] = imageID
            cost.pictures += 1
        }
        return MapboxCountryFlagSpec.feature(
            code: code, coordinate: country.label, choice: choice,
            populationRank: rules?.populationRanks[code] ?? 0
        )
    }

    /// MapKit's disc for `country`, drawn.
    private func picture(of country: CountryAtlas.Country, choice: CountryFlagChoice) -> UIImage {
        model.overrideUserInterfaceStyle = isDark ? .dark : .light
        model.annotation = CountryFlagAnnotation(country: country, isLocked: choice.isLocked, rank: choice.rank)
        model.updateTraitsIfNeeded()
        return MapboxMarkerStore.render(model.discBody, pad: MapboxCountryFlagSpec.imagePad)
    }
}

/// What drawing the discs cost the main thread, for `-maps-flag-log`.
private struct DrawCost {
    var start: CFTimeInterval = 0
    var mainSeconds: CFTimeInterval = 0
    var longestFrame: CFTimeInterval = 0
    var frames = 0
    var discs = 0
    var pictures = 0

    mutating func note(seconds: CFTimeInterval, discs: Int) {
        mainSeconds += seconds
        longestFrame = max(longestFrame, seconds)
        frames += 1
        self.discs += discs
    }

    mutating func report(shown: Int, images: Int) {
        guard LaunchArgument.mapsFlagLog.isPassed(), frames > 0 else { return }
        print(String(
            format: "[flags] mapbox: %d discs (%d pictures drawn) in %d frames, %.1f ms on main "
                + "(longest frame %.2f ms), %.0f ms after the atlas; %d shown, %d images in the style",
            discs, pictures, frames, mainSeconds * 1000, longestFrame * 1000,
            (CACurrentMediaTime() - start) * 1000, shown, images
        ))
        self = DrawCost(start: start)
    }
}

/// The flags' frame loop, holding them weakly (a display link retains its
/// target).
private final class MapboxFlagTicker: NSObject {
    weak var flags: MapboxCountryFlags?
    init(_ flags: MapboxCountryFlags) { self.flags = flags }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let flags else { return link.invalidate() }
        flags.step()
    }
}
#endif
