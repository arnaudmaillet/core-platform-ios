import CoreModels
import DesignSystem
import EntityStore
import Foundation
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// THE MEDIA PAGE'S AUTHOR LINE (#3035, the owner 2026-12-19): the name over
/// one line that says who the author is to the viewer, the two centred on
/// the face, and Follow on dark glass — never "Follow back".
///
/// ```
///   (◉) Noah Brandt   ( Follow )
///       Follows you
///   (◉) Tessa Lima
///       👥 Friends
///   (◉) Rita Moreno   ( Follow )
///       @rita.moreno
/// ```
@MainActor
struct SnapAuthorContextLineTests {
    private static let width: CGFloat = 358

    private static func model(name: String, handle: String, id: String = "p1") -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID(handle), authorName: name,
            metaText: "@\(handle) · 2h", avatarURL: nil, caption: "c",
            mediaURL: URL(string: "https://example.test/\(id).mp4"), mediaKind: .video,
            thumbnailURL: nil, audioText: nil, likeCount: 0,
            cardMetrics: PostCardMetrics(reactions: 0, comments: 0), extraMedia: [], authorHandle: handle
        )
    }

    /// A line drawn for `name` as the binding draws `relation`.
    private static func line(name: String, handle: String, relation: FollowRelation?) -> SnapAuthorLineView {
        let line = SnapAuthorLineView()
        line.setAuthor(model(name: name, handle: handle), pipeline: nil)
        line.drawAuthorMark(PersonRelationMark(relation ?? .notFollowing), animated: false)
        line.drawAuthorFollow(AuthorFollowOffer(relation: relation), animated: false)
        line.drawAuthorContext(AuthorContextLine(relation: relation), animated: false)
        line.frame = CGRect(x: 0, y: 0, width: width, height: 60)
        let height = line.systemLayoutSizeFitting(
            CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        line.frame.size.height = height
        line.layoutIfNeeded()
        return line
    }

    /// The line as words: what a picture of it would show, in order.
    private static func snapshot(_ line: SnapAuthorLineView) -> String {
        let glyph = line.contextLine.debugShowsGlyph ? "👥 " : ""
        let follow = line.followButton.isHidden ? "" : "  ( \(line.followButton.content.title ?? "") )"
        return "(◉) \(line.nameLabel.name)\(follow) / \(glyph)\(line.contextLine.text ?? "")"
    }

    private static func frame(of view: UIView, in line: SnapAuthorLineView) -> CGRect {
        view.convert(view.bounds, to: line)
    }

    // MARK: - The three states

    @Test(arguments: [
        ("Noah Brandt", "noah", FollowRelation.followedBy, "(◉) Noah Brandt  ( Follow ) / Follows you"),
        ("Tessa Lima", "tessa", .mutual, "(◉) Tessa Lima / 👥 Friends"),
        ("Rita Moreno", "rita.moreno", .notFollowing, "(◉) Rita Moreno  ( Follow ) / @rita.moreno"),
    ])
    func theThreeStates(_ name: String, _ handle: String, _ relation: FollowRelation, _ expected: String) throws {
        let line = Self.line(name: name, handle: handle, relation: relation)
        #expect(Self.snapshot(line) == expected)
        // No mark after the name on this line: the line under it says it.
        #expect(!line.nameLabel.debugShowsGlyph, "the friends mark stayed after the name")
        // The two lines stacked and centred on the face.
        let face = Self.frame(of: line.avatarView, in: line)
        let name = Self.frame(of: line.nameLabel, in: line)
        let context = Self.frame(of: line.contextLine, in: line)
        #expect(name.maxY <= context.minY + 0.5, "the context line is not under the name")
        #expect(abs((name.minY + context.maxY) / 2 - face.midY) < 1, "the lines are not centred on the face")
        #expect(abs(name.minX - context.minX) < 0.5, "the lines do not start together")
        #expect(face.width == SnapAuthorLineView.Metrics.faceSide)
        if !line.followButton.isHidden {
            let follow = Self.frame(of: line.followButton, in: line)
            #expect(abs(follow.midY - face.midY) < 0.5, "Follow is not on the face's centre")
            #expect(follow.minX >= max(name.maxX, context.maxX), "a line runs under Follow")
            #expect(line.followButton.wearsDarkGlass)
        }
    }

    /// At the default text size the two lines fit beside the 36 pt face,
    /// which is why it stays 36 rather than the band's 40.
    @Test func theTwoLinesFitTheFace() {
        let line = Self.line(name: "Noah Brandt", handle: "noah", relation: .followedBy)
        let name = Self.frame(of: line.nameLabel, in: line)
        let context = Self.frame(of: line.contextLine, in: line)
        #expect(context.maxY - name.minY <= SnapAuthorLineView.Metrics.faceSide + 0.5)
        #expect(abs(line.bounds.height - SnapAuthorLineView.Metrics.faceSide) < 0.5, "the line grew past the face")
    }

    /// Both lines give way before Follow, which is never cut.
    @Test func longWordsGiveWayBeforeFollow() {
        let line = Self.line(
            name: "Maximilian Alexander von Hohenzollern the Third",
            handle: "maximilian.alexander.von.hohenzollern", relation: .notFollowing
        )
        let button = line.followButton
        #expect(button.bounds.width >= button.fittingSize(for: button.content).width - 0.5, "Follow was cut")
        #expect(line.contextLine.debugWordsAreTruncated, "the handle did not give way")
        let follow = Self.frame(of: button, in: line)
        #expect(Self.frame(of: line.nameLabel, in: line).maxX <= follow.minX)
        #expect(Self.frame(of: line.contextLine, in: line).maxX <= follow.minX)
    }

    /// VoiceOver reads one element: the name and the line.
    @Test func voiceOverReadsTheNameAndTheRelation() throws {
        let noah = Self.line(name: "Noah Brandt", handle: "noah", relation: .followedBy)
        let tessa = Self.line(name: "Tessa Lima", handle: "tessa", relation: .mutual)
        func element(_ line: SnapAuthorLineView) -> UIView? {
            line.contextLine.superview
        }
        let noahElement = try #require(element(noah))
        #expect(noahElement.isAccessibilityElement)
        #expect(noahElement.accessibilityLabel == "Noah Brandt, follows you")
        #expect(noahElement.accessibilityHint == "Opens the profile.")
        #expect(element(tessa)?.accessibilityLabel == "Tessa Lima, friend")
        #expect(!noah.nameLabel.isAccessibilityElement && !noah.contextLine.isAccessibilityElement)
    }

    // MARK: - Through the binding

    /// A relation landing late turns "@handle" into "Follows you"; following
    /// back turns it into "Friends" as "✓ Following" folds, not before.
    @Test func aFollowBackTurnsTheLineAtTheFold() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        let noah = ProfileID("noah")
        let marks = PostAuthorMarks(
            writer: ContextLineGraph(), reader: ContextLineGraph(), entities: EntityStore(), viewer: { ProfileID("me") }
        )
        let line = SnapAuthorLineView()
        line.setAuthor(Self.model(name: "Noah Brandt", handle: "noah"), pipeline: nil)
        line.frame = CGRect(x: 16, y: 40, width: Self.width, height: 40)
        window.addSubview(line)
        let clock = ManualLoadingClock()
        line.followButton.loadClock = clock.clock
        marks.bind(line, to: noah, offersFollow: true)
        line.layoutIfNeeded()
        #expect(line.contextLine.text == "@noah", "the handle is not the line while the relation loads")

        marks.store.setRelation(.followedBy, for: noah)
        #expect(line.contextLine.text == "Follows you")
        #expect(line.followButton.content.title == "Follow", "the line's Follow says Follow back")
        line.layoutIfNeeded()

        marks.store.setRelation(.mutual, for: noah)
        #expect(line.followButton.isConfirming, "no \"✓ Following\" on screen")
        #expect(line.contextLine.text == "Follows you", "Friends landed before the fold")
        clock.advance(AuthorFollowButton.confirmationDuration + 0.1)
        #expect(line.followButton.isHidden, "Follow never folded")
        #expect(line.contextLine.text == "Friends", "Follows you never became Friends")
        #expect(line.contextLine.debugShowsGlyph)
        #expect(line.contextLine.superview?.accessibilityLabel == "Noah Brandt, friend")
    }
}

/// A graph with no answers: the tests set the relation themselves.
@MainActor
private final class ContextLineGraph: SocialGraphReading, SocialGraphWriting {
    func followRelation(to profileID: ProfileID) async throws -> FollowRelation { throw URLError(.resourceUnavailable) }
    func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {}
    func follow(_ profileID: ProfileID) async throws -> FollowOutcome { .following }
    func withdrawFollowRequest(to profileID: ProfileID) async throws {}
}
