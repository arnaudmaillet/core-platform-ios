import DesignSystem
import UIKit

/// The album before the library has answered: a grid of bones laid out
/// exactly where the tiles will be.
///
/// ⚠️ **IT REPLACES A SPINNER, AND THE REASON IS THE CHARTER'S P8.** A large
/// activity indicator centred in an empty sheet says "something is happening"
/// and nothing else; a grid of tiles says what is about to be here, and when
/// the photographs land they land INTO it — same gutter, same tile side, same
/// corner — so the swap moves nothing. The wait it stands in for is not
/// always ours (the system's permission sheet can be up in front of it), and
/// a shape the viewer recognises reads better through that sheet than a wheel.
///
/// Manual layout rather than a collection view: there is nothing to scroll,
/// nothing to select, and the bones are cheap. Enough rows are made to cover
/// the view's height and no more; a one-row sheet at rest shows one row, the
/// expanded sheet shows them all.
///
/// Two hosts: the picker, while the library has not yet said which albums it
/// has, and then each album's page until its own fetch lands
/// (`MediaAlbumPageView`, #831) — so swiping to an album never shows a blank
/// page first.
final class MediaAlbumSkeletonView: UIView {
    private var bones: [SkeletonBoneView] = []

    /// How many bones per row: the picker's level (#3163), so the photos land
    /// where the bones were.
    var level: MediaGridLevel {
        didSet { if level != oldValue { setNeedsLayout() } }
    }

    /// One per row, a photo wears its own shape and none is known yet: the bones
    /// are upright, as most photos taken with a phone are.
    private static let wholePhotoAspect: CGFloat = 3 / 4

    /// Room claimed above the first row on top of the safe area: the access
    /// notice's, which a page gives its grid as inset
    /// (`MediaAlbumPageView.setNoticeReserve`) — so the bones start where that
    /// grid's first row will.
    var topReserve: CGFloat = 0 {
        didSet { if topReserve != oldValue { setNeedsLayout() } }
    }

    init(level: MediaGridLevel = .initial) {
        self.level = level
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let gutter = MediaGridGeometry.gutter
        let columns = level.columns
        let displayScale = traitCollection.displayScale
        let side = MediaGridGeometry.tileSide(forWidth: bounds.width, level: level, displayScale: displayScale)
        let height = level.showsWholePhotos
            ? MediaGridGeometry.height(ofWidth: side, aspect: Self.wholePhotoAspect, displayScale: displayScale)
            : side
        guard side > 0, bounds.height > 0 else { return }
        // The bones start where the grid's first row starts: under the bar,
        // and under the notice when there is one.
        let top = safeAreaInsets.top + topReserve + gutter
        let rows = Int(((bounds.height - top) / (height + gutter)).rounded(.up))
        let needed = max(0, rows * columns)
        while bones.count < needed {
            let bone = SkeletonBoneView(rounding: .fixed(MediaPickerTileView.Metrics.corner))
            addSubview(bone)
            bones.append(bone)
        }
        while bones.count > needed {
            bones.removeLast().removeFromSuperview()
        }
        for (index, bone) in bones.enumerated() {
            let column = CGFloat(index % columns)
            let row = CGFloat(index / columns)
            bone.frame = CGRect(
                x: gutter + column * (side + gutter),
                y: top + row * (height + gutter),
                width: side, height: height
            )
        }
    }

    #if DEBUG
    /// How many bones stand in now — what a test reads.
    var debugBoneCount: Int { bones.count }
    #endif
}
