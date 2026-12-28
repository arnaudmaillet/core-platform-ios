import CoreModels
import DesignSystem
import HeroPage
import MediaCore
import PostGrid
import Testing
import UIKit
@testable import Profile
@testable import ProfileData

/// The profile's full-width banner melting into the page (#3210): its place,
/// its climb and notch, its ink, and the name readable over the worst
/// pictures — a black one on a white page, a white one on a black page — at
/// rest, pulled down and at the notch.
@MainActor
struct ProfileBannerFadeTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    private static let pictureURL = URL(string: "https://kenji.example/banner.jpg")!
    private static let chrome: CGFloat = 107

    /// Keeps a test's hidden windows alive while it measures.
    private final class WindowHosts { var windows: [UIWindow] = [] }
    private let hosts = WindowHosts()

    private func picture(_ white: CGFloat, size: CGSize = CGSize(width: 90, height: 160)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: white, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    /// In a hidden window of the style and text size, as
    /// `ProfileIdentityInkTests`: off a window neither override is heard.
    private func header(
        picture: UIImage?, style: UIUserInterfaceStyle = .light,
        width: CGFloat = 440, textSize: UIContentSizeCategory = .large, own: Bool = false,
        bio: String = "Building small tools for small teams.",
        banner: URL? = ProfileBannerFadeTests.pictureURL
    ) throws -> ProfileHeaderView {
        let pipeline = ImagePipeline(fetcher: SilentFetcher())
        if let picture { pipeline.store(picture, for: Self.pictureURL) }
        let header = ProfileHeaderView(imagePipeline: pipeline)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 2000))
        window.overrideUserInterfaceStyle = style
        window.traitOverrides.preferredContentSizeCategory = textSize
        window.addSubview(header)
        hosts.windows.append(window)
        header.chromeTopInset = Self.chrome
        if own { header.setTrailingCornerAccessory(UIView(), side: ProfileEditCornerButton.side) }
        header.configure(with: HeroHeaderContent(
            title: "Kenji Tanaka", subtitle: "@kenji.dev", bio: bio,
            websiteText: "kenji.example", websiteURL: URL(string: "https://kenji.example"),
            counterValues: ["41", "12", "3.5K"], bannerImageURL: banner
        ))
        header.frame = CGRect(x: 0, y: 0, width: width, height: 1)
        header.frame.size.height = header.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        header.anchorBanner(toViewportTop: window.topAnchor)
        window.layoutIfNeeded()
        window.layoutIfNeeded()
        return header
    }

    /// The page moved by `travelled`, as the screen moves its header.
    private func move(_ header: ProfileHeaderView, by travelled: CGFloat) {
        header.frame.origin.y = -travelled
        header.setTravelled(travelled)
        header.superview?.layoutIfNeeded()
    }

    /// The same place, to a hundredth of a point: two layouts that give the
    /// same picture can differ by a rounding (6e-14 pt on iOS 26.2).
    private func expectSame(
        _ one: CGRect, _ other: CGRect, _ at: String = "", sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let apart = [
            one.minX - other.minX, one.minY - other.minY, one.width - other.width, one.height - other.height
        ].map(abs).max() ?? 0
        #expect(apart < 0.01, "\(one) and \(other) \(at)", sourceLocation: sourceLocation)
    }

    private func expectSame(
        _ one: PageFade.Span?, _ other: PageFade.Span?, _ at: String = "",
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let one = try #require(one, sourceLocation: sourceLocation)
        let other = try #require(other, sourceLocation: sourceLocation)
        #expect(
            abs(one.start - other.start) < 0.01 && abs(one.foot - other.foot) < 0.01,
            "\(one) and \(other) \(at)", sourceLocation: sourceLocation
        )
    }

    // MARK: - Its place

    /// Edge to edge from the screen's top to 44 pt under the avatar, whose
    /// midline stands at 35 % of the screen; the identity's two halves around
    /// the line between them; ✎ on the bar's margin.
    @Test(arguments: [CGFloat(440), 402, 375, 320], [false, true])
    func theBannerIsFullWidthBehindTheIdentity(width: CGFloat, own: Bool) throws {
        let header = try header(picture: picture(0.5), width: width, own: own)
        #expect(header.bannerFormat == .fade && !header.debugBannerIsHidden)
        let banner = header.debugBannerFrame, avatar = header.debugAvatarFrame
        #expect(abs(banner.minX) < 0.01 && abs(banner.minY) < 0.01 && abs(banner.width - width) < 0.01)
        #expect(abs(banner.maxY - avatar.maxY - 44) < 0.5)
        let screen = try #require(header.window?.screen.bounds.height)
        #expect(abs(avatar.midY - ((screen * 0.35).rounded() - 6)) < 0.5, "\(avatar) on \(screen) pt")
        #expect(header.debugHandleFrame.maxY <= header.debugStatsFrame.minY + 4)
        #expect(header.debugNameFrame.minX > avatar.maxX)
        if own {
            let edit = try #require(header.trailingCornerAccessory?.frame)
            #expect(abs(edit.maxX - (width - HeroHeaderView.marginLine(forWidth: width))) < 0.5, "✎ at \(edit)")
            #expect(edit.maxY < header.debugStatsFrame.minY + 4, "✎ over the counters: \(edit)")
        }
    }

    /// A portrait picture takes the same place as a wide one, and a longer bio
    /// moves neither.
    @Test func neitherThePictureNorTheBioMovesTheBanner() throws {
        let wide = try header(picture: picture(0.5, size: CGSize(width: 160, height: 90)), bio: "Hi.")
        let long = String(repeating: "Building small tools for small teams. ", count: 4)
        let portrait = try header(picture: picture(0.5), bio: long)
        #expect(portrait.bannerFormat == .fade)
        expectSame(portrait.debugBannerFrame, wide.debugBannerFrame)
        try expectSame(portrait.debugBannerPageFade, wide.debugBannerPageFade)
        #expect(portrait.debugTrayFrame.maxY > wide.debugTrayFrame.maxY)
    }

    /// The banner holds the screen's top while the page climbs — its foot rides
    /// up with the page — and reaches it when the page is pulled down. Past
    /// the bar it goes with the page.
    @Test func theBannerCoversTheScreensTop() throws {
        let header = try header(picture: picture(0.5))
        let notch = try #require(header.avatarDetent)
        let foot = header.debugBannerFrame.maxY
        for travelled in [-90, 0, 40, notch] {
            move(header, by: travelled)
            let banner = header.debugBannerFrame.offsetBy(dx: 0, dy: -travelled)
            #expect(abs(banner.minY) < 0.5, "travelled \(travelled): \(banner)")
            #expect(abs(header.debugBannerFrame.maxY - foot) < 0.5, "the foot moved at \(travelled)")
            #expect(header.debugBannerPictureCover.minY - travelled <= 0.5, "a bare top at \(travelled)")
        }
        let hold = header.debugAvatarFrame.minY - header.chromeTopInset
        move(header, by: hold + 40)
        #expect(abs(header.debugBannerFrame.minY - hold) < 0.5, "the banner kept holding past the bar")
    }

    /// The notch: the avatar's top 40 pt under the bar.
    @Test func theNotchLeavesTheAvatarUnderTheBar() throws {
        let header = try header(picture: picture(0.5))
        let notch = try #require(header.avatarDetent)
        #expect(abs(header.debugAvatarFrame.minY - notch - header.chromeTopInset - 40) < 0.5)
    }

    /// A catching detent stops a release that crosses it, however hard; one
    /// that started past it is left to the others.
    @Test func aReleaseCrossingTheNotchStopsOnIt() {
        let detents: [CGFloat] = [0, 128, 411]
        #expect(ScrollDetents.snapped(target: 326, detents: detents, from: 80, catching: [128]) == 128)
        #expect(ScrollDetents.snapped(target: 20, detents: detents, from: 300, catching: [128]) == 128)
        #expect(ScrollDetents.snapped(target: 326, detents: detents, from: 170, catching: [128]) == 411)
        #expect(ScrollDetents.snapped(target: 326, detents: detents) == 411)
    }

    /// Every frame of a pull is one zoom: the fade and the type stay where
    /// they are in the page, and the picture covers the stretched banner.
    @Test func aPullDownOnlyZoomsThePicture() throws {
        let header = try header(picture: picture(0.5))
        let fade = try #require(header.debugBannerPageFade)
        let name = header.debugNameFrame
        for pull in stride(from: CGFloat(3), through: 180, by: 9) {
            move(header, by: -pull)
            let banner = header.debugBannerFrame, cover = header.debugBannerPictureCover
            #expect(abs(banner.minY + pull) < 0.5, "pull \(pull): \(banner)")
            #expect(cover.minY <= banner.minY + 0.5 && cover.maxY >= banner.maxY - 0.5, "pull \(pull): \(cover)")
            try expectSame(header.debugBannerPageFade, fade, "pull \(pull)")
            expectSame(header.debugNameFrame, name, "pull \(pull)")
        }
    }

    // MARK: - Its ink

    /// The name and the handle at 4.5:1 or more over a black and a white
    /// picture, wherever the page stands, on every width and at both ends of
    /// the text sizes.
    @Test(arguments: [CGFloat(440), 402, 375, 320], [UIUserInterfaceStyle.light, .dark])
    func theNameIsReadable(width: CGFloat, style: UIUserInterfaceStyle) throws {
        for (textSize, white, own) in [UIContentSizeCategory.large, TextSizeCeiling.maximum].flatMap({ size in
            [(size, CGFloat(0), false), (size, 1, false), (size, 0, true), (size, 1, true)]
        }) {
            let header = try header(picture: picture(white), style: style, width: width, textSize: textSize, own: own)
            #expect(header.debugNameInk == .label && header.debugHandleInk == .label)
            #expect(!header.debugTypeCastsShadow)
            let notch = try #require(header.avatarDetent)
            for (place, travelled) in [("rest", 0), ("pulled", -90), ("notch", notch)] {
                move(header, by: travelled)
                let contrast = try #require(header.debugIdentityContrast())
                let at = "\(place), \(width) pt, picture \(white), \(textSize.rawValue), own \(own)"
                #expect(contrast.name.min >= 4.5, "name \(contrast.name) \(at)")
                let fade = try #require(header.debugBannerPageFade)
                // ⚠️ On the viewer's own profile at 320 pt and the largest
                // text, ✎ wraps the name and the handle lands ON the counters.
                // What is under it there is a digit, not the picture.
                if header.debugHandleFrame.maxY <= header.debugStatsFrame.minY + 4 {
                    #expect(contrast.handle.min >= 4.5, "handle \(contrast.handle) \(at)")
                } else {
                    #expect(width == 320 && textSize == TextSizeCeiling.maximum && own, "\(at)")
                    #expect(fade.opacity(at: header.debugHandleFrame.minY) >= PageFade.leastOpacityAtType)
                }
                #expect(fade.opacity(at: header.debugNameFrame.minY) >= PageFade.leastOpacityAtType - 0.001, "\(at)")
            }
        }
    }

    /// The counters' captions, the lightest type on the fade, lose little of
    /// what they have on the bare page.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func theCaptionsHardlyLose(style: UIUserInterfaceStyle) throws {
        func caption(_ header: ProfileHeaderView) throws -> CGFloat {
            try #require(header.debugBodyContrast()?.first { $0.0 == "caption" }).1.min
        }
        let page = try caption(header(picture: nil, style: style, banner: nil))
        let worst = try header(picture: picture(style == .light ? 0 : 1), style: style)
        let notch = try #require(worst.avatarDetent)
        for travelled in [0, -90, notch] {
            move(worst, by: travelled)
            let measured = try caption(worst)
            #expect(measured >= page - 0.5, "\(measured) over the fade, \(page) on the page")
        }
    }

    // MARK: - Without a picture

    /// Loading, or failed: the grey melts as the picture will, so the picture
    /// arrives with no change of shape; and the type's ink does not change.
    @Test func theLoadingGreyMeltsToo() throws {
        let header = try header(picture: nil)
        #expect(header.bannerFormat == .fade && !header.debugBannerHasPicture)
        let loading = try #require(header.debugBannerPageFade)
        #expect(header.debugHandleInk == .label && header.debugNameInk == .label)
        let loaded = try self.header(picture: picture(0.5))
        try expectSame(loaded.debugBannerPageFade, loading)
        expectSame(header.debugBannerFrame, loaded.debugBannerFrame)
    }

    /// A profile with no picture has no banner at all: the identity block
    /// starts under the chrome, with nothing drawn above it and no notch.
    @Test func noPictureMeansNoBanner() throws {
        let bare = try header(picture: nil, banner: nil)
        #expect(bare.bannerFormat == .none && bare.debugBannerIsHidden)
        #expect(bare.debugBannerPageFade == nil)
        #expect(abs(bare.debugAvatarFrame.minY - (bare.chromeTopInset + 12)) < 0.5)
        #expect(bare.debugNameInk == ProfileHeaderView.pageNameInk)
        #expect(bare.debugHandleInk == ProfileHeaderView.pageHandleInk)
        #expect(bare.avatarDetent == nil)
        #expect(try bare.bounds.height < header(picture: picture(0.5)).bounds.height)
    }
}
