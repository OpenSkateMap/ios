public import Foundation
public import SQLiteData

/// A photo's Vision feature print, kept so a spot's photo is downloaded and printed once, and a library photo printed
/// once.
@Table("library_feature_print")
public struct LibraryFeaturePrint: Identifiable, Equatable, Sendable {

    // MARK: Nested Types

    public enum Kind: String, CaseIterable, Codable, Sendable, QueryBindable {
        /// `key` is the spot photo's key.
        case spotPhoto
        /// `key` is the asset's PhotoKit local identifier.
        case libraryPhoto
    }

    @Selection
    public struct ID: Hashable, Sendable {
        public let kind: Kind
        public let key: String

        public init(kind: Kind, key: String) {
            self.kind = kind
            self.key = key
        }
    }

    // MARK: Properties

    public let id: ID
    /// The print's 32-bit floats.
    public var vector: Data

    // MARK: Lifecycle

    public init(kind: Kind, key: String, vector: Data) {
        id = ID(kind: kind, key: key)
        self.vector = vector
    }
}
