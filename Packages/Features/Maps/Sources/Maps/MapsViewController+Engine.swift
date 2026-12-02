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

    /// The edge zoom's strips (#2668, `-map-edge-zoom`) end above the
    /// bottom chrome: the top of its highest row showing (the locate row,
    /// the refinements, the filter pills), in the map's view.
    func wireEdgeZoomChrome() {
        #if DEBUG
        guard let mapbox = canvas as? MapboxCanvas, mapbox.edgeZoom != nil else { return }
        mapbox.edgeZoomBottomChrome = { [weak self] in
            guard let self, barsStack.window != nil else { return nil }
            return barsStack.arrangedSubviews
                .filter { !$0.isHidden && $0.alpha > 0.01 && $0.bounds.height > 0 }
                .map { $0.convert($0.bounds, to: mapView).minY }
                .min()
        }
        #endif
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
