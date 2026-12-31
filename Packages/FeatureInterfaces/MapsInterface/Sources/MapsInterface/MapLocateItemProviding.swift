import UIKit

/// The map's location button, for the bar the shell composes (#3162): right of
/// the bell, a guest's alone at the leading edge. Adopted by the view
/// controller `makeMapViewController()` returns.
@MainActor
public protocol MapLocateItemProviding: AnyObject {
    /// The button, one instance for the map's life: the map dresses it. Nil
    /// once location is allowed (#3241: the second tap on Home goes there), or
    /// when this map never knows where the device is.
    var locateBarItem: UIBarButtonItem? { get }
    /// Whether a second tap on the tab goes to where the person is.
    var locatesOnReselect: Bool { get }
    /// Told when the two above change.
    var onLocateItemChange: (() -> Void)? { get set }
}
