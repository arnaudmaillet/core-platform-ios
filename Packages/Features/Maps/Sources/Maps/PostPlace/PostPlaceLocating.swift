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
    private var finder: ExactPositionFinder?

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

    func exactPlace() async -> PostPlace? {
        let finder = ExactPositionFinder()
        self.finder = finder
        defer { self.finder = nil }
        guard let found = await finder.find(purpose: Self.exactPurpose) else { return nil }
        return PostPlace(latitude: found.latitude, longitude: found.longitude, origin: .device)
    }
}

/// One exact position, asked for once.
@MainActor
private final class ExactPositionFinder: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocationCoordinate2D?, Never>?

    func find(purpose: String) async -> CLLocationCoordinate2D? {
        if manager.accuracyAuthorization == .reducedAccuracy {
            await withCheckedContinuation { (asked: CheckedContinuation<Void, Never>) in
                manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: purpose) { @Sendable _ in
                    asked.resume()
                }
            }
        }
        guard manager.accuracyAuthorization == .fullAccuracy else { return nil }
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        return await withCheckedContinuation { continuation in
            waiting = continuation
            manager.requestLocation()
        }
    }

    private func answer(_ coordinate: CLLocationCoordinate2D?) {
        waiting?.resume(returning: coordinate)
        waiting = nil
    }

    // Core Location calls back on the thread that made the manager: main.

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let found = locations.last?.coordinate
        MainActor.assumeIsolated { answer(found) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated { answer(nil) }
    }
}
