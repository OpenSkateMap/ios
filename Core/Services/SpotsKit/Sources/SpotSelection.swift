public import Observation

@MainActor
@Observable
public final class SpotSelection {

    // MARK: Types

    /// Suggest an Edit, asked for with the spot.
    public struct EditRequest: Equatable, Sendable {
        public var spotID: String
        /// Photos from the person's library the edit starts with, by PhotoKit local identifier.
        public var libraryPhotoIDs: [String]

        public init(spotID: String, libraryPhotoIDs: [String] = []) {
            self.spotID = spotID
            self.libraryPhotoIDs = libraryPhotoIDs
        }
    }

    // MARK: Properties

    /// Another spot drops an edit asked for this one.
    public var spotID: String? {
        didSet {
            if let editRequest, editRequest.spotID != spotID {
                self.editRequest = nil
            }
        }
    }

    /// The sheet opens it once that spot's page has loaded; every explicit open replaces it.
    public var editRequest: EditRequest?

    // MARK: Lifecycle

    public init(spotID: String? = nil) {
        self.spotID = spotID
    }
}
