import UIKit

/// The map's location arrow, for the bar the shell composes (#3162): right of
/// the bell, a guest's alone at the leading edge. Adopted by the view
/// controller `makeMapViewController()` returns.
@MainActor
public protocol MapLocateItemProviding: AnyObject {
    /// The arrow, one instance for the map's life: the map dresses it. Nil:
    /// this map never knows where the device is.
    var locateBarItem: UIBarButtonItem? { get }
}
