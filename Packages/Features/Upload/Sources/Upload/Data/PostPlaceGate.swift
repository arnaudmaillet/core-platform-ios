import CoreContracts
import CoreModels
import CoreNetworking
import Foundation

/// The one door a post's place leaves the device by (#3100): every publish
/// path — media, text, voice, showcase — hands it the author's choice, and
/// writes on the request only what comes back.
///
/// ⚠️ **THE CEILINGS ARE READ AT EVERY PUBLISH, FOR THE AUTHOR'S OWN
/// PROFILE.** The profile's Location Sharing (#398) may have changed since
/// the last post, and a post can go out as another profile of the account.
/// Read only when there is a place to send, so a post without one costs no
/// call.
struct PostPlaceGate: Sendable {
    let profileClient: any Profile_V1_ProfileServiceClientInterface
    /// Whether the author is 13–17 (#2930, `TeenProtections`).
    let isMinor: @Sendable () -> Bool
    /// Whether the server keeps a post's level (core-platform-backend#1014).
    let serverKeepsLevels: Bool
    let areas: PostPlaceAreas

    /// Writes `choice`'s place on `request` at what `author` may publish; no
    /// place at all when there is none, off the map, or when the ceilings
    /// cannot be read: a place finer than the profile allows cannot be taken
    /// back, and publishing never fails for a place. Returns what was written.
    func write(
        _ choice: PostPlaceChoice, by author: ProfileID, to request: inout Post_V1_CreatePostRequest
    ) async -> PostPlacePoint? {
        guard choice.place != nil, choice.level != .offMap,
              let rules = await rules(for: author),
              let sent = rules.sent(choice, in: areas) else { return nil }
        var point = Post_V1_GeoPoint()
        point.lat = sent.latitude
        point.lng = sent.longitude
        request.location = point
        if serverKeepsLevels { PostPlaceWire.write(sent.level, to: &request) }
        return sent
    }

    /// The rules `author` publishes under; nil when they could not be read.
    /// A profile that never touched its Location Sharing has it unset: not
    /// ghosted, precise.
    private func rules(for author: ProfileID) async -> PostPlaceRules? {
        var request = Profile_V1_GetProfileByIdRequest()
        request.profileID = author.rawValue
        guard let profile = await profileClient.getProfileByID(request: request, headers: [:]).message else {
            return nil
        }
        return PostPlaceRules(
            isMinor: isMinor(),
            isCityLevel: profile.locationSettings.precision == .city,
            isGhost: profile.locationSettings.ghost,
            serverKeepsLevels: serverKeepsLevels
        )
    }
}
