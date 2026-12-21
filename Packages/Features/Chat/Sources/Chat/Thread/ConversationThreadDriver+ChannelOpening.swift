import CoreModels
import Foundation

// A channel opened from one of its showcases (#3053): the thread drawn from
// the card's channel on the push's first frame; its history never read while
// the viewer may not read it — on request and never asked, a request
// waiting, banned, gone — and read the moment they may, a request accepted
// with the thread open included.

extension ConversationThreadDriver {
    /// Whether the opening holds the history back: a showcase's channel the
    /// card says the viewer can't read. Drawn as a channel only with the
    /// channels on (`GroupThreadContext.kinds`); otherwise the thread is a
    /// conversation as any other.
    var holdsHistoryAtOpening: Bool {
        guard let opening = channelOpening, groupContext?.kinds.contains(.channel) == true else { return false }
        let standing = Self.readerStanding(for: Self.identity(of: opening.channel))
        return standing.map { $0.channelHistory != .readable } ?? false
    }

    /// What the showcase's card said of the channel's availability: its
    /// wording on the thread's card for one that can't be shown.
    var openingAvailability: ChannelEmbed.Availability {
        channelOpening?.channel.availability ?? .available
    }

    /// The channel as its showcase's card knows it, in the thread's words: a
    /// card that can't show its channel (deleted, private, blocked) reads as
    /// a private one — nothing to read, nothing to join.
    static func identity(of channel: ChannelEmbed) -> ConversationIdentity {
        let visibility: ConversationVisibility = switch (channel.availability, channel.visibility) {
        case (.available, .public): .public
        case (.available, .onRequest): .listedOnRequest
        default: .private
        }
        let state: ConversationViewerState = switch channel.viewerState {
        case .member: .member
        case .subscriber: .subscriber
        case .requested: .requested
        case .banned: .banned
        case .none: .none
        }
        return ConversationIdentity(
            kind: .channel, name: channel.name, photoURL: channel.photoURL, description: channel.description,
            visibility: visibility, subscriberCount: channel.subscriberCount, viewerState: state
        )
    }

    /// The channel's standing moved (#3053). Under the card, a transcript
    /// already on screen leaves it (a thread opened cold, which read before
    /// the standing was known); once the viewer may read, the history is
    /// read — for the first time when it was held, again when it was veiled.
    /// A pending request is watched for its answer.
    func channelStandingDidChange(wasVeiled: Bool) {
        defer { watchRequest() }
        if historyVeiled {
            guard lastMessages != nil else { return }
            lastMessages = nil
            onPhaseChange?(.loading)
            return
        }
        if historyHeld {
            historyHeld = false
            viewModel.viewDidLoad()
        } else if wasVeiled {
            viewModel.refresh()
        }
    }

    /// While the viewer's request waits (#3053), its answer is read every
    /// `audienceWatchInterval`: let in with the thread open, the card goes
    /// and the history comes; declined or withdrawn, the card says so.
    func watchRequest() {
        guard channelIdentity?.viewerState == .requested, closedAt == nil else {
            requestWatch?.cancel()
            requestWatch = nil
            return
        }
        guard requestWatch == nil, let context = groupContext, let id = viewModel.currentConversationID else { return }
        let service = context.service
        let interval = audienceWatchInterval
        requestWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let fresh = try? await service.details(of: id) else { continue }
                guard let self, !Task.isCancelled else { return }
                guard fresh != self.channelIdentity else { continue }
                let letIn = fresh.viewerState != .requested && fresh.viewerState != .none
                // Adopting a standing past the request cancels this watch.
                self.adoptChannel(fresh)
                if letIn { context.onMembershipChange(id, false) }
            }
        }
    }
}
