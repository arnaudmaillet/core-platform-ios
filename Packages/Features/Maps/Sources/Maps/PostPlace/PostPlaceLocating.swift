import CoreLocation
import CoreModels
import UIKit

/// Where the device is, for a post being placed (#3102).
@MainActor
protocol PostPlaceLocating: AnyObject {
    var permission: LocationPermission { get }
    /// Its last known position, answered at once; approximate unless the
    /// person allowed the exact one.
    var place: PostPlace? { get }
    /// Told when the permission or the first position lands.
    var onChange: (() -> Void)? { get set }
    /// The system's question, the first time only.
    func requestPermission()
    /// The exact position, for "Exact place": asks for it when the app only
    /// has the approximate one. Nil when refused or not found.
    func exactPlace() async -> PostPlace?
}

/// `PostPlaceLocating` over the map's own locator.
///
/// ⚠️ **THE APP IS GIVEN AN APPROXIMATE POSITION** (`Info.plist`'s
/// `NSLocationDefaultAccuracyReduced`), kilometres wide: enough for a
/// neighbourhood, wrong for "Exact place". Full accuracy is asked for there
/// alone, and iOS takes it back when the app closes.
@MainActor
final class DevicePostPlaces: PostPlaceLocating {
    /// The key of `NSLocationTemporaryUsageDescriptionDictionary`'s text.
    static let exactPurpose = "ExactPostPlace"

    var onChange: (() -> Void)?
    private let locator: any CurrentCountryLocating
    private let tokens = NotificationTokens()
    /// The exact position found last, kept in memory only, for as long as the
    /// author can hardly have walked away from it.
    private var lastExact: (place: PostPlace, date: Date)?
    private static let exactStaysTrue: TimeInterval = 60

    init(locator: any CurrentCountryLocating) {
        self.locator = locator
        tokens.replace(with: [Notification.Name.currentCountryDidChange, .currentPlaceIsKnown].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onChange?() }
            }
        })
    }

    var permission: LocationPermission { locator.permission }

    var place: PostPlace? { Self.place(of: locator) }

    static func place(of locator: any CurrentCountryLocating) -> PostPlace? {
        locator.currentPlace.map { PostPlace(latitude: $0.latitude, longitude: $0.longitude, origin: .device) }
    }

    func requestPermission() {
        guard permission == .notAsked else { return }
        locator.requestPermission()
    }

    /// Another level chosen, then this one again: answered at once.
    func exactPlace() async -> PostPlace? {
        if let lastExact, Date.now.timeIntervalSince(lastExact.date) < Self.exactStaysTrue { return lastExact.place }
        guard let found = await ExactPositionFinder().find(purpose: Self.exactPurpose) else { return nil }
        let place = PostPlace(latitude: found.latitude, longitude: found.longitude, origin: .device)
        lastExact = (place, .now)
        return place
    }
}

/// Which of the positions the device gives is taken for "Exact place" (#3104).
///
/// ⚠️ **NEVER `requestLocation()`.** It answers once, with a position as
/// precise as was asked, or after about ten seconds: the owner's recording of
/// 2026-12-24, indoors. The device's positions are followed instead, and the
/// first good one is taken.
struct ExactPositionRule {
    /// Good at once: the right building.
    static let good: CLLocationAccuracy = 35
    /// Good enough once `patience` has run out: the right street.
    static let fair: CLLocationAccuracy = 100
    static let patience: TimeInterval = 2.5
    /// Nothing fair by then: the author sets the place on the map.
    static let giveUp: TimeInterval = 10
    /// A position the device already had.
    static let oldest: TimeInterval = 30

    private(set) var best: CLLocation?

    /// The position to take now, `elapsed` seconds after it was asked for;
    /// nil to go on waiting.
    mutating func take(_ location: CLLocation?, elapsed: TimeInterval, now: Date = .now) -> CLLocation? {
        if let location, location.horizontalAccuracy >= 0,
           now.timeIntervalSince(location.timestamp) <= Self.oldest,
           location.horizontalAccuracy <= best?.horizontalAccuracy ?? .infinity {
            best = location
        }
        guard let best else { return nil }
        let enough = elapsed < Self.patience ? Self.good : Self.fair
        return best.horizontalAccuracy <= enough ? best : nil
    }
}

/// One exact position, asked for once.
@MainActor
private final class ExactPositionFinder: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocationCoordinate2D?, Never>?
    private var rule = ExactPositionRule()
    private var start = Date.now

    func find(purpose: String) async -> CLLocationCoordinate2D? {
        if manager.accuracyAuthorization == .reducedAccuracy {
            await withCheckedContinuation { (asked: CheckedContinuation<Void, Never>) in
                manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: purpose) { @Sendable _ in
                    asked.resume()
                }
            }
        }
        guard manager.accuracyAuthorization == .fullAccuracy else { return nil }
        start = .now
        if let known = rule.take(manager.location, elapsed: 0) { return known.coordinate }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        let clock = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ExactPositionRule.patience))
            guard !Task.isCancelled else { return }
            self?.look(at: nil)
            try? await Task.sleep(for: .seconds(ExactPositionRule.giveUp - ExactPositionRule.patience))
            guard !Task.isCancelled else { return }
            self?.answer(nil)
        }
        defer { clock.cancel() }
        return await withCheckedContinuation { continuation in
            waiting = continuation
            manager.startUpdatingLocation()
        }
    }

    private func look(at location: CLLocation?) {
        guard waiting != nil else { return }
        if let taken = rule.take(location, elapsed: Date.now.timeIntervalSince(start)) { answer(taken.coordinate) }
    }

    private func answer(_ coordinate: CLLocationCoordinate2D?) {
        guard let waiting else { return }
        self.waiting = nil
        manager.stopUpdatingLocation()
        waiting.resume(returning: coordinate)
    }

    // Core Location calls back on the thread that made the manager: main.

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { look(at: locations.last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // "Not known yet" is not an answer: the device goes on looking.
        guard (error as? CLError)?.code != .locationUnknown else { return }
        MainActor.assumeIsolated { answer(nil) }
    }
}
