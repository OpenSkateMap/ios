import CoreLocation
import Foundation
import os
import Photos
import Synchronization
import UIKit

extension PhotoLibrary {
    private static let logger = Logger(subsystem: "com.ertembiyik.openskatemap", category: "library-match")

    /// PhotoKit only. Nothing read here leaves the device; the caller decides what's ever sent.
    public static let live = PhotoLibrary {
        PhotoAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    } requestAccess: {
        await PhotoAccess(PHPhotoLibrary.requestAuthorization(for: .readWrite))
    } changes: { @concurrent token in
        let library = PHPhotoLibrary.shared()
        let current = archive(library.currentChangeToken)
        if let token, let changes = changes(in: library, since: token, newToken: current) {
            return changes
        }
        let assets = PHAsset.fetchAssets(with: .image, options: fetchOptions())
        return LibraryChanges(isComplete: true, assets: located(assets), deletedIDs: [], token: current)
    } assets: { @concurrent from, to in
        let options = fetchOptions()
        options.predicate = NSPredicate(
            format: "mediaType == %d AND creationDate >= %@ AND creationDate < %@",
            PHAssetMediaType.image.rawValue,
            from as NSDate,
            to as NSDate,
        )
        return located(PHAsset.fetchAssets(with: options))
    } image: { @concurrent assetID, side in
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else {
            return nil
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        // SAFETY: With `.highQualityFormat` the handler runs once.
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: targetSize(of: asset, side: side),
                contentMode: .aspectFill,
                options: options,
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    } images: { assetID, side in
        AsyncStream { continuation in
            let request = ImageRequest()
            continuation.onTermination = { _ in request.end() }
            Task { @concurrent in
                guard !request.isEnded,
                      let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else {
                    continuation.finish()
                    return
                }
                let options = PHImageRequestOptions()
                options.deliveryMode = .opportunistic
                options.resizeMode = .fast
                options.isNetworkAccessAllowed = true
                let id = PHImageManager.default().requestImage(
                    for: asset,
                    targetSize: targetSize(of: asset, side: side),
                    contentMode: .aspectFill,
                    options: options,
                ) { image, info in
                    if let image {
                        continuation.yield(image)
                    }
                    // WORKAROUND: The last call isn't marked degraded, whether it brought the image or the reason there's none.
                    if info?[PHImageResultIsDegradedKey] as? Bool != true {
                        continuation.finish()
                    }
                }
                request.started(id)
            }
        }
    } imageData: { @concurrent assetID in
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject else {
            return nil
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.version = .current
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
    } readable: { @concurrent assetIDs in
        var readable = Set<String>()
        PHAsset.fetchAssets(withLocalIdentifiers: assetIDs, options: nil).enumerateObjects { asset, _, _ in
            readable.insert(asset.localIdentifier)
        }
        return readable
    }

    private static func targetSize(of asset: PHAsset, side: CGFloat) -> CGSize {
        let scale = side / CGFloat(max(1, min(asset.pixelWidth, asset.pixelHeight)))
        return CGSize(width: CGFloat(asset.pixelWidth) * scale, height: CGFloat(asset.pixelHeight) * scale)
    }

    private static func changes(in library: PHPhotoLibrary, since archived: Data, newToken: Data?) -> LibraryChanges? {
        guard let token = unarchive(archived) else {
            return nil
        }
        do {
            var changed = Set<String>()
            var deleted = Set<String>()
            for change in try library.fetchPersistentChanges(since: token) {
                let details = try change.changeDetails(for: .asset)
                changed.formUnion(details.insertedLocalIdentifiers)
                changed.formUnion(details.updatedLocalIdentifiers)
                deleted.formUnion(details.deletedLocalIdentifiers)
            }
            changed.subtract(deleted)
            let assets = changed.isEmpty
                ? []
                : located(PHAsset.fetchAssets(withLocalIdentifiers: Array(changed), options: fetchOptions(imagesOnly: true)))
            // INVARIANT: A photo changed out of what's read (its location removed) is gone as much as a deleted one.
            deleted.formUnion(changed.subtracting(assets.map(\.id)))
            return LibraryChanges(isComplete: false, assets: assets, deletedIDs: deleted, token: newToken)
        } catch {
            // INVARIANT: An expired token or missing history: the caller reads the whole library instead.
            logger.notice("Library changes unavailable, reading every photo: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// The person's own library: not shared albums, which hold other people's photos.
    private static func fetchOptions(imagesOnly: Bool = false) -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = [.typeUserLibrary]
        if imagesOnly {
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        }
        return options
    }

    private static func located(_ assets: PHFetchResult<PHAsset>) -> [LibraryAsset] {
        var located = [LibraryAsset]()
        assets.enumerateObjects { asset, _, _ in
            guard !asset.mediaSubtypes.contains(.photoScreenshot), let location = asset.location else {
                return
            }
            located.append(LibraryAsset(
                id: asset.localIdentifier,
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                takenAt: asset.creationDate ?? location.timestamp,
            ))
        }
        return located
    }

    private static func archive(_ token: PHPersistentChangeToken) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
    }

    private static func unarchive(_ data: Data) -> PHPersistentChangeToken? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: data)
    }
}

// MARK: - ImageRequest

/// A PhotoKit image request a stream's reader may end before it starts: whichever comes second cancels it.
private final class ImageRequest: Sendable {

    // MARK: Types

    private enum State {
        case pending
        case started(PHImageRequestID)
        case ended
    }

    // MARK: Computed Properties

    var isEnded: Bool {
        state.withLock { state in
            if case .ended = state {
                return true
            }
            return false
        }
    }

    // MARK: Properties

    private let state = Mutex(State.pending)

    // MARK: Functions

    func started(_ id: PHImageRequestID) {
        let ended = state.withLock { state in
            guard case .pending = state else {
                return true
            }
            state = .started(id)
            return false
        }
        if ended {
            PHImageManager.default().cancelImageRequest(id)
        }
    }

    func end() {
        let id = state.withLock { state -> PHImageRequestID? in
            defer { state = .ended }
            guard case .started(let id) = state else {
                return nil
            }
            return id
        }
        if let id {
            PHImageManager.default().cancelImageRequest(id)
        }
    }
}

// MARK: - PhotoAccess + PHAuthorizationStatus

extension PhotoAccess {
    init(_ status: PHAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .limited: self = .limited
        case .authorized: self = .full
        case .denied, .restricted: self = .denied
        @unknown default: self = .denied
        }
    }
}
