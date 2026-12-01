import AppLinkKit
import ComponentKit
import FactoryKit
import UIKit

// MARK: - YourSpotRows

/// Your Spots' rows wherever they show, on the tab and in full: the cell, Retry, discard, the way back, a pending row's
/// review timeline, the swipe that discards, and what a tap opens.
@MainActor
final class YourSpotRows {

    // MARK: Properties

    private(set) lazy var registration = UICollectionView.CellRegistration<YourSpotCell, YourSpot.ID> { [weak self] cell, _, id in
        guard let self, let spot = spot(id) else {
            return
        }
        cell.configure(with: spot, showsBadge: showsBadge(spot))
        cell.onRetry = { [weak self] in self?.retry(id) }
        cell.onWayBack = { [weak self] action in self?.goBack(action) }
    }

    private let model: ContributeModel
    private let showsBadge: (YourSpot) -> Bool
    private let spot: (YourSpot.ID) -> YourSpot?
    private weak var host: UIViewController?
    @Injected(\.appLinkOpener) private var links
    /// Lazy: the app binds it after the tabs are made.
    @LazyInjected(\.spotEditOpener) private var openSpotEdit

    // MARK: Lifecycle

    /// `spot` finds a row's spot as the host shows it; `showsBadge` drops what a group already says.
    init(model: ContributeModel,
         host: UIViewController,
         showsBadge: @escaping (YourSpot) -> Bool,
         spot: @escaping (YourSpot.ID) -> YourSpot?) {
        self.model = model
        self.host = host
        self.showsBadge = showsBadge
        self.spot = spot
    }

    // MARK: Static Functions

    static func showRefreshFailure() {
        ToastView.showFailure(
            ContributeKitStrings.Contribute.RefreshFailed.title,
            subtitle: ContributeKitStrings.Contribute.RefreshFailed.message,
        )
    }

    // MARK: Functions

    /// Only an unsent entry that isn't uploading can be discarded.
    func swipeActions(for id: YourSpot.ID) -> UISwipeActionsConfiguration? {
        guard let spot = spot(id), spot.isUnsent, spot.badge != .sending else {
            return nil
        }
        let discard = UIContextualAction(
            style: .destructive,
            title: ContributeKitStrings.Contribute.YourSpots.discard,
        ) { [weak self] _, _, done in
            self?.discard(id)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [discard])
    }

    /// A published row opens its spot; a pending one its review timeline.
    func shouldSelect(_ id: YourSpot.ID) -> Bool {
        spot(id).map { $0.spotID != nil || $0.badge == .pending } ?? false
    }

    func select(_ id: YourSpot.ID) {
        guard let spot = spot(id) else {
            return
        }
        if let spotID = spot.spotID {
            links.open(.spot(id: spotID))
        } else if spot.badge == .pending {
            showTimeline(of: spot)
        }
    }

    func startNewSpot() {
        host?.present(NewSpotSheetController(), animated: true)
    }

    private func retry(_ id: YourSpot.ID) {
        Task { [model] in
            if await !model.retry(id) {
                ToastView.showFailure(ContributeKitStrings.Contribute.YourSpots.retryFailed)
            }
        }
    }

    private func discard(_ id: YourSpot.ID) {
        Task { [model] in
            switch await model.discard(id) {
            case .done:
                break

            case .alreadySending:
                ToastView.showFailure(
                    ContributeKitStrings.Contribute.YourSpots.DiscardFailed.title,
                    subtitle: ContributeKitStrings.Contribute.YourSpots.DiscardFailed.sending,
                )

            case .failed:
                ToastView.showFailure(ContributeKitStrings.Contribute.YourSpots.DiscardFailed.title)
            }
        }
    }

    private func goBack(_ action: YourSpot.WayBack.Action) {
        switch action {
        case .newSpot: startNewSpot()
        case .suggestEdit(let spotID): openSpotEdit?(spotID)
        case .addPhotos(let spots):
            if let spot = spots.first {
                openSpotEdit?(spot.id)
            }
        }
    }

    private func showTimeline(of spot: YourSpot) {
        let sheet = OptionSheetViewController(
            title: spot.title,
            message: nil,
            content: ReviewTimelineView(
                isEdit: spot.isEdit,
                stage: .withReviewers,
                typicalWait: YourSpotGroup.typicalWait(hours: model.typicalReviewHours),
            ),
            tint: nil,
            confirmTitle: ContributeKitStrings.ReviewTimeline.close,
        ) { }
        host?.present(sheet, animated: true)
    }
}
