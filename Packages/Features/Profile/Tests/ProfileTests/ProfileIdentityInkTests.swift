import CoreModels
import DesignSystem
import MediaCore
import Testing
import UIKit
@testable import Profile
@testable import ProfileData

/// The type over a banner's picture — the name, the handle — in the page's
/// ink, over the page as the fade lays it on the picture (`PageFade`):
/// measured on the rendered pixels behind the type, not on the numbers.
///
/// ⚠️ The pictures are the extremes on purpose — white, black, hard 2px
/// stripes and a mid grey — and every line clears AA over each, in both
/// appearances.
@MainActor
@Suite("Profile identity ink")
struct ProfileIdentityInkTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    enum Picture: String, CaseIterable, CustomTestStringConvertible {
        case white, black, stripes, grey

        var testDescription: String { rawValue }

        func image(size: CGSize = CGSize(width: 160, height: 90)) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                switch self {
                case .white: UIColor.white.setFill()
                case .black: UIColor.black.setFill()
                case .grey: UIColor(white: 0.5, alpha: 1).setFill()
                case .stripes: UIColor.black.setFill()
                }
                context.fill(CGRect(origin: .zero, size: size))
                if self == .stripes {
                    // A busy picture: hard white/black edges every 2px.
                    UIColor.white.setFill()
                    for x in stride(from: 0, to: size.width, by: 4) {
                        context.fill(CGRect(x: x, y: 0, width: 2, height: size.height))
                    }
                }
            }
        }
    }

    private static let pictureURL = URL(string: "https://kenji.example/avatar.jpg")!

    /// Keeps each test's hidden windows alive while it measures.
    private final class WindowHosts { var windows: [UIWindow] = [] }
    private let hosts = WindowHosts()

    private func header(
        picture: UIImage?, style: UIUserInterfaceStyle = .light, width: CGFloat = 402
    ) -> ProfileHeaderView {
        let pipeline = ImagePipeline(fetcher: SilentFetcher())
        // Cached, so the picture lands synchronously in `configure`.
        if let picture { pipeline.store(picture, for: Self.pictureURL) }
        let header = ProfileHeaderView(imagePipeline: pipeline)
        // ⚠️ IN A HIDDEN WINDOW OF THE STYLE, not an override on a loose
        // view: off a window the test host reports the simulator's own
        // appearance whatever the override says, so a ".dark" case drew
        // and read the light page.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 2000))
        window.overrideUserInterfaceStyle = style
        window.addSubview(header)
        hosts.windows.append(window)
        header.chromeTopInset = 116
        header.configure(with: ProfileDisplayModel(profile: UserProfile(
            id: ProfileID("prof-1"),
            handle: "kenji.dev",
            displayName: "Kenji Tanaka",
            bio: "Building small tools for small teams.",
            avatarURL: picture == nil ? nil : Self.pictureURL,
            websiteURL: URL(string: "https://kenji.example"),
            isVerified: false,
            followerCount: .exact(4),
            followingCount: .exact(4),
            reactionCount: .exact(1_000)
        )))
        header.frame = CGRect(x: 0, y: 0, width: width, height: 1)
        header.frame.size.height = header.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        header.setNeedsLayout()
        header.layoutIfNeeded()
        return header
    }

    /// WCAG AA for every line on the picture — the handle's 15pt the
    /// stricter — over any picture, wide or portrait, in both appearances.
    @Test(arguments: Picture.allCases, [UIUserInterfaceStyle.light, .dark])
    func theTypeClearsAAOverAnyPicture(picture: Picture, style: UIUserInterfaceStyle) throws {
        for size in [CGSize(width: 160, height: 90), CGSize(width: 90, height: 160)] {
            let header = header(picture: picture.image(size: size), style: style)
            #expect(header.bannerFormat == .fade && header.debugBannerHasPicture)
            let contrast = try #require(header.debugIdentityContrast())
            #expect(contrast.name.min >= 4.5, "name \(contrast.name) over \(size)")
            #expect(contrast.handle.min >= 4.5, "handle \(contrast.handle) over \(size)")
        }
    }

    /// The page's ink whatever the picture, with no shadow under it; the
    /// handle at full strength over one, quieter on the bare page.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func theTypeWearsThePagesInk(style: UIUserInterfaceStyle) {
        for picture in Picture.allCases {
            let header = header(picture: picture.image(), style: style)
            #expect(header.debugNameInk == ProfileHeaderView.pageNameInk, "\(picture)")
            #expect(header.debugHandleInk == ProfileHeaderView.pageNameInk, "\(picture)")
            #expect(!header.debugTypeCastsShadow, "\(picture)")
        }
        let bare = header(picture: nil, style: style)
        #expect(bare.bannerFormat == .none)
        #expect(bare.debugNameInk == ProfileHeaderView.pageNameInk)
        #expect(bare.debugHandleInk == ProfileHeaderView.pageHandleInk)
    }

    /// The instrument can see a failure: the WRONG ink on a name. If this
    /// ever reads AA, the measurement has stopped measuring.
    @Test func theInstrumentSeesAFailure() throws {
        let header = header(picture: Picture.white.image())
        header.debugForceNameInk(.white)
        let contrast = try #require(header.debugIdentityContrast())
        #expect(contrast.name.min < 4.5, "name \(contrast.name)")
    }
}
