import QuartzCore
import Transitions
import UIKit

/// A face whose twin is flying home (#3206): what stands round it — its place's
/// name, its halo — comes back over the landing, at rest as the twin lands.
///
/// ⚠️ IT USED TO WAIT FOR THE FACE. Both were tied to the face being shown again,
/// at the landing: the name was back 0.18 s after it and the halo 0.45 s, so a
/// close of 0.22 s went on moving for as long again on the map. The face itself
/// stays hidden under its twin until the landing, as before.
///
/// ⚠️ TIMED FROM THE TWIN'S START, never by the frames drawn: the map draws
/// nothing while a post covers it, and its first frame back may come late.
/// Pure.
struct MapFaceReturn: Equatable {
    let id: String
    let start: CFTimeInterval
    let duration: Double

    /// How far the landing has gone at `now`, 0…1, linear in time.
    func progress(at now: CFTimeInterval) -> Double {
        guard duration > 0 else { return 1 }
        return min(max((now - start) / duration, 0), 1)
    }

    /// The share of a name shown at `now`: `progress`, eased in and out.
    func share(at now: CFTimeInterval) -> Double {
        let progress = progress(at: now)
        return progress * progress * (3 - 2 * progress)
    }

    /// Cuts a disc out of `twin`, a card at rest, `centre` in its own points:
    /// out of its outline's mask if it wears one (`ZoomOutlineLayers`), of
    /// itself if not. The whole flying card, whose page window has a ground
    /// and a rim of its own under and over the twin's picture.
    @MainActor
    static func cut(_ twin: UIView, round centre: CGPoint, radius: CGFloat) {
        var card = twin
        var above = twin.superview
        while let view = above {
            if view is any ZoomFlightCard { card = view }
            above = view.superview
        }
        let centre = card.convert(centre, from: twin)
        let hole = CAShapeLayer()
        let path = CGMutablePath()
        path.addRect(card.bounds.insetBy(dx: -radius * 4, dy: -radius * 4))
        path.addEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
        hole.path = path
        hole.fillRule = .evenOdd
        (card.mask ?? card).layer.mask = hole
    }
}

extension MapFacesScene {
    /// `landing` is under way (nil: none, or abandoned).
    func setLanding(_ landing: MapFaceReturn?) {
        self.landing = landing
        setNeedsFrame()
    }

    /// One frame of it: over once the twin is down and its face shown.
    func stepLanding(at now: CFTimeInterval) {
        guard let landing, landing.progress(at: now) >= 1,
              model.records[landing.id]?.isConcealed != true else { return }
        self.landing = nil
    }

    /// Whether `id`'s twin is on its way home.
    func isLanding(_ id: String) -> Bool { landing?.id == id }
}
