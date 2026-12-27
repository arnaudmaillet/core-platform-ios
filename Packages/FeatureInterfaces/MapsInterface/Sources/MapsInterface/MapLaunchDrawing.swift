import Foundation

/// The map as the app's first screen (#3196): the launch screen stays over
/// it until it is drawn. Adopted by the view controller
/// `MapsFeatureBuilding.makeMapViewController()` returns.
@MainActor
public protocol MapLaunchDrawing: AnyObject {
    /// `ready` runs once: when the map has drawn its first whole frame, at
    /// once if it has, or when its screen leaves for another. No limit here:
    /// `LaunchCurtain` holds its own.
    func whenMapIsDrawn(_ ready: @escaping @MainActor () -> Void)
}
