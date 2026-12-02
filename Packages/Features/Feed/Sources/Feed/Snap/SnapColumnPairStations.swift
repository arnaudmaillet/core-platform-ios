import ThreadKit
import UIKit

/// Where the action column's bubbles stand on the default layout (#2651):
/// ◉ on the sound's station at the bottom, Share one `SnapActionColumn.gap`
/// above it, ☆ right on Share's station with no gap — the glass column draws
/// the two as ONE bubble — and the like pill one gap above.
///
/// ```
///   ╭♥╮   the like pill: the classic pill's height (`boostStation`'s)
///   ╰─╯
///   ╭☆╮   save   ┐ one bubble
///   ╰↗╯   Share  ┘
///   (◉)   the sound: `soundStation`, unchanged (the owner's eighth check:
///         it left the toolbar for the column)
/// ```
///
/// Hanging off the sound's station, never
/// off the caption: the column and the left block stay two independent
/// stacks. Invisible and touch-transparent: the glass column frames the
/// buttons.
@MainActor
final class SnapColumnPairStations {
    let share = UIView()
    let save = UIView()
    let like = UIView()

    /// Builds the three stations in `host`, over `sound`; the like pill keeps
    /// `pill`'s height, so it follows the text size as the classic pill does.
    init(in host: UIView, sound: UIView, pill: UIView) {
        for station in [share, save, like] {
            station.isUserInteractionEnabled = false
            station.isHidden = true
            station.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(station)
        }
        NSLayoutConstraint.activate([
            share.trailingAnchor.constraint(equalTo: sound.trailingAnchor),
            share.widthAnchor.constraint(equalTo: sound.widthAnchor),
            share.heightAnchor.constraint(equalTo: sound.heightAnchor),
            share.bottomAnchor.constraint(equalTo: sound.topAnchor, constant: -SnapActionColumn.gap),
            save.trailingAnchor.constraint(equalTo: share.trailingAnchor),
            save.widthAnchor.constraint(equalTo: share.widthAnchor),
            save.heightAnchor.constraint(equalTo: share.heightAnchor),
            save.bottomAnchor.constraint(equalTo: share.topAnchor),
            like.trailingAnchor.constraint(equalTo: share.trailingAnchor),
            like.widthAnchor.constraint(equalTo: share.widthAnchor),
            like.heightAnchor.constraint(equalTo: pill.heightAnchor),
            like.bottomAnchor.constraint(equalTo: save.topAnchor, constant: -SnapActionColumn.gap),
        ])
    }
}
