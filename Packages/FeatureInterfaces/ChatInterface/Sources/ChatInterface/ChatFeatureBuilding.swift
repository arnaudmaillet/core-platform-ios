import CoreModels
import CoreNavigation
import UIKit

/// Entry point contract for the Chat feature. The app shell depends on this
/// interface package — never on the Chat implementation.
@MainActor
public protocol ChatFeatureBuilding {
    /// The Messages inbox: the paged Chats / Requests / Suggestions container,
    /// opened on `initialCategory`. Selecting a conversation routes to it.
    /// `onUnreadCountChange` reports every tab's badge added together, for the
    /// shell's own bar item. It fires whenever any of them changes — including
    /// while the inbox is off screen, which is the case the bar item is for.
    func makeInboxViewController(
        initialCategory: MessagesCategory,
        onUnreadCountChange: ((Int) -> Void)?
    ) -> UIViewController
    /// A single conversation thread — the destination the router pushes for a
    /// `.conversation` route.
    func makeConversationViewController(for conversationID: ConversationID) -> UIViewController
    /// The same thread opened at `messageID` (#2722): a message's push.
    func makeConversationViewController(
        for conversationID: ConversationID, at messageID: String
    ) -> UIViewController
    /// A channel's thread opened from a showcase (#3053) — the destination
    /// of `.channel`: drawn from the card's channel at once, its history
    /// placeholders with their content blurred (never fetched) while the
    /// viewer's joining waits for an admin, the showcase's author's words on
    /// its card.
    func makeChannelViewController(opening: ChannelOpening) -> UIViewController
    /// The same thread as a hero's destination (`ZoomTransitionDestination`,
    /// #3229), for the map to fly out of the channel's marker. Pushed by that
    /// flight and by nothing else: it is closed by the flight's own gestures.
    func makeFlownChannelViewController(opening: ChannelOpening) -> UIViewController

    /// A DM thread with `profileID`, opened *before* it is known whether a
    /// conversation exists — the thread finds or creates one underneath itself
    /// once on screen. Synchronous on purpose: finding out first costs a
    /// `ListSubscriptions` plus a `ListMembers` per conversation, which is far
    /// more than a tap can spend before something appears. `displayName` is
    /// whatever the origin already knew; empty is allowed, and the header then
    /// fills in once there is a conversation to read it from.
    /// `prefill` seeds the composer — the profile share sheet sends a link
    /// this way. Never auto-sent; the viewer still taps Send.
    func makeDraftConversationViewController(
        with profileID: ProfileID,
        displayName: String,
        prefill: String
    ) -> UIViewController


    /// Starts the inbox loading without showing it, so the shell's bar-item
    /// badge has something to say before the viewer has opened Messages.
    ///
    /// Returns immediately; the load runs as a task and reports through the
    /// same observation the inbox itself uses. ⚠️ It is not free — a
    /// `ListMembers` plus a `GetHistory` per conversation — so it is a call the
    /// shell makes deliberately at launch rather than something the inbox does
    /// to itself on construction.
    func primeInbox()
    /// Forgets every conversation the inbox knew. Called when the viewer
    /// becomes someone else (a sign-out, another account): the next viewer must
    /// never see the previous one's messages, even for a frame.
    func forgetViewer()

    /// What a channel showcase's card does (#2216) — Join, Request to join,
    /// cancel, Open — over the conversations Chat owns, for Feed, Maps and
    /// PostGrid, which draw the card and can't depend on Chat. Nil with the
    /// channels off. The composition root asks for it on the first tap and
    /// hands it to every card as a trait (`ChannelEmbedActionsSource`, #2506).
    func makeChannelEmbedActions() -> (any ChannelEmbedActing)?

    /// The channels a profile owns (#2232), for the profile's Channels tab,
    /// which can't depend on Chat. Nil with the channels off — no profile
    /// then shows the tab. The shell hands it to Profile.
    func makeProfileChannels() -> (any ProfileChannelsProviding)?

    /// The new channel's screen, full screen, for the tab bar's "+" menu (#2230): Create
    /// closes it and lands in Messages, on Chats, with the channel's thread
    /// pushed. Nil with the channels off — the menu then offers no channel.
    func makeChannelCreationViewController() -> UIViewController?
}

extension ChatFeatureBuilding {
    /// No channels: a builder that has none draws no actions.
    public func makeChannelEmbedActions() -> (any ChannelEmbedActing)? { nil }

    /// No channels: no profile lists any.
    public func makeProfileChannels() -> (any ProfileChannelsProviding)? { nil }

    /// No channels: nothing to create.
    public func makeChannelCreationViewController() -> UIViewController? { nil }

    /// No channels: the conversation, as any other.
    public func makeChannelViewController(opening: ChannelOpening) -> UIViewController {
        makeConversationViewController(for: opening.channel.conversationID)
    }

    /// No channels: the conversation, which does not fly.
    public func makeFlownChannelViewController(opening: ChannelOpening) -> UIViewController {
        makeChannelViewController(opening: opening)
    }

    /// The ordinary case: a thread with an empty composer.
    public func makeDraftConversationViewController(
        with profileID: ProfileID,
        displayName: String
    ) -> UIViewController {
        makeDraftConversationViewController(with: profileID, displayName: displayName, prefill: "")
    }

    /// The plain "open Messages" case.
    public func makeInboxViewController() -> UIViewController {
        makeInboxViewController(initialCategory: .all, onUnreadCountChange: nil)
    }

    public func makeInboxViewController(initialCategory: MessagesCategory) -> UIViewController {
        makeInboxViewController(initialCategory: initialCategory, onUnreadCountChange: nil)
    }

    public func makeInboxViewController(onUnreadCountChange: @escaping (Int) -> Void) -> UIViewController {
        makeInboxViewController(initialCategory: .all, onUnreadCountChange: onUnreadCountChange)
    }
}

/// The inbox's paging seam, exposed to the shell so a `.messages(...)` route
/// arriving at an inbox that is ALREADY on screen pages it to the requested
/// category instead of rebuilding the tab root under the user.
@MainActor
public protocol MessagesInboxCategorySelecting: UIViewController {
    func setCategory(_ category: MessagesCategory, animated: Bool)
}
