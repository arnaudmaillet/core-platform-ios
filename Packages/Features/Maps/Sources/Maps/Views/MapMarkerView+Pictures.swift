import MediaCore
import MediaUI
import UIKit

// A marker's pictures, whole or a still (#3166, `MapWholePictures`).

extension MapMarkerView {
    /// Whether it shows a media post: a cover, a preview sheet.
    var isMedia: Bool { representedPin?.isText == false }

    /// Whether it keeps only a still of its cover, its face not drawn.
    var wearsStill: Bool {
        guard let still = keptStill else { return false }
        return card.imageView.image?.cgImage === still
    }

    /// Its cover, while it holds it whole.
    var wholeCover: CGImage? { wearsStill ? nil : card.imageView.image?.cgImage }

    /// Its face is not drawn: `still` stands for its cover, and its preview
    /// sheet goes. The picture is the same: nothing is told of a change.
    func keepStill(_ still: CGImage) {
        returningPost = nil
        keptStill = still
        swapPicture {
            card.setPreviewSheet(nil)
            card.coverSlot.showParked(UIImage(cgImage: still))
        }
    }

    /// Its face is drawn, or its card is about to fly: its pictures, whole
    /// again — in this pass when they are in memory, else as they land. The
    /// still stays until then.
    func wearWhole(previewCatalog: AnimatedIconCatalog?) {
        guard wearsStill, let pin = representedPin, returningPost != pin.postID else { return }
        returningPost = pin.postID
        guard pin.hasPreviewSheet, let sheetID = pin.previewSheetID, let previewCatalog else {
            return wearWholeCover(of: pin)
        }
        if let art = previewCatalog.cached(sheetID) { return wear(art, of: pin) }
        previewTask = Task { [weak self] in
            let art = try? await previewCatalog.art(for: sheetID)
            guard let self, returningPost == pin.postID else { return }
            // No sheet to be had: the wire's thumbnail, as at first.
            if let art { wear(art, of: pin) } else { wearWholeCover(of: pin) }
        }
    }

    private func wear(_ art: AnimatedIconArt, of pin: MapPin) {
        returningPost = nil
        swapPicture { card.setPreviewSheet((art, pin.iconPhase)) }
        onWholePicture?()
    }

    private func wearWholeCover(of pin: MapPin) {
        guard let url = pin.thumbnailURL else { return returningPost = nil }
        returningSlot.begin(nil)
        returningSlot.begin(pin.postID)
        returningSlot.load(url, using: imagePipeline) { [weak self] image, _ in
            guard let self, returningPost == pin.postID else { return }
            returningPost = nil
            swapPicture { card.coverSlot.showParked(image) }
            onWholePicture?()
        } failed: { [weak self] in
            self?.returningPost = nil
        }
    }
}

extension PinCardView {
    /// The still its marker keeps in place of its cover, while it does.
    var keptStill: CGImage? {
        guard let marker = superview as? MapMarkerView, marker.wearsStill else { return nil }
        return marker.keptStill
    }

    /// The cover it wears, unless its marker keeps only a still of it: what a
    /// full-screen picture may be made from.
    var wholeCover: UIImage? {
        keptStill == nil ? imageView.image : nil
    }
}
