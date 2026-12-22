import CoreContracts
import Foundation

/// The viewer's posts moderation acted on (#3112): one limited, one kept for
/// adults, one removed, each with the decision behind it. Shared by the post
/// mock, which serves the state, and the moderation mock, which serves the
/// enforcement, its statement of reasons and its appeal.
public struct MockPostStanding: Sendable {
    public let postID: String
    public let moderation: Post_V1_ModerationRestriction
    let action: Moderation_V1_ActionType
    let category: Moderation_V1_PolicyCategory
    let facts: String
    let legalGround: String
    let automated: Bool
    let daysAgo: Double
    /// How long an appeal is taken from now; negative once it is too late, nil
    /// for a decision that takes none.
    let appealableDays: Double?

    public var decisionID: String { "dec-" + postID }

    /// A text post, a photo and a video of the viewer's.
    public static let seeds: [MockPostStanding] = [
        MockPostStanding(
            postID: "post-me-02", moderation: .limited, action: .visibilityLimit, category: .misinformation,
            facts: "The post repeats a claim that independent fact-checkers rated false.",
            legalGround: "Community Guidelines, section 6: False information.",
            automated: false, daysAgo: 3, appealableDays: 180
        ),
        MockPostStanding(
            postID: "post-me-04", moderation: .ageGated, action: .ageGate, category: .other,
            facts: "The photo shows content meant for adults.",
            legalGround: "Community Guidelines, section 4: Mature content.",
            automated: true, daysAgo: 9, appealableDays: 174
        ),
        MockPostStanding(
            postID: "post-me-06", moderation: .removed, action: .removeContent, category: .harassment,
            facts: "The video was reported and, on review, found to insult another member.",
            legalGround: "Community Guidelines, section 3: Harassment and bullying.",
            automated: false, daysAgo: 1, appealableDays: 182
        ),
    ]

    private static let day: TimeInterval = 86_400

    func enforcement() -> Moderation_V1_EnforcementView {
        var view = Moderation_V1_EnforcementView()
        view.enforcementID = "enf-" + postID
        view.decisionID = decisionID
        view.subject = subject
        view.action = action
        view.status = .active
        view.version = 1
        view.appliedAt = .init(date: Date().addingTimeInterval(-daysAgo * Self.day))
        return view
    }

    func statement() -> Moderation_V1_StatementOfReasons {
        var statement = Moderation_V1_StatementOfReasons()
        statement.decisionID = decisionID
        statement.subject = subject
        statement.category = category
        statement.action = action
        statement.policyVersion = "community-guidelines-2026-09"
        statement.facts = facts
        statement.legalGround = legalGround
        statement.automated = automated
        statement.territorialEu = true
        statement.decidedAt = .init(date: Date().addingTimeInterval(-daysAgo * Self.day))
        if let appealableDays {
            statement.appealableUntil = .init(date: Date().addingTimeInterval(appealableDays * Self.day))
        }
        return statement
    }

    private var subject: Moderation_V1_SubjectRef {
        var subject = Moderation_V1_SubjectRef()
        subject.entityType = .post
        subject.entityID = postID
        subject.actorID = MockAuthService.accountID
        subject.surface = "feed"
        return subject
    }
}

extension MockPostStore {
    /// Puts each post under its restriction, as moderation's events do.
    public func setStandings(_ standings: [MockPostStanding]) {
        for standing in standings { setModeration(standing.moderation, for: standing.postID) }
    }
}
