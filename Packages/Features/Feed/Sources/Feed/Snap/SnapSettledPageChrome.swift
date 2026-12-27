import CoreModels
import MediaCore
import PostSurfaces
import ThreadKit
import UIKit

/// What the settled page's chrome asks of the screen (#2514): the pages and
/// their models, the follow graph, the bars' theme, the
/// toolbar, the active cell's sound bubble and the open panel's rail slot.
@MainActor
protocol SnapSettledPageChromeHost: AnyObject {
    var orderedIDs: [PostID] { get }
    var modelsByID: [PostID: FeedItemDisplayModel] { get }
    var imagePipeline: ImagePipeline { get }
    var followStore: SnapAuthorFollowStore { get }
    var toolbarComposer: SnapToolbarComposer { get }
    var activeSnapCell: SnapFeedCell? { get }
    var commentsContentVC: UIViewController? { get }
    /// #2651's bars, told of the settled page around the toolbar's actions.
    var layoutBars: SnapLayoutBars { get }
    /// The ♥'s reaction rail (#3077), its emotes warmed for the settled page.
    var reactionRail: SnapReactionRail { get }
    func applyChromeTheme(hasMedia: Bool)
    func soundFace(for model: FeedItemDisplayModel) -> SnapSoundFace?
    func slotSharesPost(_ model: FeedItemDisplayModel) -> Bool
    func applyRailSlot(to panel: UIViewController?, hostedByPage: Bool)
}

/// What the bars and the page's own chrome wear for the settled page
/// (#2514): the neighbours' faces and covers warmed, the reaction rail's emotes warmed (#3077), the follow graph
/// asked, the bars' theme, the toolbar's page and the star, the page's sound bubble and the panel's rail slot.
///
/// ⚠️ SYNCHRONOUS WITH ITS SCREEN: the activation, the render and a
/// carousel's page change call it in their turn, where they called the
/// screen before.
@MainActor
final class SnapSettledPageChrome {
    private unowned let host: any SnapSettledPageChromeHost
    /// The page's sound, for the attribution's cover (`SnapSoundState`).
    private let soundState: SnapSoundState

    init(host: any SnapSettledPageChromeHost, soundState: SnapSoundState) {
        self.host = host
        self.soundState = soundState
    }

    func updateBarChrome(at index: Int) {
        guard host.orderedIDs.indices.contains(index),
              let model = host.modelsByID[host.orderedIDs[index]] else { return }
        // The neighbours' faces, so the page paged to next arrives wearing one.
        for neighbour in [index - 1, index + 1] where host.orderedIDs.indices.contains(neighbour) {
            if let url = host.modelsByID[host.orderedIDs[neighbour]]?.avatarURL {
                SnapAuthorIdentityView.warmFace(url, pipeline: host.imagePipeline)
            }
        }
        // The neighbours' covers, so the sound bubble paged to next arrives
        // wearing its own.
        for neighbour in [index - 1, index + 1] where host.orderedIDs.indices.contains(neighbour) {
            if let next = host.modelsByID[host.orderedIDs[neighbour]] {
                SnapMediaAttributionView.warmCover(
                    for: next, cover: attributionContent(for: next).cover, pipeline: host.imagePipeline
                )
            }
        }
        // The page's reaction rail, its emotes' art warmed so a long press
        // on ♥ opens on drawn emotes (#3077).
        host.reactionRail.warm(for: model.id)
        // And where the viewer stands with this author and the neighbours', so
        // the author line's Follow is decided before the page is.
        for neighbour in [index, index - 1, index + 1] where host.orderedIDs.indices.contains(neighbour) {
            if let author = host.modelsByID[host.orderedIDs[neighbour]]?.authorID {
                host.followStore.resolve(for: author)
            }
        }
        // The bars float over the PAGE, so their text has to know what kind
        // of ground it is floating over. A media page is arbitrary and dark
        // enough to want white-and-shadowed; a text page follows the system
        // appearance, where white text on a white ground is just gone.
        host.applyChromeTheme(hasMedia: model.mediaURL != nil)
        host.layoutBars.settle(on: model)
        host.layoutBars.followGallery(of: host.activeSnapCell?.chrome.mediaStrip)
        host.toolbarComposer.refreshBookmarkGlyph(for: model.id)
        // The settled page's own items (#2844, #3090).
        host.toolbarComposer.refreshPage(for: model, animated: true)
        host.layoutBars.settleBars()
        // The page's sound bubble and the panel's rail slot (#671).
        host.activeSnapCell?.setSoundFace(host.soundFace(for: model))
        host.activeSnapCell?.setSlotSharesPost(host.slotSharesPost(model))
        host.applyRailSlot(to: host.commentsContentVC, hostedByPage: true)
    }

    /// What the attribution draws for `model`: the sound's line, and a cover
    /// that is the SOUND's (`SnapSoundState.attribution`).
    private func attributionContent(
        for model: FeedItemDisplayModel
    ) -> (sound: SnapMediaAttributionView.SoundCredit, cover: SnapMediaAttributionView.Cover) {
        soundState.attribution(for: model)
    }
}
