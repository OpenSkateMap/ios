import Foundation

/// The line Share sends beside the page: the spot, then who took the photo or clip.
enum PhotoViewerShare {

    // MARK: Static Functions

    /// A photo waiting for a curator is only its sender's to see, so it's never a link's preview.
    static func canShare(_ photo: GalleryPhoto) -> Bool {
        photo.key != nil && !photo.isPending
    }

    static func text(spot: String, credit: String?, isClip: Bool) -> String {
        guard let credit, !credit.isEmpty else {
            return spot
        }
        return isClip
            ? SpotDetailKitStrings.PhotoViewer.Share.videoText(spot, credit)
            : SpotDetailKitStrings.PhotoViewer.Share.photoText(spot, credit)
    }
}
