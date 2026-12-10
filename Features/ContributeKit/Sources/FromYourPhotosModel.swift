import FactoryKit
import LibraryMatchKit
import Observation
import SpotModelKit
import SQLiteData
import UIKit

/// Contribute's "From Your Photos": the matches waiting, once there are any, and whether only shared photos were looked at.
@MainActor
@Observable
final class FromYourPhotosModel {

    // MARK: Types

    enum Content: Equatable {
        case hidden
        /// `isLimited`: only the photos the person shared were looked at, which a note under the cards says.
        case matches([LibraryMatchCard], isLimited: Bool)
    }

    // MARK: Computed Properties

    var content: Content {
        Self.content(for: session.phase, matches: matches)
    }

    // MARK: Properties

    @ObservationIgnored @Fetch var matches: [LibraryMatchCard]

    @ObservationIgnored @Injected(\.libraryMatchSession) private var session

    // MARK: Lifecycle

    init() {
        _matches = Fetch(wrappedValue: [], LibraryMatchesRequest(account: Container.shared.libraryMatchSession().account))
    }

    // MARK: Static Functions

    /// Only once there are matches: Find My Shots lives in Suggest an Edit's Add Photos.
    static func content(for phase: LibraryMatchSession.Phase, matches: [LibraryMatchCard]) -> Content {
        guard !matches.isEmpty else {
            return .hidden
        }
        return switch phase {
        // INVARIANT: Their photos can't show without access, and before it's read (or after it narrowed) they may not be shared.
        case .unknown, .notAsked, .denied, .validating, .off: .hidden
        case .limited: .matches(matches, isLimited: true)
        case .scanning, .ready: .matches(matches, isLimited: false)
        }
    }

    // MARK: Functions

    func refresh() async {
        await session.refresh()
    }

    /// Only while the card still holds the asset the person saw: a rescan can put another photo under the same card.
    func skip(_ id: LibraryMatch.ID, assetID: String) async {
        guard matches.contains(where: { $0.id == id && $0.match.assetID == assetID && $0.match.state == .new }) else {
            return
        }
        await session.skip(id)
    }

    func editSharedPhotos(from presenter: UIViewController) async {
        await session.editSharedPhotos(from: presenter)
    }
}
