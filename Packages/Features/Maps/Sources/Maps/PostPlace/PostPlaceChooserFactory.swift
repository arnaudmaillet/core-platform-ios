import CoreModels
import CoreStorage
import MapsInterface
import MediaCore
import UIKit

/// The "On the map" choice (#3102), vended by the map: it owns the preview's
/// engine, the borders, the names and the device's position.
@MainActor
public final class PostPlaceChooserFactory: PostPlaceChooserBuilding {
    public struct Dependencies {
        public var repository: any GeoDiscoveryProviding
        /// What the map runs over its pins (`MapsFeatureBuilder.dressPins`).
        public var dressPins: ([MapPin]) -> [MapPin]
        public var imagePipeline: ImagePipeline
        public var iconCatalog: any AnimatedIconProviding
        public var previewCatalog: AnimatedIconCatalog
        public var locator: any CurrentCountryLocating
        public var areas: PostPlaceAreas
        public var defaults: PostPlaceDefaultStore
        /// The posting profile's ceilings and what the server holds; nil when
        /// they can't be read now.
        public var rules: @MainActor () async -> PostPlaceRules?
        /// The same with the profile's own settings left out: what is known
        /// without asking.
        public var firstRules: @MainActor () -> PostPlaceRules
        /// Mapbox's telemetry follows it, the preview's map included.
        public var analyticsConsent: @Sendable () async -> Bool
        /// Another profile, other ceilings: the row follows a switch.
        public var viewerEvents: ViewerEvents
        public var makeLocationSharing: @MainActor () -> UIViewController

        public init(
            repository: any GeoDiscoveryProviding,
            dressPins: @escaping ([MapPin]) -> [MapPin],
            imagePipeline: ImagePipeline,
            iconCatalog: any AnimatedIconProviding,
            previewCatalog: AnimatedIconCatalog,
            locator: any CurrentCountryLocating,
            areas: PostPlaceAreas,
            defaults: PostPlaceDefaultStore,
            rules: @escaping @MainActor () async -> PostPlaceRules?,
            firstRules: @escaping @MainActor () -> PostPlaceRules,
            analyticsConsent: @escaping @Sendable () async -> Bool,
            viewerEvents: ViewerEvents,
            makeLocationSharing: @escaping @MainActor () -> UIViewController
        ) {
            self.viewerEvents = viewerEvents
            self.repository = repository
            self.dressPins = dressPins
            self.imagePipeline = imagePipeline
            self.iconCatalog = iconCatalog
            self.previewCatalog = previewCatalog
            self.locator = locator
            self.areas = areas
            self.defaults = defaults
            self.rules = rules
            self.firstRules = firstRules
            self.analyticsConsent = analyticsConsent
            self.makeLocationSharing = makeLocationSharing
        }
    }

    private let dependencies: Dependencies
    /// One for the app: its answers are kept for the session.
    private let namer = MapboxAreaNamer(token: MapboxAreaNamer.bundleToken())

    public init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    public var devicePlace: PostPlace? {
        DevicePostPlaces.place(of: dependencies.locator)
    }

    public func makeChooser(
        for subject: PostPlaceSubject, startingAt choice: PostPlaceChoice?
    ) -> any PostPlaceChoosing {
        PostPlaceChooser(subject: subject, choice: choice, dependencies: .init(
            rules: dependencies.rules, firstRules: dependencies.firstRules(), areas: dependencies.areas,
            locator: DevicePostPlaces(locator: dependencies.locator), namer: namer, defaults: dependencies.defaults,
            preview: previewSource, viewerEvents: dependencies.viewerEvents,
            makeLocationSharing: dependencies.makeLocationSharing,
            openAppSettings: {
                guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                UIApplication.shared.open(url)
            }
        ))
    }

    private var previewSource: PostPlacePreviewSource {
        let given = dependencies
        return PostPlacePreviewSource(
            makeCanvas: {
                let canvas = MapsViewController.makeCanvas(
                    imagePipeline: given.imagePipeline, iconCatalog: given.iconCatalog,
                    previewCatalog: given.previewCatalog
                )
                // ⚠️ A NEW MAP VIEW SWITCHES THE TELEMETRY OFF until the consent
                // is read (`MapboxTelemetry.prepare`): read it again.
                Task { MapboxTelemetry.apply(consent: await given.analyticsConsent()) }
                return canvas
            },
            hasTiles: MapFlags.hasPublicToken(Bundle.main.object(forInfoDictionaryKey: "MBXAccessToken") as? String),
            pins: { viewport in
                let answer = try? await given.repository.queryTile(viewport)
                return given.dressPins(answer?.pins ?? [])
            },
            imagePipeline: given.imagePipeline
        )
    }
}
