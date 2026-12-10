import FactoryKit
public import Observation
import os
import SpotModelKit
import SQLiteData
import SQLiteKit

// MARK: - SpotLibraryMatches

/// One spot's waiting matches, read from SQLite and kept live as scans and edits change them: the spot sheet's card and
/// Suggest an Edit's suggestions. Never scans or asks for access, and shows nothing while the photos may not show.
@MainActor
@Observable
public final class SpotLibraryMatches {

    // MARK: Static Properties

    private static let logger = Logger(subsystem: "com.ertembiyik.openskatemap", category: "library-match")

    // MARK: Computed Properties

    public var cards: [LibraryMatchCard] {
        guard session.phase.showsMatches, let spotID else {
            return []
        }
        // INVARIANT: The last spot's rows stay until the new spot's read lands.
        return stored.filter { $0.match.spotID == spotID }
    }

    // MARK: Properties

    public private(set) var spotID: String?

    @ObservationIgnored @Fetch private var stored = [LibraryMatchCard]()
    @ObservationIgnored private let session: LibraryMatchSession
    @ObservationIgnored private var loading: Task<Void, Never>?

    // MARK: Lifecycle

    public init(session: LibraryMatchSession) {
        self.session = session
    }

    public convenience init() {
        self.init(session: Container.shared.libraryMatchSession())
    }

    isolated deinit {
        loading?.cancel()
    }

    // MARK: Functions

    public func show(_ spotID: String) {
        guard spotID != self.spotID else {
            return
        }
        self.spotID = spotID
        let request = LibraryMatchesRequest(account: session.account, spotID: spotID)
        loading?.cancel()
        loading = Task { [weak self] in
            do {
                try await self?.$stored.load(request, scheduler: .backgroundRead)
            } catch {
                Self.logger.error("A spot's matches couldn't be read: \(String(describing: type(of: error)), privacy: .public)")
            }
        }
    }

    /// Only the cards still holding the photo the person saw: a rescan can put another photo under the same card.
    public func skip(_ shown: [LibraryMatchCard]) async {
        let current = stored
        for card in shown where current.contains(where: { $0.id == card.id && $0.match.assetID == card.match.assetID }) {
            await session.skip(card.id)
        }
    }
}
