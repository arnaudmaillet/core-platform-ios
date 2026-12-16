import UIKit

// The map teaches by playing it (#2940), the screen's part: any touch on it —
// the map, the row, the bars over it — stops the ghost thumb at once and
// holds its idle clock till the lift; the heard face's own conditions (on
// top, uncovered, the app active) say when it may come; the map's glass
// title line carries its Reduce Motion caption.

extension MapsViewController {
    /// The teacher's wiring, once (`configureMapView`).
    func installTeaching() {
        guard let teacher = (canvas as? MapboxCanvas)?.teacher else { return }
        teacher.mayShow = { [weak self] in self?.heardFaceMayPlay ?? false }
        teacher.showCaption = { [weak self] words, showing in
            self?.mvp.mapSeamTitle?.show(words, for: showing, announces: false)
        }
        teacher.hideCaption = { [weak self] in self?.mvp.mapSeamTitle?.clear() }
        view.addGestureRecognizer(MapTouchWatchRecognizer(
            onDown: { [weak teacher] in teacher?.touchDown() }, onUp: { [weak teacher] in teacher?.touchUp() }
        ))
    }

    func teachingAppeared() {
        (canvas as? MapboxCanvas)?.teacher.appeared()
    }

    func teachingDisappeared() {
        (canvas as? MapboxCanvas)?.teacher.disappeared()
    }
}
