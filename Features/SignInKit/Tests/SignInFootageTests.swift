import CustomDump
import Testing
import UIKit
@testable import SignInKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SignInFootageTests {

    // MARK: Static Properties

    private static let footage = SignInFootage(
        phone: cut("phone", aspect: 9 / 16),
        padCuts: [cut("landscape", aspect: 4 / 3), cut("portrait", aspect: 3 / 4)],
    )

    // MARK: Static Functions

    private static func cut(_ name: String, aspect: CGFloat) -> SignInFootage.Cut {
        SignInFootage.Cut(video: URL(filePath: "/\(name).mp4"), poster: UIImage(), aspect: aspect)
    }

    private static func name(filling size: CGSize, idiom: UIUserInterfaceIdiom) -> String {
        footage.cut(filling: size, traits: UITraitCollection { $0.userInterfaceIdiom = idiom }).video.deletingPathExtension()
            .lastPathComponent
    }

    // MARK: Functions

    @Test
    func `an iPad window gets the cut nearest its shape`() {
        expectNoDifference(Self.name(filling: CGSize(width: 1376, height: 1032), idiom: .pad), "landscape")
        expectNoDifference(Self.name(filling: CGSize(width: 834, height: 1210), idiom: .pad), "portrait")
        expectNoDifference(Self.name(filling: CGSize(width: 375, height: 1032), idiom: .pad), "phone")
    }

    @Test
    func `an unfolded phone uses the cut nearest its window shape`() {
        let traits = UITraitCollection {
            $0.userInterfaceIdiom = .phone
            $0.horizontalSizeClass = .regular
            $0.verticalSizeClass = .regular
        }
        let wide = Self.footage.cut(filling: CGSize(width: 951, height: 669), traits: traits)
        let tall = Self.footage.cut(filling: CGSize(width: 669, height: 951), traits: traits)
        expectNoDifference(wide.video.lastPathComponent, "landscape.mp4")
        expectNoDifference(tall.video.lastPathComponent, "portrait.mp4")
    }

    @Test
    func `a compact iPhone keeps the phone's cut, and an iPad without its cuts falls back to it`() {
        expectNoDifference(Self.name(filling: CGSize(width: 874, height: 402), idiom: .phone), "phone")
        let phoneOnly = SignInFootage(phone: Self.cut("phone", aspect: 9 / 16))
        let pad = UITraitCollection { $0.userInterfaceIdiom = .pad }
        let cut = phoneOnly.cut(filling: CGSize(width: 1376, height: 1032), traits: pad)
        expectNoDifference(cut.video.lastPathComponent, "phone.mp4")
    }
}
