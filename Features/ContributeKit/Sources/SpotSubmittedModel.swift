import ContributionsKit
import CoreLocation
import FactoryKit
import Foundation
import Observation
import os
import SpotModelKit
import SQLiteData
import SQLiteKit

@MainActor
@Observable
final class SpotSubmittedModel {

    // MARK: Static Properties

    private static let logger = Logger(subsystem: "com.ertembiyik.openskatemap", category: "contribute")

    // MARK: Computed Properties

    /// How long curators usually take, once the server knows.
    var typicalWait: String? {
        YourSpotGroup.typicalWait(hours: contributor.stats?.typicalReviewHours)
    }

    /// Where a new spot puts the level once it's on the map; nothing for an edit or before the stats load.
    var progressLine: String? {
        guard showsTimeline, !isEdit else {
            return nil
        }
        return Self.progressLine(stats: contributor.stats, photos: photoCount)
    }

    /// Only what a curator or the spot's owner reviews gets the timeline.
    var showsTimeline: Bool {
        isReviewed && collection == nil
    }

    // MARK: Properties

    let title: String
    let location: NewSpotForm.Location
    let collection: String?
    let isEdit: Bool
    let isReviewed: Bool
    let editedSpotID: String?
    let photoCount: Int

    @ObservationIgnored @Fetch var status: SubmittedSpotStatus
    /// The nearest public spots without a photo around the one just sent, which never counts itself.
    @ObservationIgnored @Fetch var nextSpots: [NearYou.Spot]

    @ObservationIgnored private let nextSpotsRequest: NextSpotsRequest

    @ObservationIgnored @Injected(\.contributorSession) private var contributor

    // MARK: Lifecycle

    init(id: String,
         title: String,
         location: NewSpotForm.Location,
         isEdit: Bool,
         isReviewed: Bool,
         collection: String? = nil,
         editedSpotID: String? = nil,
         photoCount: Int = 0) {
        self.title = title
        self.location = location
        self.isEdit = isEdit
        self.isReviewed = isReviewed
        self.collection = collection
        self.editedSpotID = editedSpotID
        self.photoCount = photoCount
        _status = Fetch(wrappedValue: .sending, SubmittedSpotStatusRequest(id: id))
        nextSpotsRequest = NextSpotsRequest(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            submissionID: id,
            editedSpotID: editedSpotID,
        )
        _nextSpots = Fetch(wrappedValue: [])
    }

    // MARK: Static Functions

    /// What a new spot earns once a curator puts it on the map: 25, 5 a photo up to three, and 10 for being the spot's
    /// first photos. An edit's depend on what's already yours on the spot, so it gets no line.
    static func progressLine(stats: ContributorStats?, photos: Int) -> String? {
        guard let stats else {
            return nil
        }
        let points = ContributionPoints.self
        let earned = points.newSpot + min(photos, points.photosPerSpot) * points.photo + (photos > 0 ? points.firstPhotos : 0)
        let left = stats.nextLevelPoints - stats.points - earned
        let strings = ContributeKitStrings.SpotSubmitted.Progress.self
        return left > 0 ? strings.toNext(left, stats.level + 1) : strings.levelUp(stats.level + 1)
    }

    // MARK: Functions

    /// Distances are from the spot just sent: "around here" is around it.
    func loadNextSpots() async {
        do {
            try await $nextSpots.load(nextSpotsRequest, scheduler: .backgroundRead)
        } catch {
            Self.logger.error("Next spots couldn't load: \(String(describing: type(of: error)), privacy: .public)")
        }
    }
}
