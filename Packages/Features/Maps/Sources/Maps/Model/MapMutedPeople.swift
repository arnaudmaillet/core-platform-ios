import CoreModels

/// The people muted from the row's long press or the sheet's swipe — kept
/// from `MapSubFilterRowMemory`, the rest of which went with the second row
/// (#2703).
///
/// Session-local, like the conversation list's mute: `social_graph.v1` has
/// no mute concept, and muting can't filter the map either until `RadarPin`
/// carries an author id (the same Phase-2 gate as the filter header). Today
/// it marks the person, and nothing more — a deliberately honest half of the
/// feature.
struct MapMutedPeople {
    private(set) var muted: Set<ProfileID> = []

    func isMuted(_ profileID: ProfileID) -> Bool { muted.contains(profileID) }

    mutating func toggleMute(_ profileID: ProfileID) {
        muted.formSymmetricDifference([profileID])
    }
}
