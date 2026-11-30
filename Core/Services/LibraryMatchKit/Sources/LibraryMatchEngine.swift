public import Foundation
import GRDB
import os
public import SpotModelKit
public import SQLiteData
import UIKit

// MARK: - LibraryMatchEngine

/// Scans the photo library for shots taken at spots, off the main actor, and is the only writer of the match tables.
/// One scan at a time: a new one replaces the one under way; `reset()` cancels and clears for an ended account.
public actor LibraryMatchEngine {

    // MARK: Types

    public enum Outcome: Equatable, Sendable {
        case scanned
        /// Replaced by a newer scan, or the account ended.
        case cancelled
        case failed
    }

    /// What a look at some candidates found: their matches, and the prints made on the way, kept with them.
    private struct Evaluation {
        var matches = [LibraryMatch]()
        var prints = [LibraryFeaturePrint]()
    }

    /// The photos of the spots a scan looks at, and the prints of those that could be loaded.
    private struct SpotPhotos {
        var keys = [String: [String]]()
        var prints = [String: FeaturePrint]()
        var made = [LibraryFeaturePrint]()

        func prints(of spotID: String) -> [FeaturePrint] {
            keys[spotID, default: []].compactMap { prints[$0] }
        }

        /// Only the keys compared: one that couldn't be loaded leaves the digest different, so it's tried again.
        func digest(of spotID: String) -> String {
            LibraryMatcher.photosDigest(keys[spotID, default: []].filter { prints[$0] != nil })
        }

        mutating func add(_ print: FeaturePrint?, for key: String) {
            guard let print else {
                return
            }
            prints[key] = print
            made.append(LibraryFeaturePrint(id: LibraryFeaturePrint.id(photoKey: key), vector: print.data))
        }
    }

    // MARK: Static Properties

    private static let logger = Logger(subsystem: "com.ertembiyik.openskatemap", category: "library-match")
    /// Classification and the feature print share it; the print compares best with the spots' 1080 px variants at this.
    private static let thumbnailSide: CGFloat = 512
    private static let downloadsAtOnce = 4

    // MARK: Properties

    private let database: any DatabaseWriter
    private let library: PhotoLibrary
    private let classifier: ImageClassifier
    private let spotImages: SpotPhotoImages
    private let spotDetails: SpotDetailsLoader
    private let now: @Sendable () -> Date
    private let calendar: Calendar
    /// Moves on every `reset()`: a scan that began before it writes nothing.
    private var generation = 0
    private var running: Task<Outcome, Never>?

    // MARK: Lifecycle

    public init(database: any DatabaseWriter,
                library: PhotoLibrary,
                classifier: ImageClassifier,
                spotImages: SpotPhotoImages = .none,
                spotDetails: SpotDetailsLoader = .none,
                now: @escaping @Sendable () -> Date = Date.init,
                calendar: Calendar = .current) {
        self.database = database
        self.library = library
        self.classifier = classifier
        self.spotImages = spotImages
        self.spotDetails = spotDetails
        self.now = now
        self.calendar = calendar
    }

    // MARK: Static Functions

    /// The photo keys of the spots with waiting matches: the stored details' photos and the index's cover.
    static func photoKeys(ofSpots spotIDs: [String], _ db: Database) throws -> [String: [String]] {
        var keys = [String: Set<String>]()
        let photos = try SpotPhoto.where { $0.spotID.in(spotIDs) }.select { ($0.spotID, $0.key) }.fetchAll(db)
        for (spotID, key) in photos {
            keys[spotID, default: []].insert(key)
        }
        let covers = try SpotIndex.where { $0.id.in(spotIDs) }.select { ($0.id, $0.coverKey) }.fetchAll(db)
        for (spotID, cover) in covers {
            if let cover {
                keys[spotID, default: []].insert(cover)
            }
        }
        return keys.mapValues { $0.sorted() }
    }

    private static func waitingSpotPhotos(_ db: Database) throws -> [String: [String]] {
        let spotIDs = try LibraryMatch.where { $0.state.eq(LibraryMatchState.new) }.select(\.spotID).fetchAll(db)
        return try photoKeys(ofSpots: Array(Set(spotIDs)), db)
    }

    // MARK: Functions

    /// Looks at what changed since the last scan (everything when access, or the spots, changed since), then at the
    /// waiting matches whose spot's photos changed since they were checked; `onProgress` hears the share of candidate
    /// photos looked at so far, from 0 to 1.
    public func scan(isLimited: Bool, onProgress: @escaping @Sendable (Double) -> Void = { _ in }) async -> Outcome {
        running?.cancel()
        let task = Task { [generation] in
            await self.pass(isLimited: isLimited, generation: generation, onProgress: onProgress)
        }
        running = task
        let outcome = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if running == task {
            running = nil
        }
        return outcome
    }

    public func reset() async {
        generation += 1
        let scan = running
        scan?.cancel()
        _ = await scan?.value
        do {
            try await database.write { db in
                try LibraryMatch.delete().execute(db)
                try LibraryScan.delete().execute(db)
                try LibraryFeaturePrint.delete().execute(db)
            }
        } catch {
            Self.logger.error("Clearing library matches failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    public func setState(_ state: LibraryMatchState, ofMatch id: LibraryMatch.ID) async {
        await write { db in
            try LibraryMatch.find(id).update { $0.state = #bind(state) }.execute(db)
        }
    }

    /// The photos went out with an edit: their matches leave the tab for good.
    public func markUsed(assetIDs: [String]) async {
        guard !assetIDs.isEmpty else {
            return
        }
        await write { db in
            try LibraryMatch.where { $0.assetID.in(assetIDs) }.update { $0.state = #bind(LibraryMatchState.used) }.execute(db)
        }
    }

    /// Yields the photos of the spots with waiting matches as first read, then each time they change (a sync, details
    /// fetched).
    public nonisolated func spotPhotoChanges() -> AsyncStream<Void> {
        let observation = ValueObservation.tracking { db in try Self.waitingSpotPhotos(db) }.removeDuplicates()
        return AsyncStream { [database] continuation in
            let watching = Task {
                do {
                    for try await _ in observation.values(in: database) {
                        continuation.yield()
                    }
                } catch {
                    Self.logger
                        .notice("Spot photos stopped being watched: \(String(describing: type(of: error)), privacy: .public)")
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in watching.cancel() }
        }
    }

    @concurrent
    private nonisolated func pass(isLimited: Bool, generation: Int, onProgress: @Sendable (Double) -> Void) async -> Outcome {
        do {
            let (last, spots) = try await database.read { db in
                let last = try LibraryScan.find(LibraryScan.rowID).fetchOne(db)
                let spots = try SpotIndex
                    .where { !$0.isPrivate && $0.condition.neq(SpotCondition.demolished) }
                    .select { ($0.id, $0.latitude, $0.longitude, $0.kind) }
                    .fetchAll(db)
                    .map { SpotPoint(id: $0, latitude: $1, longitude: $2, kind: $3) }
                return (last, spots)
            }
            let digest = LibraryMatcher.digest(of: spots)
            let since = last.flatMap { $0.isLimited == isLimited && $0.spotsDigest == digest ? $0.changeToken : nil }
            let changes = await library.changes(since)
            try Task.checkCancellation()
            try await forgetPrints(of: changes)
            let locator = LibraryMatcher.Locator(spots)
            let candidates = LibraryMatcher.candidates(among: changes.assets, near: locator, calendar: calendar)
            let waiting = try await database.read { db in
                try LibraryMatch.where { $0.state.eq(LibraryMatchState.new) }.fetchAll(db)
            }
            let spotPhotos = try await photos(ofSpots: Set(candidates.map(\.spot.id) + waiting.map(\.spotID)))
            onProgress(0)
            let found = try await evaluate(candidates, against: spotPhotos) { onProgress($0) }
            let scan = LibraryScan(changeToken: changes.token, isLimited: isLimited, spotsDigest: digest, scannedAt: now())
            try await save(found, spotPhotos: spotPhotos.made, from: changes, scan: scan, generation: generation)
            try await recheck(waitingAfter: changes, against: spotPhotos, locator: locator, generation: generation)
            return .scanned
        } catch is CancellationError {
            return .cancelled
        } catch {
            Self.logger.error("A library scan failed: \(String(describing: type(of: error)), privacy: .public)")
            return .failed
        }
    }

    /// A photo read again may have been edited; one deleted is gone. A complete read can't say which, so it forgets all.
    private nonisolated func forgetPrints(of changes: LibraryChanges) async throws {
        let ids = (changes.assets.map(\.id) + changes.deletedIDs).map(LibraryFeaturePrint.id(assetID:))
        try await database.write { db in
            if changes.isComplete {
                try LibraryFeaturePrint.where { $0.id.like("asset:%") }.delete().execute(db)
            } else if !ids.isEmpty {
                try LibraryFeaturePrint.where { $0.id.in(ids) }.delete().execute(db)
            }
        }
    }

    /// Their photo keys, after asking for the details of spots whose stored photos are missing or older than the index;
    /// each photo printed once and kept (downloaded through the image pipeline, at most a few at a time).
    private nonisolated func photos(ofSpots spotIDs: Set<String>) async throws -> SpotPhotos {
        let ids = Array(spotIDs)
        guard !ids.isEmpty else {
            return SpotPhotos()
        }
        let outdated = try await database.read { db in
            let stored = try Dictionary(
                SpotDetail.where { $0.id.in(ids) }.select { ($0.id, $0.version) }.fetchAll(db),
                uniquingKeysWith: { first, _ in first },
            )
            return try SpotIndex.where { $0.id.in(ids) && $0.photoCount.gt(0) }
                .select { ($0.id, $0.version) }
                .fetchAll(db)
                .filter { id, version in (stored[id] ?? -1) < version }
                .map(\.0)
        }
        if !outdated.isEmpty {
            await spotDetails.load(outdated)
            try Task.checkCancellation()
        }
        var photos = SpotPhotos()
        photos.keys = try await database.read { db in try Self.photoKeys(ofSpots: ids, db) }
        let keys = Set(photos.keys.values.joined())
        let cached = try await database.read { db in
            try LibraryFeaturePrint.where { $0.id.in(keys.map(LibraryFeaturePrint.id(photoKey:))) }.fetchAll(db)
        }
        for row in cached {
            photos.prints[String(row.id.dropFirst("photo:".count))] = FeaturePrint(data: row.vector)
        }
        let missing = keys.filter { photos.prints[$0] == nil }.sorted()
        try await withThrowingTaskGroup(of: (String, FeaturePrint?).self) { group in
            var started = 0
            for key in missing {
                if started >= Self.downloadsAtOnce, let (done, print) = try await group.next() {
                    photos.add(print, for: done)
                }
                group.addTask { [spotImages, classifier] in
                    try Task.checkCancellation()
                    guard let image = await spotImages.image(key) else {
                        return (key, nil)
                    }
                    return (key, try? await classifier.featurePrint(image))
                }
                started += 1
            }
            for try await (done, print) in group {
                photos.add(print, for: done)
            }
        }
        return photos
    }

    /// Scores the candidates, drops those already on their spot, and keeps the best per spot and day.
    private nonisolated func evaluate(_ candidates: [LibraryMatcher.Candidate],
                                      against spotPhotos: SpotPhotos,
                                      onProgress: (Double) -> Void = { _ in }) async throws -> Evaluation {
        let assetIDs = candidates.map { LibraryFeaturePrint.id(assetID: $0.asset.id) }
        let cached = try await database.read { db in
            try LibraryFeaturePrint.where { $0.id.in(assetIDs) }.fetchAll(db)
        }
        var prints = Dictionary(
            cached.map { (String($0.id.dropFirst("asset:".count)), FeaturePrint(data: $0.vector)) },
            uniquingKeysWith: { first, _ in first },
        )
        var evaluation = Evaluation()
        var scored = [LibraryMatcher.Scored]()
        for (index, candidate) in candidates.enumerated() {
            try Task.checkCancellation()
            let assetID = candidate.asset.id
            let needsPrint = prints[assetID] == nil && !spotPhotos.prints(of: candidate.spot.id).isEmpty
            let (analysis, print) = await look(at: assetID, printing: needsPrint)
            if let print {
                prints[assetID] = print
                evaluation.prints.append(LibraryFeaturePrint(id: LibraryFeaturePrint.id(assetID: assetID), vector: print.data))
            }
            if let score = LibraryMatcher.score(analysis, for: candidate, now: now()) {
                scored.append(LibraryMatcher.Scored(candidate: candidate, score: score))
            }
            onProgress(Double(index + 1) / Double(candidates.count))
        }
        let spotIDs = Set(candidates.map(\.spot.id))
        let kept = LibraryMatcher.withoutSpotPhotos(
            scored,
            prints: prints,
            spotPrints: Dictionary(uniqueKeysWithValues: spotIDs.map { ($0, spotPhotos.prints(of: $0)) }),
        )
        evaluation.matches = LibraryMatcher.best(
            of: kept,
            spotPhotos: Dictionary(uniqueKeysWithValues: spotIDs.map { ($0, spotPhotos.digest(of: $0)) }),
        )
        return evaluation
    }

    /// Nothing seen when the photo has no local thumbnail or Vision fails (the simulator has no model to run it): the match
    /// then rests on place and date alone, and isn't compared with the spot's photos.
    private nonisolated func look(at assetID: String, printing: Bool) async -> (ImageAnalysis, FeaturePrint?) {
        guard let image = await library.image(assetID, Self.thumbnailSide, false) else {
            return (ImageAnalysis(), nil)
        }
        let analysis: ImageAnalysis
        do {
            analysis = try await classifier.analyze(image)
        } catch {
            Self.logger.notice("A photo couldn't be classified: \(String(describing: error), privacy: .public)")
            analysis = ImageAnalysis()
        }
        return (analysis, printing ? try? await classifier.featurePrint(image) : nil)
    }

    /// Waiting matches whose spot's photos changed since they were checked: their day at that spot is looked at again,
    /// so the next best photo of the day takes the place of one that's on the spot now, or the match goes.
    private nonisolated func recheck(waitingAfter _: LibraryChanges,
                                     against spotPhotos: SpotPhotos,
                                     locator: LibraryMatcher.Locator,
                                     generation: Int) async throws {
        let stale = try await database.read { db in
            try LibraryMatch.where { $0.state.eq(LibraryMatchState.new) }.fetchAll(db)
        }
        .filter { $0.spotPhotos != spotPhotos.digest(of: $0.spotID) }
        guard !stale.isEmpty else {
            return
        }
        var evaluation = Evaluation()
        for match in stale {
            try Task.checkCancellation()
            guard let day = calendar.dateInterval(of: .day, for: match.takenAt) else {
                continue
            }
            let candidates = LibraryMatcher.candidates(
                among: await library.assets(day.start, day.end),
                near: locator,
                calendar: calendar,
            )
            .filter { $0.spot.id == match.spotID && $0.day == match.day }
            let found = try await evaluate(candidates, against: spotPhotos)
            evaluation.matches += found.matches
            evaluation.prints += found.prints
        }
        try await replace(stale.map(\.id), with: evaluation, generation: generation)
    }

    /// A complete read replaces every waiting match; a partial one replaces those of the photos it read again or lost.
    /// Skipped and used matches stay, and keep their spot and day from coming back.
    private func save(_ found: Evaluation,
                      spotPhotos: [LibraryFeaturePrint],
                      from changes: LibraryChanges,
                      scan: LibraryScan,
                      generation: Int) async throws {
        guard generation == self.generation else {
            return
        }
        let prints = found.prints + spotPhotos
        try await database.write { db in
            if changes.isComplete {
                try LibraryMatch.where { $0.state.eq(LibraryMatchState.new) }.delete().execute(db)
            } else {
                let gone = Array(changes.deletedIDs) + changes.assets.map(\.id)
                if !gone.isEmpty {
                    try LibraryMatch.where { $0.state.eq(LibraryMatchState.new) && $0.assetID.in(gone) }.delete().execute(db)
                }
            }
            let stored = try Dictionary(
                LibraryMatch.where { $0.id.in(found.matches.map(\.id)) }.fetchAll(db).map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first },
            )
            let rows = found.matches.filter { match in
                stored[match.id].map { $0.state == .new && $0.score < match.score } ?? true
            }
            if !rows.isEmpty {
                try LibraryMatch.upsert { rows }.execute(db)
            }
            if !prints.isEmpty {
                try LibraryFeaturePrint.upsert { prints }.execute(db)
            }
            try LibraryScan.upsert { scan }.execute(db)
        }
    }

    /// Only matches still waiting are replaced: one skipped or used meanwhile stays as the person left it.
    private func replace(_ ids: [LibraryMatch.ID], with found: Evaluation, generation: Int) async throws {
        guard generation == self.generation else {
            return
        }
        try await database.write { db in
            let decided = try Set(
                LibraryMatch.where { $0.id.in(ids) && $0.state.neq(LibraryMatchState.new) }.select(\.id).fetchAll(db)
            )
            try LibraryMatch.where { $0.id.in(ids) && $0.state.eq(LibraryMatchState.new) }.delete().execute(db)
            let rows = found.matches.filter { !decided.contains($0.id) }
            if !rows.isEmpty {
                try LibraryMatch.upsert { rows }.execute(db)
            }
            if !found.prints.isEmpty {
                try LibraryFeaturePrint.upsert { found.prints }.execute(db)
            }
        }
    }

    private func write(_ change: @escaping @Sendable (Database) throws -> Void) async {
        do {
            try await database.write(change)
        } catch {
            Self.logger.error("A library match change failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }
}
