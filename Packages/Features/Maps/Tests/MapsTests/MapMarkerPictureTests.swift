import CoreModels
import CryptoKit
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps

/// The pictures the map draws its faces and its flag discs from (#2675): a
/// marker's model view (`MapMarkerView`) and a disc (`CountryFlagDiscView`),
/// drawn off screen to a bitmap with their shadow's pad (`MapboxMarkerStore
/// .render`).
///
/// When they moved off MapKit's annotation views, eleven of these pictures —
/// text and photo faces, neutral, locked and flagged, light and dark, and four
/// discs — came out pixel-identical (the flagged ones went with the place
/// dress, #2699), compared by a SHA-256 of their pixels on
/// the iOS 27.2 simulator (the PR has the table). The digests are not pinned
/// here: they depend on the simulator's fonts and renderer, and CI's differ.
/// What does not depend on them is pinned instead: each picture's size, and
/// that the variants a viewer tells apart are drawn apart.
@MainActor
struct MapMarkerPictureTests {
    private let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())

    private func pixels(_ image: UIImage) -> String {
        guard let cg = image.cgImage, let data = cg.dataProvider?.data as Data? else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func marker(_ pin: MapPin, dress: MapMarkerDress = .neutral, dark: Bool = false) -> UIImage {
        let view = MapMarkerView()
        view.overrideUserInterfaceStyle = dark ? .dark : .light
        view.configure(with: pin, dress: dress, imagePipeline: pipeline)
        view.updateTraitsIfNeeded()
        return MapboxMarkerStore.render(view)
    }

    private func disc(_ code: String, locked: Bool, dark: Bool = false) -> UIImage {
        let view = CountryFlagDiscView()
        view.overrideUserInterfaceStyle = dark ? .dark : .light
        view.configure(code: code, isLocked: locked)
        view.updateTraitsIfNeeded()
        return MapboxMarkerStore.render(view, pad: MapboxCountryFlagSpec.imagePad)
    }

    private let text = MapPin(postID: PostID("t1"), latitude: 1, longitude: 2, thumbnailURL: nil, kind: .text)
    private let photo = MapPin(postID: PostID("p1"), latitude: 1, longitude: 2, thumbnailURL: nil, kind: .photo)

    /// A face's picture is its face's side plus the shadow's pad on every
    /// side; a disc's, the disc's side plus its own pad.
    @Test func eachPictureIsItsFacePlusItsPad() {
        let pad = MapboxMarkerStore.shadowPad
        #expect(marker(text).size == CGSize(width: PinCardView.Face.text.side + 2 * pad,
                                            height: PinCardView.Face.text.side + 2 * pad))
        #expect(marker(photo).size == CGSize(width: PinCardView.Face.media.side + 2 * pad,
                                             height: PinCardView.Face.media.side + 2 * pad))
        let discSide = CountryFlagDiscView.side + 2 * MapboxCountryFlagSpec.imagePad
        #expect(disc("FR", locked: false).size == CGSize(width: discSide, height: discSide))
    }

    /// The variants a viewer tells apart are drawn apart: the lock, the
    /// corner badge, the dark appearance, another country.
    @Test func theVariantsAreDrawnApart() {
        let plain = pixels(marker(text))
        #expect(plain != pixels(marker(text, dress: MapMarkerDress(isLocked: true))), "the lock drew nothing")
        #expect(plain != pixels(marker(text, dress: MapMarkerDress(badge: .lock))), "the corner badge drew nothing")
        #expect(plain != pixels(marker(text, dark: true)), "the dark face is the light one")
        let france = pixels(disc("FR", locked: false))
        #expect(france != pixels(disc("FR", locked: true)), "the locked disc is the open one")
        #expect(france != pixels(disc("JP", locked: false)), "Japan's disc is France's")
    }

    /// The same marker drawn twice is the same picture: nothing in it moves.
    @Test func aPictureIsStable() {
        #expect(pixels(marker(photo)) == pixels(marker(photo)))
        #expect(pixels(disc("BR", locked: true, dark: true)) == pixels(disc("BR", locked: true, dark: true)))
    }
}
