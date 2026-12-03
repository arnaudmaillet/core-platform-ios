import MediaCore
import UIKit

// MARK: - Corner badge

/// The small disc in a marker's bottom-right corner — inside a square card,
/// half over the edge of a disc like an app icon's badge (`center`): a lock.
///
/// Opaque, with its own small shadow on an explicit path — legible over any
/// face and any map, and cheap under a field of animating markers.
final class MapMarkerBadgeView: UIView {
    /// The disc's diameter.
    nonisolated static let side: CGFloat = 20
    private static let rimWidth: CGFloat = 1.5

    private let disc = UIView()
    private let imageView = UIImageView()
    private(set) var badge: MapMarkerDress.Badge?

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: frame.minX, y: frame.minY, width: Self.side, height: Self.side))
        isUserInteractionEnabled = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.28
        layer.shadowRadius = 1.5
        layer.shadowOffset = CGSize(width: 0, height: 0.5)
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
        disc.frame = bounds
        disc.layer.cornerRadius = Self.side / 2
        disc.layer.cornerCurve = .circular
        disc.layer.borderWidth = Self.rimWidth
        disc.clipsToBounds = true
        addSubview(disc)
        imageView.contentMode = .scaleAspectFit
        disc.addSubview(imageView)
        applyRim()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.applyRim()
        }
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The rim takes the map's own ground, so the badge reads as cut out of
    /// whatever the marker shows rather than stuck on top of it.
    private func applyRim() {
        disc.layer.borderColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
    }

    #if DEBUG
    var debugImage: UIImage? { imageView.image }
    var debugImageFrame: CGRect { imageView.frame }
    #endif

    /// The disc the lock's white glyph sits on.
    private static let glyphGround = UIColor(white: 0.16, alpha: 1)

    func setBadge(_ badge: MapMarkerDress.Badge?) {
        guard badge != self.badge else { return }
        self.badge = badge
        isHidden = badge == nil
        switch badge {
        case .lock:
            disc.backgroundColor = Self.glyphGround
            imageView.image = UIImage(
                systemName: "lock.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)
            )
            imageView.tintColor = .white
            imageView.contentMode = .center
            imageView.frame = bounds
        case nil:
            imageView.image = nil
            imageView.contentMode = .scaleAspectFit
        }
    }

    /// Where the badge's centre sits for a card of `size` and corner `radius`:
    /// ON the corner's arc, at 45°, overlapping the edge like an app icon's
    /// badge.
    ///
    /// ```
    ///   ╭────╮
    ///  │      │
    ///   ╰────(●)   on the arc, at 45°
    /// ```
    ///
    /// Every card with a shape: a disc (a text marker, an empty country) and,
    /// since 2026-10-04, a media marker's rounded tile — whose matched corner
    /// (`PinCardView.cornerRadius`) meets the tile exactly on that diagonal,
    /// so the badge straddles the tile's own outline at the same depth as a
    /// disc's. It sat INSIDE the corner of the old rounded square; the user
    /// asked for it level with the round markers'. An icon's badge hugs its
    /// mark instead (`PinCardView.iconBadgeCenter`).
    nonisolated static func center(in size: CGSize, cornerRadius radius: CGFloat) -> CGPoint {
        // The 45° point of the arc, measured in from the bounding corner. A
        // square corner (an icon) would put the badge's centre on the very
        // corner of a mark that rarely reaches it, so it comes in a little.
        let inset = max(3, radius * (1 - 1 / 2.squareRoot()))
        return CGPoint(x: size.width - inset, y: size.height - inset)
    }
}

// MARK: - Icon mark bounds

/// Where an icon's MARK sits in its square: the opaque bounds of its first
/// frame, in unit coordinates — what an emote's badge hugs
/// (`PinCardView.positionBadge`).
///
/// ⚠️ AN ICON'S SQUARE IS NOT ITS MARK. The baked cells carry the art with a
/// margin of their own — Morocco's pastel petal covers 44% of its cell's
/// side — so a badge seated by the square sat a quarter of the marker away
/// from anything drawn, and read as a second marker.
///
/// Read once per picture (a 136 px alpha scan, well under a millisecond) and
/// remembered for as long as the catalogue keeps that picture.
@MainActor
enum MapIconMarkBounds {
    /// The whole square — an art whose mark could not be read.
    static let full = CGRect(x: 0, y: 0, width: 1, height: 1)

    private static let cache = NSMapTable<UIImage, NSValue>(keyOptions: .weakMemory, valueOptions: .strongMemory)

    static func unitBounds(of art: AnimatedIconArt) -> CGRect {
        let key: UIImage
        switch art {
        case .decomposed(let still): key = still.mark
        case .sheet(let sheet): key = sheet.sheet
        }
        if let cached = cache.object(forKey: key) { return cached.cgRectValue }
        let bounds = art.firstFrame().flatMap(opaqueUnitBounds) ?? full
        cache.setObject(NSValue(cgRect: bounds), forKey: key)
        return bounds
    }

    /// The rectangle of pixels more than faintly drawn, over the image's
    /// size; nil when nothing is.
    private static func opaqueUnitBounds(of image: UIImage) -> CGRect? {
        guard let cgImage = image.cgImage else { return nil }
        let (width, height) = (cgImage.width, cgImage.height)
        guard width > 0, height > 0 else { return nil }
        var alpha = [UInt8](repeating: 0, count: width * height)
        let drawn = alpha.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            ) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where alpha[y * width + x] > 40 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        // The buffer's rows run top-down, as the image's do.
        return CGRect(
            x: CGFloat(minX) / CGFloat(width), y: CGFloat(minY) / CGFloat(height),
            width: CGFloat(maxX - minX + 1) / CGFloat(width),
            height: CGFloat(maxY - minY + 1) / CGFloat(height)
        )
    }
}
