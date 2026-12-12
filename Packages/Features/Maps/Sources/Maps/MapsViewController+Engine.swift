import MediaCore
import UIKit

// The map's engine (#2612): Mapbox's, in every build since #2675.
extension MapsViewController {
    /// The Mapbox canvas. A build without the public token (CI, a checkout
    /// without `Config/Mapbox.local.xcconfig`) still builds it: Mapbox draws
    /// its empty canvas, and the console says so once.
    static func makeCanvas(
        imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)?,
        previewCatalog: AnimatedIconCatalog?,
        bundle: Bundle = .main
    ) -> any MapCanvas {
        if !MapFlags.hasPublicToken(bundle.object(forInfoDictionaryKey: "MBXAccessToken") as? String),
           !Self.saidTokenIsMissing {
            Self.saidTokenIsMissing = true
            print("[map] the build has no Mapbox public token (Config/Mapbox.local.xcconfig): the map is empty")
        }
        return MapboxCanvas(imagePipeline: imagePipeline, iconCatalog: iconCatalog, previewCatalog: previewCatalog)
    }

    /// Whether the missing token was said already: once per launch.
    @MainActor private static var saidTokenIsMissing = false

    /// The edge zoom's strips (#2668, `-map-edge-zoom`) end above the
    /// bottom chrome: the top of its highest row showing (the locate row,
    /// the row of people and places, #2703), in the map's view. Without the
    /// flag the strip (the tab exit's, VoiceOver's "Zoom") runs to the
    /// bottom safe area, as before #2842.
    func wireEdgeZoomChrome() {
        guard let mapbox = canvas as? MapboxCanvas, mapbox.edgeZoom?.hasGesture == true else { return }
        mapbox.edgeZoomBottomChrome = { [weak self] in
            guard let self, barsStack.window != nil else { return nil }
            return barsStack.arrangedSubviews
                .filter { !$0.isHidden && $0.alpha > 0.01 && $0.bounds.height > 0 }
                .map { $0.convert($0.bounds, to: mapView).minY }
                .min()
        }
    }

    /// The top three look inside the free map: the map less the chrome
    /// (`chromeInsets`), in the map's view (#2766).
    func wireTopThreeChrome() {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        mapbox.topThreeChrome = { [weak self] in self?.chromeInsets ?? .zero }
    }

    /// Mapbox's telemetry follows the viewer's analytics consent (#2614):
    /// off from the map view's creation (`MapboxTelemetry.prepare`), on once
    /// the consent is read and given.
    func applyAnalyticsConsent(_ consent: @escaping @Sendable () async -> Bool) {
        guard canvas is MapboxCanvas else { return }
        Task {
            let given = await consent()
            MapboxTelemetry.apply(consent: given)
        }
    }
}
