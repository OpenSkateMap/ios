import Foundation
import SpotModelKit

struct GalleryPhoto: Equatable {

    // MARK: Properties

    let key: String?
    let thumbhash: String?
    let credit: String?
    let addedAt: Date?
    let clip: SpotClip?
    /// The person's own photo waiting for a curator: shown to them alone, after the spot's.
    var isPending = false

    // MARK: Static Functions

    static func pages(of spot: SpotIndex, photos: [SpotPhoto], pending: [String] = []) -> [GalleryPhoto] {
        let cover = spot.coverKey.flatMap { key in photos.first { $0.key == key } }
        let first = spot.coverKey != nil || spot.coverThumbhash != nil
            ? [GalleryPhoto(
                key: spot.coverKey,
                thumbhash: spot.coverThumbhash,
                credit: cover?.credit,
                addedAt: cover?.createdAt,
                clip: cover?.clip,
            )]
            : []
        let rest = photos.filter { spot.coverKey == nil || $0.key != spot.coverKey }
            .map { GalleryPhoto(key: $0.key, thumbhash: $0.thumbhash, credit: $0.credit, addedAt: $0.createdAt, clip: $0.clip) }
        let published = Set(photos.map(\.key) + [spot.coverKey].compactMap(\.self))
        let mine = pending.filter { !published.contains($0) }.map {
            GalleryPhoto(key: $0, thumbhash: nil, credit: nil, addedAt: nil, clip: nil, isPending: true)
        }
        return first + rest + mine
    }
}
