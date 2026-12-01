#if DEBUG
import UIKit

/// The Metal face, drawn once in UIKit (#2629): what the featured view wears
/// over its card while it stands as the face — the frames around a handover.
///
/// The card at the face's frame is a circle, but not the face: an emote's
/// card is its bare art where the face is the art on a disc, and an author's
/// or a name's look differs the same way, so the handover changed the look in
/// the frame the face hid (filmed). This is the face's own atlas picture
/// (`MapFacePicture`) in its disc, inside its rim (`MapFacesRenderer.rim`),
/// with its soft shadow: it fades out as the view starts to grow, and back in
/// as the fold lands.
@MainActor
final class MapFaceTwinView: UIImageView {
    /// How long it takes to fade.
    static let fade: TimeInterval = 0.12
    /// When a fold starts it back, so it is whole as the fold lands (the
    /// fold's 0.5 s motion, `MapboxCanvas.afterFold` at 0.6 s).
    static let foldDelay: TimeInterval = 0.36

    init(picture: CGImage, side: CGFloat, dark: Bool) {
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        isUserInteractionEnabled = false
        image = Self.render(picture, side: side, dark: dark)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 2
        layer.shadowOffset = CGSize(width: 0, height: 1.5)
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The face `side` wide: the rim's colour as a disc, the picture
    /// aspect-filled in the disc inside the rim (`MapFacesModel.rimWidth`).
    static func render(_ picture: CGImage, side: CGFloat, dark: Bool) -> UIImage {
        let rim = MapFacesRenderer.rim(dark: dark)
        let rimColor = UIColor(
            red: CGFloat(rim.x), green: CGFloat(rim.y), blue: CGFloat(rim.z), alpha: CGFloat(rim.w)
        )
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        return UIGraphicsImageRenderer(bounds: bounds).image { _ in
            rimColor.setFill()
            UIBezierPath(ovalIn: bounds).fill()
            let inner = bounds.insetBy(dx: CGFloat(MapFacesModel.rimWidth), dy: CGFloat(MapFacesModel.rimWidth))
            UIBezierPath(ovalIn: inner).addClip()
            let width = CGFloat(picture.width)
            let height = CGFloat(picture.height)
            let scale = max(inner.width / max(width, 1), inner.height / max(height, 1))
            let drawn = CGRect(
                x: inner.midX - width * scale / 2, y: inner.midY - height * scale / 2,
                width: width * scale, height: height * scale
            )
            UIImage(cgImage: picture).draw(in: drawn)
        }
    }
}
#endif
