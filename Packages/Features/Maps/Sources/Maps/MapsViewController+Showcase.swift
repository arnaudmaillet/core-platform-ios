import CoreModels
import PostGrid
import UIKit

// A channel's showcase on the map (#3053, the owner 2026-12-19): its pin opens
// the channel itself — its thread, in the messages layout — not a text post
// about it. The showcase's likes and comments are not reachable from here
// (accepted): the post was only how the channel reached the map, and stays a
// post on its author's profile.

extension MapsViewController {
    /// What a showcase's pin opens: its channel as the pin's card knows it,
    /// hydrated with the pin (#995), and its author's words and face when the
    /// map has read the post (`MapPostAuthors`). Nil for any other pin, and
    /// for every pin with the channels off. Pure, for tests.
    static func showcaseOpening(
        of pin: MapPin, author: MapPostAuthor?, showsEmbed: Bool = PostEmbeds.areDrawn
    ) -> ChannelOpening? {
        guard pin.wearsChannelMark(showsEmbed: showsEmbed), let channel = pin.embed?.channel else { return nil }
        let pitch = author.flatMap { author in
            ChannelPitch.of(
                authorName: author.name.isEmpty ? author.handle : author.name,
                avatarURL: author.avatarURL ?? pin.authorAvatarURL, text: author.caption
            )
        }
        return ChannelOpening(channel: channel, pitch: pitch)
    }

    /// Opens the channel of a tapped showcase: true when the marker was one.
    ///
    /// A member's thread is a native push on this stack, as a text post's
    /// (#3019), held by the same gate — released when the map appears at its
    /// root again. A guest's route asks them to sign up first (Messages is a
    /// member's), with no push to wait for: no gate.
    func openShowcaseChannel(of annotation: any MapMarker) -> Bool {
        guard let pin = (annotation as? MapAnnotation)?.pin,
              let opening = Self.showcaseOpening(of: pin, author: mvp.postAuthors?.author(of: pin.postID))
        else { return false }
        if isMember(), navigationController != nil, !openGate.openBegan(.plainPush) { return true }
        openChannel(opening)
        return true
    }
}
