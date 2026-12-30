import CoreModels
import CoreNavigation
import PostGrid
import Transitions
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
    /// A member's thread opens as a text post does: flown (#3229), or a native
    /// push on this stack (#3019), held by the same gate — released when the
    /// map appears at its root again. A guest's route asks them to sign up
    /// first (Messages is a member's), with no push to wait for: no gate.
    func openShowcaseChannel(of annotation: any MapMarker) -> Bool {
        guard let pin = (annotation as? MapAnnotation)?.pin,
              let opening = Self.showcaseOpening(of: pin, author: mvp.postAuthors?.author(of: pin.postID))
        else { return false }
        show(opening, from: annotation)
        return true
    }

    /// `opening`'s thread on the screen, from its marker.
    func show(
        _ opening: ChannelOpening, from marker: any MapMarker, fliesWords: Bool = MapMarkerPresentation.fliesWords
    ) {
        if fliesWords, flyChannel(opening, from: marker) { return }
        if isMember(), navigationController != nil, !openGate.openBegan(.plainPush) { return }
        openChannel(opening)
    }

    /// The channel out of its marker, as a text post's page (#3229): the map's
    /// one hero, its source and its close-out. False where a text post is
    /// pushed too, and for a guest, whose route asks them in first.
    private func flyChannel(_ opening: ChannelOpening, from marker: any MapMarker) -> Bool {
        guard !HeroMotionPolicy.prefersNativePush, isMember(), let nav = navigationController else { return false }
        // Held before the thread is built: a second tap builds nothing.
        guard openGate.canOpen else { return true }
        guard let thread = makeChannel?(opening), let destination = thread as? any ZoomTransitionDestination
        else { return false }
        _ = openGate.openBegan(.hero)
        let source = makePinZoomSource(from: .marker(marker), thumbnail: nil, leaving: nil, opening: .text)
        let session = HeroPushSession(source: source, destination: destination, on: nav)
        activeSession = session
        session.onClose = { [weak self, source] ending in self?.heroSessionDidClose(ending, source: source) }
        session.controller.onDestinationShown = { [weak self] in self?.openGate.destinationShown() }
        session.controller.onDismissalCancelled = { [weak self] in self?.heroDismissalCancelled() }
        session.controller.attachInteractiveDismissal(to: thread.view) { [weak thread] in
            thread?.closeScreen(whenBusy: .drop)
        }
        session.takeDelegateSlot()
        nav.view.layoutIfNeeded()
        nav.pushViewController(thread, animated: true)
        hideBarsBehindPush(of: thread, on: nav)
        return true
    }
}
