import CoreModels
import DesignSystem
import Foundation
import MediaCore
import MediaUI
import UIKit

/// The app's person pill as a bar item (#1451): the post page's identity —
/// the face, the name and @handle, and the friends mark after a friend's
/// name (#2603). Feed builds it; another feature (the profile's bar)
/// wears it through its composition root, so the profile shows the SAME
/// view, never a second configuration of `PersonPill`.
@MainActor
public protocol PersonBarItem: AnyObject {
    /// The view to host as the bar item's custom view.
    var view: UIView { get }
    /// A tap on the pill, with the person shown.
    var onPersonTapped: ((ProfileID) -> Void)? { get set }
    /// What the name's mark says now.
    var relationMark: PersonRelationMark { get }
    /// Shows `name` and `meta` (the @handle), and the face at `avatarURL`.
    /// The same person again changes in place. `animated` false — or a pill
    /// off screen — draws them at once: what is known as the pill comes in
    /// is its first frame, never a fade over its bars.
    func setPerson(
        id: ProfileID?, name: String, meta: String, avatarURL: URL?, pipeline: ImagePipeline, animated: Bool
    )
    /// Lays the pill out at its own size now, outside any animation — before
    /// a bar takes it, so the bar's own animation only moves and fades it.
    func settleLayout()
    /// The relation; a change on screen fades the mark in or out.
    func setRelationMark(_ mark: PersonRelationMark, animated: Bool)
    /// The widest the pill is drawn: the room its bar leaves it.
    func setWidthBudget(_ budget: CGFloat?)
    /// Shadows and the mark's cyan for a bar over media; none over a plain
    /// ground.
    func setOverMedia(_ overMedia: Bool)
}
