import CoreModels
import DesignSystem
import Foundation
import MediaCore
import MediaUI
import UIKit

/// The app's person pill as a bar item (#1451): the post page's identity —
/// the face, the name, and under it who they are to the viewer (#3041:
/// "👥 Friends", "Follows you" or "@handle"). Feed builds it; another feature (the profile's bar)
/// wears it through its composition root, so the profile shows the SAME
/// view, never a second configuration of `PersonPill`.
@MainActor
public protocol PersonBarItem: AnyObject {
    /// The view to host as the bar item's custom view.
    var view: UIView { get }
    /// A tap on the pill, with the person shown.
    var onPersonTapped: ((ProfileID) -> Void)? { get set }
    /// The line under the name now; nil for words that are not a person's.
    var contextLine: AuthorContextLine? { get }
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
    /// The relation's line (`AuthorContextLine`); a change on screen
    /// cross-fades it.
    func setContextLine(_ line: AuthorContextLine?, animated: Bool)
    /// The widest the pill is drawn: the room its bar leaves it.
    func setWidthBudget(_ budget: CGFloat?)
    /// Shadows for a bar over media; none over a plain
    /// ground.
    func setOverMedia(_ overMedia: Bool)
}
