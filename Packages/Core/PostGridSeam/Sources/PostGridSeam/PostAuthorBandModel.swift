import CoreModels
import DesignSystem
import Foundation

/// Everything the band draws, so a row and a transition prop are configured
/// from one value rather than from two readings of a post.
///
/// ⚠️ `PostAuthorBandView.Model` is this type: it moved here from the band
/// (PostGrid) so the text reveal's origin can carry it without MediaCore
/// (#2380). Hosts still spell it `PostAuthorBandView.Model`.
public struct PostAuthorBandModel: Equatable, Sendable {
    /// The display name, or nil for a BARE band that names nobody.
    public let name: String?
    public let handle: String
    public let avatarURL: URL?
    public let monogram: String
    /// The post's compact age, as the band shows it. Carried on the model
    /// rather than derived at draw time: a compact age is a function of
    /// the clock, and the row and the prop that copies it must agree.
    public let age: String
    /// The instant `age` counts from, which the minute clock keeps alive
    /// (#3028). Nil for a band re-dated to another's reading (`withAge`): a
    /// stand-in shows its row's words and never moves on its own.
    public let publishedAt: Date?
    /// The line under the name (#3036, #3035's mapping): "Friends",
    /// "Follows you" or the handle, as the host's binding drew it — the
    /// handle from a post alone. Carried on the model so a reveal's prop,
    /// configured from the row's reading, says the row's line and nothing
    /// changes at the landing.
    public private(set) var contextLine: AuthorContextLine = .handle
    /// The Follow beside the "…" (#2419): what the host's binding offered,
    /// `.none` from a post alone. Carried for the same reason as the mark:
    /// the reveal's stand-in draws the button exactly as the row does.
    public private(set) var followOffer: AuthorFollowOffer = .none

    /// What moderation imposes on the viewer's own post (#3112): what the
    /// host's binding drew, nil from a post alone. Carried for the same reason.
    public private(set) var standing: PostStanding?

    /// Whether the band draws a person at all.
    public var showsIdentity: Bool { name != nil }

    /// - Parameter showsIdentity: false for a surface where the author is
    ///   the screen itself. A post that carries no author at all is bare
    ///   whatever the caller asks — there is nobody to draw.
    /// - Parameter age: the age to show, or nil to work it out from the
    ///   post now.
    public init(post: GalleryPost, showsIdentity: Bool = true, age: String? = nil) {
        let name = post.authorName?.trimmingCharacters(in: .whitespaces) ?? ""
        let handle = post.authorHandle?.trimmingCharacters(in: .whitespaces) ?? ""
        self.age = age ?? TimeText.string(post.publishedAt, as: .age)
        publishedAt = age == nil ? post.publishedAt : nil
        // Either half is enough to draw an identity, and neither is enough
        // to draw one without the other's absence showing — so the band
        // shows a person for a post that has ANY of them and each label
        // carries what it has.
        guard showsIdentity, !name.isEmpty || !handle.isEmpty else {
            self.name = nil
            self.handle = ""
            avatarURL = nil
            monogram = ""
            return
        }
        self.name = name.isEmpty ? handle : name
        self.handle = handle
        avatarURL = post.authorAvatarURL
        monogram = MonogramAvatarView.monogram(name: name, handle: handle)
    }

    /// The same band with a different date — what a stand-in does to show
    /// the row's own reading rather than this instant's.
    public func withAge(_ age: String) -> PostAuthorBandModel {
        var model = PostAuthorBandModel(name: name, handle: handle, avatarURL: avatarURL, monogram: monogram, age: age)
        model.contextLine = contextLine
        model.followOffer = followOffer
        model.standing = standing
        return model
    }

    /// The same band with its age read at `now` (the minute clock's tick);
    /// itself when it has no instant or the words did not change.
    public func aged(at now: Date) -> PostAuthorBandModel {
        guard let publishedAt else { return self }
        let words = TimeText.string(publishedAt, as: .age, now: now)
        guard words != age else { return self }
        var model = PostAuthorBandModel(
            name: name, handle: handle, avatarURL: avatarURL, monogram: monogram, age: words, publishedAt: publishedAt
        )
        model.contextLine = contextLine
        model.followOffer = followOffer
        model.standing = standing
        return model
    }

    /// The same band saying `line` under its name (#3036) — the handle for
    /// a bare band, which draws no name.
    public func withContextLine(_ line: AuthorContextLine) -> PostAuthorBandModel {
        var model = self
        model.contextLine = showsIdentity ? line : .handle
        return model
    }

    /// The same band offering `offer` beside its "…" (#2419): nothing for a
    /// bare band, which names nobody to follow.
    public func withFollowOffer(_ offer: AuthorFollowOffer) -> PostAuthorBandModel {
        var model = self
        model.followOffer = showsIdentity ? offer : .none
        return model
    }

    /// The same band saying `standing` (#3112).
    public func withStanding(_ standing: PostStanding?) -> PostAuthorBandModel {
        var model = self
        model.standing = standing
        return model
    }

    private init(name: String?, handle: String, avatarURL: URL?, monogram: String, age: String, publishedAt: Date? = nil) {
        self.name = name
        self.handle = handle
        self.avatarURL = avatarURL
        self.monogram = monogram
        self.age = age
        self.publishedAt = publishedAt
    }
}
