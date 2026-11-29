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
}
