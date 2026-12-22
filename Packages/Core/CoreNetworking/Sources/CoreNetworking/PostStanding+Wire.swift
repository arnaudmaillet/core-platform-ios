import CoreContracts
import CoreModels

public extension PostStanding {
    /// What `moderation` imposes; nil for nothing, and for a state this build
    /// does not know: it would have no honest words for it.
    init?(_ moderation: Post_V1_ModerationRestriction) {
        switch moderation {
        case .limited: self = .limited
        case .ageGated: self = .ageRestricted
        case .removed: self = .removed
        case .none, .unspecified, .UNRECOGNIZED: return nil
        }
    }
}
