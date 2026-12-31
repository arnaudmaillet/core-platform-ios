import CoreGraphics
import MediaCore
import UIKit

// Who holds its pictures whole (#3166, `MapWholePictures`): the store follows
// the faces drawn, not the posts received.

extension MapboxMarkerStore {
    /// The faces drawn are `ids` now (`MapFacesScene.onFacesLaid`).
    func facesLaid(_ ids: Set<String>) {
        let change = pictures.laid(ids) { media($0)?.wholeCover != nil }
        change.reduced.forEach(reduce)
        change.wanted.forEach(bringBackPictures)
    }

    /// A whole picture landed on marker `id`, or came back to it.
    func wholePictureLanded(on id: String) {
        guard media(id)?.wholeCover != nil else { return }
        pictures.landed(id).forEach(reduce)
    }

    /// Marker `id` wears its pictures whole again: at once when they are in
    /// memory (a hero's card reads them in the same turn), else when they land.
    func bringBackPictures(_ id: String) {
        media(id)?.wearWhole(previewCatalog: previewCatalog)
    }

    /// `id`'s view, if it is a media post's.
    private func media(_ id: String) -> MapMarkerView? {
        guard let view = entry(id)?.builtView as? MapMarkerView, view.isMedia else { return nil }
        return view
    }

    /// Marker `id` keeps a small still of its cover, made off the main thread,
    /// and lets go of the rest — unless by then its face is drawn, it is a
    /// spare again, or it shows another picture.
    private func reduce(_ id: String) {
        guard let cover = media(id)?.wholeCover else { return }
        let whole = SendableImage(image: cover)
        Task { [weak self] in
            let still = await Task.detached(priority: .userInitiated) {
                MapMarkerStill.made(of: whole.image).map(SendableImage.init)
            }.value
            guard let self, let still, let view = media(id), view.wholeCover === whole.image,
                  !pictures.drawn.contains(id), !pictures.spares.contains(id) else { return }
            view.keepStill(still.image)
            layer.keepStill(still.image, of: id)
        }
    }
}
