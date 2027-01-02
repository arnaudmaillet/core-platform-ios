import UIKit

/// A screen that will carry a bar item it did not build, inboard of its
/// trailing run.
///
/// The viewer's point balance stands in almost every header — the four root
/// tabs, a pushed profile and the post screen — and it is the same number in
/// all of them: one wallet, one claim countdown, one sheet. Rather than teach
/// every screen what a wallet is, the shell owns that object and hands each
/// screen an item to wear. (A leading slot stood here too, for the
/// notifications bell, until the bell went: #3259.)
///
/// The item cannot simply be written onto a `navigationItem` from outside,
/// which is why this exists: these screens COMPOSE their trailing run — the
/// messages inbox writes its resting bar, the profile recomposes it whenever
/// its follow state or identity moves — so anything assigned from out here is
/// erased by the next write. A screen that adopts this promises the opposite:
/// it keeps the item through every rebuild, and it puts it inboard of its own
/// (`[0]` is the screen edge, so the screen's action keeps the corner).
///
/// Setting it again REPLACES it: a badge whose count changes width hands over a
/// fresh `UIBarButtonItem`, because a bar measures a custom view once, at
/// install. `nil` clears it.
@MainActor
public protocol HeaderAccessoryHosting: AnyObject {
    func setTrailingAccessoryItem(_ item: UIBarButtonItem?)
}
