public import GRDB
public import SpotModelKit
import SQLiteData

// MARK: - LibraryMatchUse

/// Library photos an edit sends, as their matches were when the edit opened: written in the same transaction that puts
/// the edit in the outbox, so the match is used exactly when the edit will go, and its spot and day stay decided even if
/// a scan gave that slot another photo meanwhile.
public struct LibraryMatchUse: Equatable, Sendable {

    // MARK: Properties

    public let matches: [LibraryMatch]

    // MARK: Lifecycle

    public init(matches: [LibraryMatch]) {
        self.matches = matches
    }

    // MARK: Functions

    /// Only the photos the edit still holds.
    public func sending(_ assetIDs: [String]) -> LibraryMatchUse {
        LibraryMatchUse(matches: matches.filter { assetIDs.contains($0.assetID) })
    }

    public func write(_ db: Database) throws {
        let used = matches.map { match in
            var used = match
            used.state = .used
            return used
        }
        guard !used.isEmpty else {
            return
        }
        try LibraryMatch.upsert { used }.execute(db)
    }
}
