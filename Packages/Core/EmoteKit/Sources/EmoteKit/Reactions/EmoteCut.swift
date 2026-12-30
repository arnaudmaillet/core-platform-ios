import MediaCore
import UIKit

/// The cut an emote leaves in the ones behind it (#3216): along its OWN
/// outline, `gap` wide, so the picture behind shows between the two. A round
/// cut, a group's faces' (`GroupAvatarLayout`), leaves holes beside a star or
/// a clap.
///
/// The outline is its poster frame's, the frame it rests on. While one plays,
/// once, it may pass its cut for a moment.
@MainActor
enum EmoteCut {
    private static let turns = 24

    /// What stays of an emote of `size` with `fronts` over it, each its poster
    /// frame (nil: not there yet, a disc) and its frame in the emote's space.
    /// Nil: nothing is over it.
    static func mask(size: CGSize, fronts: [(art: CGImage?, frame: CGRect)], gap: CGFloat, scale: CGFloat) -> CGImage? {
        let whole = CGRect(origin: .zero, size: size)
        let over = fronts.filter { $0.frame.insetBy(dx: -gap, dy: -gap).intersects(whole) }
        guard !over.isEmpty else { return nil }
        return renderer(size, scale).image { context in
            UIColor.black.setFill()
            context.fill(whole)
            for front in over {
                let frame = front.frame.insetBy(dx: -gap, dy: -gap)
                if let art = front.art {
                    outline(of: art, side: front.frame.width, gap: gap, scale: scale)
                        .draw(in: frame, blendMode: .destinationOut, alpha: 1)
                } else {
                    context.cgContext.setBlendMode(.destinationOut)
                    context.cgContext.fillEllipse(in: frame)
                    context.cgContext.setBlendMode(.normal)
                }
            }
        }.cgImage
    }

    /// `count` of one emote in a line, as the post will show them, whatever
    /// way it stands them: the picture a long press offers (#3216).
    static func line(of art: CGImage, count: Int, rightToLeft: Bool, scale: CGFloat) -> UIImage {
        let layout = ViewerReactionsLayout.repeats
        let frames = layout.frames(count: count, rightToLeft: rightToLeft)
        return renderer(layout.size(count: count), scale).image { _ in
            for (index, frame) in frames.enumerated() {
                let fronts = frames.dropFirst(index + 1).map {
                    (art: Optional(art), frame: $0.offsetBy(dx: -frame.minX, dy: -frame.minY))
                }
                let whole = UIImage(cgImage: art)
                let cut = mask(size: frame.size, fronts: fronts, gap: ViewerReactionsLayout.gap, scale: scale)
                renderer(frame.size, scale).image { _ in
                    let bounds = CGRect(origin: .zero, size: frame.size)
                    whole.draw(in: bounds)
                    cut.map { UIImage(cgImage: $0).draw(in: bounds, blendMode: .destinationIn, alpha: 1) }
                }.draw(in: frame)
            }
        }
    }

    /// `art` at `side`, its shape grown by `gap` all round: drawn round a
    /// circle of that radius.
    private static func outline(of art: CGImage, side: CGFloat, gap: CGFloat, scale: CGFloat) -> UIImage {
        let image = UIImage(cgImage: art)
        return renderer(CGSize(width: side + 2 * gap, height: side + 2 * gap), scale).image { _ in
            let square = CGRect(x: gap, y: gap, width: side, height: side)
            image.draw(in: square)
            for turn in 0..<turns {
                let angle = 2 * CGFloat.pi * CGFloat(turn) / CGFloat(turns)
                image.draw(in: square.offsetBy(dx: gap * cos(angle), dy: gap * sin(angle)))
            }
        }
    }

    private static func renderer(_ size: CGSize, _ scale: CGFloat) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1, scale)
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format)
    }
}

extension AnimatedIconArt {
    /// Frame `index` alone, as it is drawn; a mark that moves as a whole is its
    /// one image.
    func picture(ofFrame index: Int) -> CGImage? {
        switch self {
        case .decomposed(let still): return still.mark.cgImage
        case .sheet(let sheet):
            guard let image = sheet.sheet.cgImage, sheet.frameRects.indices.contains(index) else { return nil }
            let unit = sheet.frameRects[index]
            return image.cropping(to: CGRect(
                x: unit.minX * CGFloat(image.width), y: unit.minY * CGFloat(image.height),
                width: unit.width * CGFloat(image.width), height: unit.height * CGFloat(image.height)
            ))
        }
    }
}
