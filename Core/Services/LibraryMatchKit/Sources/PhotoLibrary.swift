public import Foundation
public import UIKit

// MARK: - PhotoLibrary

/// The person's photo library, read on this device only.
public struct PhotoLibrary: Sendable {
    /// Reading it never asks.
    public var access: @Sendable () -> PhotoAccess
    /// Shows the system's prompt when it hasn't been answered.
    public var requestAccess: @Sendable () async -> PhotoAccess
    /// Photos with a location: all of them without a token (or when it expired), else those added or changed since.
    public var changes: @Sendable (_ since: Data?) async -> LibraryChanges
    /// Photos with a location taken in `from..<to`, to look at one day of shooting again.
    public var assets: @Sendable (_ from: Date, _ to: Date) async -> [LibraryAsset]
    /// The asset's image about `side` pixels on its shorter edge, from this device only: nothing when only iCloud has it.
    public var image: @Sendable (_ assetID: String, _ side: CGFloat) async -> UIImage?
    /// The asset's image to show: what the device has at once, then about `side` pixels on its shorter edge, downloaded
    /// from iCloud when it has to be. Ends after the sharp one, or when that can't be had.
    public var images: @Sendable (_ assetID: String, _ side: CGFloat) -> AsyncStream<UIImage>
    /// The asset's original bytes, for the photo intake to prepare like a picked file.
    public var imageData: @Sendable (_ assetID: String) async -> Data?
    /// Those of the assets the app can read now: with limited access, only the photos the person shares.
    public var readable: @Sendable (_ assetIDs: [String]) async -> Set<String>

    public init(access: @escaping @Sendable () -> PhotoAccess,
                requestAccess: @escaping @Sendable () async -> PhotoAccess,
                changes: @escaping @Sendable (_ since: Data?) async -> LibraryChanges,
                assets: @escaping @Sendable (_ from: Date, _ to: Date) async -> [LibraryAsset],
                image: @escaping @Sendable (_ assetID: String, _ side: CGFloat) async -> UIImage?,
                images: @escaping @Sendable (_ assetID: String, _ side: CGFloat) -> AsyncStream<UIImage>,
                imageData: @escaping @Sendable (_ assetID: String) async -> Data?,
                readable: @escaping @Sendable (_ assetIDs: [String]) async -> Set<String>) {
        self.access = access
        self.requestAccess = requestAccess
        self.changes = changes
        self.assets = assets
        self.image = image
        self.images = images
        self.imageData = imageData
        self.readable = readable
    }
}

extension PhotoLibrary {
    public static let preview = PhotoLibrary {
        .notDetermined
    } requestAccess: {
        .denied
    } changes: { _ in
        LibraryChanges(isComplete: true, assets: [], deletedIDs: [], token: nil)
    } assets: { _, _ in
        []
    } image: { _, _ in
        nil
    } images: { _, _ in
        AsyncStream { $0.finish() }
    } imageData: { _ in
        nil
    } readable: { _ in
        []
    }
}

// MARK: - PhotoAccess

public enum PhotoAccess: Equatable, Sendable {
    case notDetermined
    /// Denied, or restricted by the device's owner.
    case denied
    /// Only the photos the person chose to share.
    case limited
    case full
}

// MARK: - LibraryAsset

public struct LibraryAsset: Equatable, Sendable {
    public var id: String
    public var latitude: Double
    public var longitude: Double
    public var takenAt: Date

    public init(id: String, latitude: Double, longitude: Double, takenAt: Date) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.takenAt = takenAt
    }
}

// MARK: - LibraryChanges

public struct LibraryChanges: Equatable, Sendable {
    /// Every photo with a location rather than what changed: matches it doesn't find again are gone.
    public var isComplete: Bool
    public var assets: [LibraryAsset]
    /// Deleted, or changed so it no longer counts: its location removed, or no longer an image of the person's own.
    public var deletedIDs: Set<String>
    /// Taken before reading, so what changes meanwhile shows up next time.
    public var token: Data?

    public init(isComplete: Bool, assets: [LibraryAsset], deletedIDs: Set<String>, token: Data?) {
        self.isComplete = isComplete
        self.assets = assets
        self.deletedIDs = deletedIDs
        self.token = token
    }
}
