import CoreModels
import Foundation
import ShareSheet

/// A post's share sheet, sent from Messages (#2719): the people the profile
/// sheet suggests, the groups the viewer is in, and the send — the post as a
/// message, then the note (`ChatProviding.share`, #2718).
public struct ChatPostSharing: PostSharing {
    private let chat: any ChatProviding
    private let people: (any ShareTargeting)?

    /// How many of the row's places the groups may take.
    static let groupLimit = 4
    /// The people before the first group: the closest friends lead.
    static let leadingPeople = 2

    public init(chat: any ChatProviding, people: (any ShareTargeting)?) {
        self.chat = chat
        self.people = people
    }

    /// The row: two people, the viewer's latest groups, then the rest of the
    /// people, `limit` in all.
    public func shareTargets(limit: Int) async -> [ShareTarget] {
        let groups = Array(await groups().prefix(min(Self.groupLimit, limit)))
        let persons = await people?.shareTargets(limit: max(0, limit - groups.count)) ?? []
        let lead = persons.prefix(Self.leadingPeople)
        return Array(lead) + groups + persons.dropFirst(lead.count)
    }

    /// People by the profile search, then the groups whose name holds the
    /// query.
    public func searchTargets(query: String, limit: Int) async -> [ShareTarget] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let groups = await groups().filter { $0.displayName.localizedCaseInsensitiveContains(trimmed) }
        let persons = await people?.searchTargets(query: trimmed, limit: limit) ?? []
        return Array((groups + persons).prefix(limit))
    }

    public func send(_ post: SharedPost, note: String?, to targets: [ShareTarget]) async -> [ShareTarget] {
        let recipients = targets.map { target -> ChatShareRecipient in
            target.conversationID.map(ChatShareRecipient.conversation) ?? .profile(target.id)
        }
        guard let deliveries = try? await chat.share(post, note: note, with: recipients) else { return targets }
        let failed = Set(deliveries.filter { (try? $0.result.get()) == nil }.map(\.recipient))
        return zip(targets, recipients).filter { failed.contains($0.1) }.map(\.0)
    }

    /// How many inbox pages the groups are looked for in: the recent ones
    /// are what a row and a search want, never the whole inbox.
    static let inboxPages = 3

    /// The groups the viewer writes in, latest activity first, from the
    /// inbox's first pages — a group they follow without belonging is not
    /// theirs to post in. None without groups in Messages (`-group-chats`).
    private func groups() async -> [ShareTarget] {
        var groups: [ShareTarget] = []
        var token: String?
        for _ in 0..<Self.inboxPages {
            guard let page = try? await chat.loadInbox(.inbox, after: token) else { break }
            groups += page.conversations.compactMap { conversation in
                guard conversation.kind == .group, let identity = conversation.identity,
                      identity.viewerState.role != nil, identity.viewerState.role != .subscriber else { return nil }
                return ShareTarget(group: conversation.id, name: conversation.title, avatarURL: identity.photoURL)
            }
            guard let next = page.nextPageToken else { break }
            token = next
        }
        return groups
    }
}
