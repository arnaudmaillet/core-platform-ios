import CoreModels
import Foundation
import UIKit

/// What a share sheet shares: its subject's name and the line under it, its
/// picture, and its link. A profile's — its display name, its `@handle`, its
/// avatar — or a place's — its name, its country, its round flag
/// (`avatarImage`, a picture with no URL to fetch).
public struct ShareCard: Equatable, @unchecked Sendable {
    public let displayName: String
    /// The line under the name: a profile's handle (with its `@`), a
    /// place's country or continent.
    public let handle: String
    /// The picture punched into the code, fetched — a profile's avatar.
    public let avatarURL: URL?
    /// The picture punched into the code, already in hand — a place's flag.
    /// Wins over `avatarURL`.
    public let avatarImage: UIImage?
    public let url: URL
    /// What the shared thing says, when it is a post that has no picture to
    /// say it (#2208): a voice post's "🎙 Voice post · 32″", or its words
    /// marked; a channel's showcase's "📣 Film stock club · " and its words
    /// (#2216, `PostEmbed.previewText`). The system sheet's title and Mail's
    /// subject carry it.
    public let detail: String?

    public init(
        displayName: String, handle: String, avatarURL: URL?, avatarImage: UIImage? = nil, url: URL,
        detail: String? = nil
    ) {
        self.displayName = displayName
        self.handle = handle
        self.avatarURL = avatarURL
        self.avatarImage = avatarImage
        self.url = url
        self.detail = detail
    }

    /// The line the system sheet's header and Mail's subject read: the
    /// name and the line under it — or, for a post that says something
    /// (`detail`), the name and that.
    public var shareTitle: String {
        "\(displayName) · \(detail ?? handle)"
    }
}

/// Someone the viewer can send a profile or a place to, as the share
/// sheet's quick row renders them — or, for a post (#2719), a group they
/// are in.
public struct ShareTarget: Equatable, Hashable, Sendable {
    /// The person. ⚠️ For a group, the conversation's id spelled as one, for
    /// identity only: never a profile to open or to message.
    public let id: ProfileID
    public let displayName: String
    public let handle: String
    public let avatarURL: URL?
    /// The group, for a group; nil for a person.
    public let conversationID: ConversationID?

    public var isGroup: Bool { conversationID != nil }

    public init(id: ProfileID, displayName: String, handle: String, avatarURL: URL?) {
        self.id = id
        self.displayName = displayName
        self.handle = handle
        self.avatarURL = avatarURL
        conversationID = nil
    }

    /// A group the viewer is in (#2719): its name and photo.
    public init(group: ConversationID, name: String, avatarURL: URL?) {
        id = ProfileID(group.rawValue)
        displayName = name
        handle = ""
        self.avatarURL = avatarURL
        conversationID = group
    }
}

/// Supplies the share sheet's quick-send row.
public protocol ShareTargeting: Sendable {
    /// Up to `limit` people, best candidates first. Best-effort: an empty
    /// result leaves the row with just its Search entry rather than failing
    /// the sheet.
    func shareTargets(limit: Int) async -> [ShareTarget]
    /// People matching `query`, for the row's Search entry — the only way to
    /// reach someone the social graph didn't suggest. Best-effort in the same
    /// way; an empty query returns nothing rather than everything.
    func searchTargets(query: String, limit: Int) async -> [ShareTarget]
}

/// What a screen adds to the share sheet beyond what every share offers
/// (#1710): the ONE sheet — the profile's, the place's, a post's — tuned per
/// use instead of cloned per use.
public struct ShareSheetConfiguration {
    /// Actions after Share and Copy Link in the tray, in order — a post's
    /// Repost.
    public var extraActions: [ShareSheetAction]
    /// The sheet's appearance: `.unspecified` follows the app; `.dark` for a
    /// sheet over a dark page (Shots).
    public var interfaceStyle: UIUserInterfaceStyle
    /// A post's send in place (#2719): set, a tap on someone SELECTS them,
    /// and a note and a Send come with the first one; Send closes the sheet
    /// and hands the people and the note here. Nil: a tap sends to that one
    /// person through `onSendToTarget`, as a profile's sheet does.
    public var sendsSelection: (@MainActor (_ targets: [ShareTarget], _ note: String?) -> Void)?

    public init(
        extraActions: [ShareSheetAction] = [], interfaceStyle: UIUserInterfaceStyle = .unspecified,
        sendsSelection: (@MainActor (_ targets: [ShareTarget], _ note: String?) -> Void)? = nil
    ) {
        self.extraActions = extraActions
        self.interfaceStyle = interfaceStyle
        self.sendsSelection = sendsSelection
    }
}

/// One more chip in the share sheet's tray.
public struct ShareSheetAction {
    public let title: String
    /// An SF Symbol or the app's own symbol name (`UIImage.symbol(named:)`).
    public let symbol: String
    /// Whether the sheet is dismissed before `handler` runs — what an action
    /// that LEAVES (opens a screen, a composer) needs; one that acts in place
    /// keeps the sheet up, as Copy Link does.
    public let dismissesSheet: Bool
    /// How far the action is, for one that takes a while and stays on the
    /// sheet (#3111): its chip shows it, and a touch meanwhile stops it.
    public let progress: ShareActionProgress?
    public let handler: @MainActor () -> Void

    public init(
        title: String, symbol: String, dismissesSheet: Bool = true, progress: ShareActionProgress? = nil,
        handler: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.symbol = symbol
        self.dismissesSheet = dismissesSheet
        self.progress = progress
        self.handler = handler
    }
}
