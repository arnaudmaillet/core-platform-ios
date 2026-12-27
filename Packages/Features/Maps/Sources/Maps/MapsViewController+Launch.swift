import MapsInterface
import UIKit

extension MapsViewController: MapLaunchDrawing {
    /// ⚠️ OFF THE WINDOW, THE MAP DRAWS NOTHING: a launch that opened on
    /// another tab or another screen does not wait for it.
    func whenMapIsDrawn(_ ready: @escaping @MainActor () -> Void) {
        guard viewIfLoaded?.window != nil else { return ready() }
        launchArrival.whenReady(ready)
    }
}
