import CoreModels
import FeedInterface
import Foundation
import MediaPlayback
import Testing
import UIKit
@testable import Upload

/// The publish screen's "On the map" row (#3102): the map's own, above the
/// other settings, and what it says is what is published.
@MainActor
struct NewPostPlaceTests {
    private final class Library: MediaLibraryReading {
        let access = MediaLibraryAccess.granted
        func requestAccess() async -> MediaLibraryAccess { .granted }
        func presentLimitedPicker(from host: UIViewController) {}
        func albums() async -> [MediaLibraryAlbum] { [] }
        func items(in album: MediaLibraryAlbum.ID) async -> [MediaLibraryItem] { [] }
        func thumbnail(for item: MediaLibraryItem.ID, size: CGSize) async -> UIImage? {
            UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { _ in }
        }
        func videoFile(for item: MediaLibraryItem.ID) async -> URL? { nil }
        func place(for item: MediaLibraryItem.ID) -> PostPlace? {
            item == "taken" ? PostPlace(latitude: 43.2965, longitude: 5.3698, origin: .media) : nil
        }
    }

    private actor Composer: PostComposing {
        private(set) var places: [PostPlaceChoice] = []

        func publish(media: [ComposeMedia], caption: String, as author: AuthorSummary?) async throws -> FeedEntry {
            throw ComposeError.emptyPost
        }

        func publish(
            media: [ComposeMedia], caption: String, sound: PostSoundLink?, as author: AuthorSummary?,
            place: PostPlaceChoice, idempotencyKey: String, progress: @escaping @Sendable (Double) -> Void
        ) async throws -> FeedEntry {
            places.append(place)
            throw ComposeError.transport("the answer was lost")
        }
    }

    private let gate = PostPlace(name: "Skatepark de Bercy", latitude: 48.8349, longitude: 2.3814)
    private let items = [
        MediaLibraryItem(id: "screenshot", kind: .photo), MediaLibraryItem(id: "taken", kind: .photo)
    ]

    private func open(_ draft: PostDraft, composer: Composer = Composer()) -> (NewPostViewController, UIWindow) {
        let library = Library()
        draft.items = items
        // What the outbox does with a post, without the stored copy between.
        let publisher = PostPublisher(composer: composer, photoLibrary: PhotoLibrarySaver())
        let screen = NewPostViewController(items: items, library: library, draft: draft) {
            (try? await publisher.publish(draft, from: library, as: nil)) != nil
        }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        window.layoutIfNeeded()
        return (screen, window)
    }

    @Test func theRowStandsAboveTheOtherSettings() throws {
        let choosers = FakePlaceChoosers()
        let (screen, window) = open(PostDraft(placeChoosers: choosers))
        let row = try #require(choosers.made.first?.row)
        let list = try #require(screen.view.subviews.compactMap { $0 as? UICollectionView }.first)
        list.scrollRectToVisible(CGRect(x: 0, y: 400, width: 10, height: 600), animated: false)
        list.layoutIfNeeded()
        #expect(row.isDescendant(of: list), "the row is not on the publish screen")
        let comments = try #require(list.visibleCells.compactMap { $0 as? UICollectionViewListCell }.first {
            ($0.contentConfiguration as? UIListContentConfiguration)?.text == "Comments"
        })
        #expect(row.convert(row.bounds, to: list).maxY <= comments.frame.minY)
        _ = window
    }

    /// The first picture that knows its place gives it, in the post's order.
    @Test func thePicturesGiveTheirPlace() throws {
        let choosers = FakePlaceChoosers()
        _ = open(PostDraft(placeChoosers: choosers))
        #expect(try #require(choosers.made.first).choice.place?.latitude == 43.2965)
    }

    /// Back to the editor and forward again is a new screen: it starts where
    /// the author left the row.
    @Test func goingBackAndForthKeepsTheChoice() throws {
        let choosers = FakePlaceChoosers()
        let draft = PostDraft(placeChoosers: choosers)
        _ = open(draft)
        let chosen = PostPlaceChoice(place: gate, level: .city)
        try #require(choosers.made.first).choose(chosen)
        #expect(draft.placeChoice == chosen)
        _ = open(draft)
        #expect(choosers.made.count == 2 && choosers.made.last?.choice == chosen)
    }

    @Test func whatTheRowSaysIsWhatIsPublished() async throws {
        let choosers = FakePlaceChoosers()
        let composer = Composer()
        let (screen, window) = open(PostDraft(placeChoosers: choosers), composer: composer)
        let chosen = PostPlaceChoice(place: gate, level: .country)
        try #require(choosers.made.first).choose(chosen)
        let post = try #require(screen.navigationItem.rightBarButtonItems?.first)
        _ = post.target?.perform(post.action, with: post)
        post.primaryAction?.performWithSender(post, target: nil)
        for _ in 0..<3_000 {
            if await !composer.places.isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await composer.places == [chosen])
        #expect(choosers.made.first?.published == 1)
        _ = window
    }
}
