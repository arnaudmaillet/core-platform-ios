import DesignSystem
import UIKit

/// What stands in a hero header's disc.
public enum HeroHeaderAvatar {
    /// A person's avatar (`AvatarView`): the initials, then the face — the
    /// content's `avatarURL`, monogram and frame. A tap replays an animated
    /// one.
    case person
    /// Any view, filling the disc: a place's flag.
    case custom(UIView)
}

/// One view of the header's action row (`HeroHeaderView.setActions`).
public enum HeroHeaderAction {
    /// A capsule: the capsules share the width the bubbles leave, and give
    /// way first when it is short.
    case capsule(UIView)
    /// A round bubble, `HeroHeaderView.bubbleSize` across.
    case bubble(UIView)
}

/// What a hero header shows — a person's, a place's — as finished text and
/// addresses. The header owns no data.
public struct HeroHeaderContent: Equatable, Sendable {
    /// The display name, a place's name.
    public var title: String
    /// Under the title: a person's @handle, a place's region.
    public var subtitle: String
    public var isVerified: Bool
    /// Nil hides the bio's row.
    public var bio: String?
    /// The link row's words; nil hides the row.
    public var websiteText: String?
    /// Handed to `onWebsiteTapped`.
    public var websiteURL: URL?
    /// One figure per counter, in the counters' order; nil (or none) hides
    /// that counter and leaves its cell empty.
    public var counterValues: [String?]
    /// A `.person` avatar's picture, initials and frame; unused by a
    /// `.custom` one.
    public var avatarURL: URL?
    public var avatarMonogram: String
    public var avatarFrameID: String?
    /// No picture, no banner: the bannerless layout.
    public var bannerImageURL: URL?
    public var bannerVideoURL: URL?
    /// A banner that may exist and is not known yet (a place whose posts
    /// are on their way, the owner 2026-10-26): with no `bannerImageURL`,
    /// the banner's slot shows its skeleton rather than the bannerless
    /// layout (#1752).
    public var bannerPending: Bool
    /// One of the app's glyphs after the title, in the subtitle's ink — a
    /// channel's megaphone (#2230, #2237, #2415). Nil: none.
    public var titleSymbol: AppSymbol?

    public init(
        title: String, subtitle: String, isVerified: Bool = false, titleSymbol: AppSymbol? = nil, bio: String? = nil,
        websiteText: String? = nil, websiteURL: URL? = nil, counterValues: [String?],
        avatarURL: URL? = nil, avatarMonogram: String = "", avatarFrameID: String? = nil,
        bannerImageURL: URL? = nil, bannerVideoURL: URL? = nil, bannerPending: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self.isVerified = isVerified
        self.titleSymbol = titleSymbol
        self.bio = bio
        self.websiteText = websiteText
        self.websiteURL = websiteURL
        self.counterValues = counterValues
        self.avatarURL = avatarURL
        self.avatarMonogram = avatarMonogram
        self.avatarFrameID = avatarFrameID
        self.bannerImageURL = bannerImageURL
        self.bannerVideoURL = bannerVideoURL
        self.bannerPending = bannerPending
    }

    /// Counter `index`'s figure — nil past the end.
    func counterValue(at index: Int) -> String? {
        counterValues.indices.contains(index) ? counterValues[index] : nil
    }
}
