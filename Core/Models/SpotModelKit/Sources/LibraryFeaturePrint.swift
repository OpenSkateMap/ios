public import Foundation
public import SQLiteData

/// A photo's Vision feature print, kept so a spot's photo is downloaded and printed once, and a library photo printed
/// once: `photo:<key>` for a spot's photo, `asset:<local identifier>` for a library photo.
@Table("library_feature_print")
public struct LibraryFeaturePrint: Identifiable, Equatable, Sendable {
    public let id: String
    /// The print's 32-bit floats.
    public var vector: Data

    public init(id: String, vector: Data) {
        self.id = id
        self.vector = vector
    }

    public static func id(photoKey: String) -> String {
        "photo:\(photoKey)"
    }

    public static func id(assetID: String) -> String {
        "asset:\(assetID)"
    }
}
