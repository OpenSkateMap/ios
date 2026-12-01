import CustomDump
import Foundation
import SpotModelKit
import Testing
import UIKit
@testable import SpotDetailKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PhotoViewerShareTests {
    init() throws {
        try #require(Bundle.module.preferredLocalizations.first == "en", "These read SpotDetailKit's English strings")
    }

    @Test
    func `the text names the spot, then who took the photo or the clip`() {
        expectNoDifference(
            [
                PhotoViewerShare.text(spot: "Venice Ledges", credit: "Ana", isClip: false),
                PhotoViewerShare.text(spot: "Venice Ledges", credit: "Ana", isClip: true),
            ],
            ["Venice Ledges · Photo by Ana", "Venice Ledges · Video by Ana"],
        )
    }

    @Test
    func `without a credit the text is the spot's name`() {
        expectNoDifference(
            [
                PhotoViewerShare.text(spot: "Venice Ledges", credit: nil, isClip: false),
                PhotoViewerShare.text(spot: "Venice Ledges", credit: "", isClip: true),
            ],
            ["Venice Ledges", "Venice Ledges"],
        )
    }

    @Test
    func `a photo waiting for a curator is never shared, nor its spot's preview`() {
        let spot = SpotIndex(
            id: "s",
            title: "Ledges",
            kind: .street,
            condition: .skateable,
            cityID: nil,
            latitude: 0,
            longitude: 0,
            version: 1,
        )
        let pages = GalleryPhoto.pages(of: spot, photos: [], pending: ["photos/mine.jpg"])
        let cover = CoverCardView()
        cover.show(spot, photos: [], pending: ["photos/mine.jpg"], scale: 1)
        cover.pageView(at: 0)?.image = UIImage(systemName: "photo")

        expectNoDifference(pages.map(PhotoViewerShare.canShare), [false])
        #expect(cover.pageView(at: 0)?.image != nil)
        #expect(cover.publishedImage == nil)
    }

    @Test
    func `a published photo is shared`() {
        let published = GalleryPhoto(key: "photos/a.jpg", thumbhash: nil, credit: nil, addedAt: nil, clip: nil)
        let unloaded = GalleryPhoto(key: nil, thumbhash: "abc", credit: nil, addedAt: nil, clip: nil)

        expectNoDifference([published, unloaded].map(PhotoViewerShare.canShare), [true, false])
    }
}
