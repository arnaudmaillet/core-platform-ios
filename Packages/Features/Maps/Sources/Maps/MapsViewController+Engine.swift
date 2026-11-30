import MediaCore
import UIKit

// Which engine draws the map (#2612): the one place the flag picks it.
extension MapsViewController {
    /// The canvas for `engine`: MapKit's, or — DEBUG, `-map-engine-mapbox`
    /// with a token in the build — Mapbox's. Release has no Mapbox adapter.
    static func makeCanvas(
        engine: MapEngine,
        imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)?,
        previewCatalog: AnimatedIconCatalog?
    ) -> any MapCanvas {
        #if DEBUG
        if engine == .mapbox {
            return MapboxCanvas(imagePipeline: imagePipeline, iconCatalog: iconCatalog, previewCatalog: previewCatalog)
        }
        #endif
        return MapKitCanvas(imagePipeline: imagePipeline, iconCatalog: iconCatalog, previewCatalog: previewCatalog)
    }

    /// Mapbox's telemetry follows the viewer's analytics consent (#2614):
    /// off from the map view's creation (`MapboxTelemetry.prepare`), on once
    /// the consent is read and given. MapKit sends nothing of ours: the
    /// consent is not even read.
    func applyAnalyticsConsent(_ consent: @escaping @Sendable () async -> Bool) {
        #if DEBUG
        guard canvas is MapboxCanvas else { return }
        Task {
            let given = await consent()
            MapboxTelemetry.apply(consent: given)
        }
        #endif
    }
}
