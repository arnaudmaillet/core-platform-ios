import LaunchArguments
import ThreadKit

/// THE MEDIA PAGE'S SOUND COVER (#3143, the owner, 2026-12-23): still
/// and bare on the picture, in the shape of the map's media (#3151:
/// `AvatarShape.roundedTile`).
///
/// The turn was what said "this is a sound". A cover is often a photo of a
/// person, so still and round it reads as a second avatar beside the
/// author's; the tile is the shape a post wears on the map.
///
/// `-media-cover-spin` (DEBUG, off by default) brings the round cover and
/// its turn back, together: a tile never turns
/// (`SoundRecordGlass.Bare`). Read as a page is configured, so a switch takes
/// effect on the next page that opens.
enum SnapMediaCover {
    static func shape(spins: Bool = DebugFlags.isOn("-media-cover-spin")) -> SoundRecordGlass.Bare {
        spins ? .record : .tile
    }
}
