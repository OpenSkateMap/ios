public import Foundation
import GRDB
import os
public import SpotModelKit
public import SQLiteData
import UIKit

// MARK: - LibraryMatchEngine

/// Scans the photo library for shots taken at spots, off the main actor, and is the only writer of the match tables.
/// Every read and write names the account; one scan at a time: a new one waits for the one it replaces to stop, and
/// `reset()` cancels and clears for an ended account.
public actor LibraryMatchEngine {

    // MARK: Types

    public enum Outcome: Equatable, Sendable {
        case scanned
        /// Replaced by a newer scan, or the account ended.
        case cancelled
        case failed
    }

    /// A spot's photos as stored, read in one snapshot: whole when its details are as new as the index, or it has none.
    struct Gallery: Equatable, Sendable {
        var keys: [String]
        var isWhole: Bool
    }

    /// What a look at some candidates found: their matches, and the prints made on the way, kept with them.
    private struct Evaluation {
        var matches = [LibraryMatch]()
        var prints = [LibraryFeaturePrint]()
    }

    /// The photos of the spots a scan looks at, and the prints of those that could be loaded.
    private struct SpotPhotos {
        var galleries = [String: Gallery]()
        var prints = [String: FeaturePrint]()
        var made = [LibraryFeaturePrint]()

        /// Nil while the gallery can't be compared whole: nothing is dropped against part of it.
        func prints(of spotID: String) -> [FeaturePrint]? {
            guard let gallery = galleries[spotID] else {
                return []
            }
            let found = gallery.keys.compactMap { prints[$0] }
            return gallery.isWhole && found.count == gallery.keys.count ? found : nil
        }

        func digest(of spotID: String) -> String {
            prints(of: spotID) == nil
                ? LibraryMatch.unchecked
                : LibraryMatcher.photosDigest(galleries[spotID]?.keys ?? [])
        }

        func isStale(_ match: LibraryMatch) -> Bool {
            match.spotPhotos == LibraryMatch.unchecked || match.spotPhotos != digest(of: match.spotID)
        }

        mutating func add(_ print: FeaturePrint?, for key: String) {
            guard let print else {
                return
            }
            prints[key] = print
            made.append(LibraryFeaturePrint(kind: .spotPhoto, key: key, vector: print.data))
        }
    }

    /// What one scan writes, in one transaction with the cursor it read up to.
    private struct Result {
        let account: String
        let changes: LibraryChanges
        /// The spot and day groups looked at again; nil when the whole library was read.
        let affected: Set<LibraryMatch.ID>?
        let found: Evaluation
        let spotPrints: [LibraryFeaturePrint]
        let scan: LibraryScan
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
    /// A scan waits for it: what a reset deletes is never written again by a scan that started after it.
    private var resetting: Task<Void, any Error>?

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

    /// One read, so a spot's index version, photo count and stored photos agree: a spot with no photos has none whatever
    /// details are left, and details older than the index aren't its gallery yet.
    static func galleries(ofSpots spotIDs: [String], _ db: Database) throws -> [String: Gallery] {
        let index = try SpotIndex.where { $0.id.in(spotIDs) }
            .select { ($0.id, $0.version, $0.photoCount, $0.coverKey) }
            .fetchAll(db)
        let details = try Dictionary(
            SpotDetail.where { $0.id.in(spotIDs) }.select { ($0.id, $0.version) }.fetchAll(db),
            uniquingKeysWith: { first, _ in first },
        )
        var photos = [String: Set<String>]()
        let stored = try SpotPhoto.where { $0.spotID.in(spotIDs) }.select { ($0.spotID, $0.key) }.fetchAll(db)
        for (spotID, key) in stored {
            photos[spotID, default: []].insert(key)
        }
        var galleries = [String: Gallery]()
        for (id, version, photoCount, cover) in index {
            guard photoCount > 0 else {
                galleries[id] = Gallery(keys: [], isWhole: true)
                continue
            }
            let keys = photos[id, default: []].union(cover.map { [$0] } ?? [])
            galleries[id] = Gallery(keys: keys.sorted(), isWhole: (details[id] ?? -1) >= version)
        }
        return galleries
    }

    private static func waitingGalleries(of account: String, _ db: Database) throws -> [String: Gallery] {
        let spotIDs = try LibraryMatch.where { $0.account.eq(account) && $0.state.eq(LibraryMatchState.new) }
            .select(\.spotID)
            .fetchAll(db)
        return try galleries(ofSpots: Array(Set(spotIDs)), db)
    }

    // MARK: Functions

    /// Looks at what changed since the account's last scan (everything when the account or access changed, or
    /// a spot moved or went), at the photos near spots added since, with every spot and day it touches and every waiting match whose spot's photos changed looked at again
    /// whole. With limited access, waiting matches the person no longer shares go first. `onProgress` hears 0 once that's
    /// done, then the share of candidate photos looked at, up to 1.
    public func scan(account: String,
                     isLimited: Bool,
                     onProgress: @escaping @Sendable (Double) -> Void = { _ in }) async -> Outcome {
        while let resetting {
            _ = try? await resetting.value
            if self.resetting == resetting {
                self.resetting = nil
            }
        }
        let replaced = running
        replaced?.cancel()
        let task = Task { [generation] in
            _ = await replaced?.value
            guard !Task.isCancelled else {
                return Outcome.cancelled
            }
            return await self.pass(account: account, isLimited: isLimited, generation: generation, onProgress: onProgress)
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

    /// Cancels the scan, then clears every row, whichever account it's for; throws when they couldn't be deleted.
    public func reset() async throws {
        generation += 1
        let scan = running
        running = nil
        let task = Task { [database] in
            scan?.cancel()
            _ = await scan?.value
            try await database.write { db in
                try LibraryMatch.delete().execute(db)
                try LibraryScan.delete().execute(db)
                try LibraryFeaturePrint.delete().execute(db)
            }
        }
        resetting = task
        defer {
            if resetting == task {
                resetting = nil
            }
        }
        do {
            try await task.value
        } catch {
            Self.logger.error("Clearing library matches failed: \(String(describing: type(of: error)), privacy: .public)")
            throw error
        }
    }

    public func setState(_ state: LibraryMatchState, ofMatch id: LibraryMatch.ID, account: String) async {
        do {
            try await database.write { db in
                try LibraryMatch.where { $0.id.eq(id) && $0.account.eq(account) }
                    .update { $0.state = #bind(state) }
                    .execute(db)
            }
        } catch {
            Self.logger.error("A library match change failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// The account's matches of these photos, whatever their state.
    public func matches(assetIDs: [String], account: String) async -> [LibraryMatch] {
        do {
            return try await database.read { db in
                try LibraryMatch.where { $0.account.eq(account) && $0.assetID.in(assetIDs) }.fetchAll(db)
            }
        } catch {
            Self.logger.error("Library matches couldn't be read: \(String(describing: type(of: error)), privacy: .public)")
            return []
        }
    }

    /// Yields once they're first read, then each time the photos of a spot with one of the account's waiting matches
    /// change (a sync, details fetched); not when the matches themselves do, which the scans write.
    public nonisolated func spotPhotoChanges(account: String) -> AsyncStream<Void> {
        let observation = ValueObservation.tracking { db in try Self.waitingGalleries(of: account, db) }.removeDuplicates()
        return AsyncStream { [database] continuation in
            let watching = Task {
                do {
                    var previous: [String: Gallery]?
                    for try await galleries in observation.values(in: database) {
                        defer { previous = galleries }
                        if galleries.contains(where: { id, gallery in previous?[id].map { $0 != gallery } ?? false })
                            || previous == nil {
                            continuation.yield()
                        }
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
    private nonisolated func pass(account: String,
                                  isLimited: Bool,
                                  generation: Int,
                                  onProgress: @Sendable (Double) -> Void) async -> Outcome {
        do {
            if isLimited {
                try await keepShared(account: account, generation: generation)
            }
            onProgress(0)
            let (last, spots) = try await database.read { db in
                let last = try LibraryScan.find(LibraryScan.rowID).fetchOne(db)
                let spots = try SpotIndex.publicStanding
                    .select { ($0.id, $0.latitude, $0.longitude, $0.kind) }
                    .fetchAll(db)
                    .map { SpotPoint(id: $0, latitude: $1, longitude: $2, kind: $3) }
                return (last, spots)
            }
            let resumed = last.flatMap { $0.account == account && $0.isLimited == isLimited ? $0 : nil }
            let added = resumed.flatMap { LibraryMatcher.added(to: $0.spotsDigest, in: spots) }
            let changes = await library.changes(added == nil ? nil : resumed?.changeToken)
            try Task.checkCancellation()
            let locator = LibraryMatcher.Locator(spots)
            let (stored, decided) = try await database.read { db in
                let rows = try LibraryMatch.where { $0.account.eq(account) }.fetchAll(db)
                return (rows, Set(rows.filter { $0.state != .new }.map(\.id)))
            }
            let waiting = stored.filter { $0.state == .new }
            let changed = Set(changes.assets.map(\.id)).union(changes.deletedIDs)
            var delta = LibraryMatcher.candidates(among: changes.assets, near: locator, calendar: calendar)
            var lookedAt = changed
            if !changes.isComplete, let added, !added.isEmpty {
                let near = try await candidates(nearAdded: added, to: spots, locator: locator)
                delta += near
                lookedAt.formUnion(near.map(\.asset.id))
            }
            let spotPhotos = try await photos(ofSpots: Set(delta.map(\.spot.id) + waiting.map(\.spotID)))
            let affected: Set<LibraryMatch.ID>?
            let candidates: [LibraryMatcher.Candidate]
            if changes.isComplete {
                affected = nil
                candidates = delta
            } else {
                let pairs = Set(delta.map { LibraryMatch.id(spotID: $0.spot.id, day: $0.day) })
                    .union(stored.filter { lookedAt.contains($0.assetID) }.map(\.id))
                    .union(waiting.filter(spotPhotos.isStale).map(\.id))
                affected = pairs
                candidates = try await wholeGroups(pairs, from: stored + delta.map(\.asLooseMatch), near: locator)
            }
            let found = try await evaluate(
                candidates.filter { !decided.contains(LibraryMatch.id(spotID: $0.spot.id, day: $0.day)) },
                account: account,
                against: spotPhotos,
                reprinting: changes.isComplete ? nil : changed,
                onProgress: onProgress,
            )
            let scan = LibraryScan(
                account: account,
                changeToken: changes.token,
                isLimited: isLimited,
                spotsDigest: LibraryMatcher.digest(of: spots),
                scannedAt: now(),
            )
            try await save(
                Result(
                    account: account,
                    changes: changes,
                    affected: affected,
                    found: found,
                    spotPrints: spotPhotos.made,
                    scan: scan,
                ),
                generation: generation,
            )
            return .scanned
        } catch is CancellationError {
            return .cancelled
        } catch {
            Self.logger.error("A library scan failed: \(String(describing: type(of: error)), privacy: .public)")
            return .failed
        }
    }

    /// The photos near spots added since the last scan, each at its nearest spot now and at the one it had before, which
    /// may lose it. The library is listed whole, but only these are looked at again.
    private nonisolated func candidates(nearAdded added: [SpotPoint],
                                        to spots: [SpotPoint],
                                        locator: LibraryMatcher.Locator) async throws -> [LibraryMatcher.Candidate] {
        let addedIDs = Set(added.map(\.id))
        let addedLocator = LibraryMatcher.Locator(added)
        let assets = await library.changes(nil).assets.filter { addedLocator.nearest(to: $0) != nil }
        try Task.checkCancellation()
        let before = LibraryMatcher.Locator(spots.filter { !addedIDs.contains($0.id) })
        return LibraryMatcher.candidates(among: assets, near: locator, calendar: calendar)
            + LibraryMatcher.candidates(among: assets, near: before, calendar: calendar)
    }

    /// Every photo of those spots and days, changed or not, so each group's best is chosen from all of them again; each
    /// day is read once.
    private nonisolated func wholeGroups(_ pairs: Set<LibraryMatch.ID>,
                                         from known: [LibraryMatch],
                                         near locator: LibraryMatcher.Locator) async throws -> [LibraryMatcher.Candidate] {
        var days = [String: Date]()
        for match in known where pairs.contains(match.id) {
            days[match.day] = match.takenAt
        }
        var found = [LibraryMatcher.Candidate]()
        for (_, takenAt) in days.sorted(by: { $0.key < $1.key }) {
            try Task.checkCancellation()
            guard let day = calendar.dateInterval(of: .day, for: takenAt) else {
                continue
            }
            found += LibraryMatcher.candidates(among: await library.assets(day.start, day.end), near: locator, calendar: calendar)
                .filter { pairs.contains(LibraryMatch.id(spotID: $0.spot.id, day: $0.day)) }
        }
        return found
    }

    /// With limited access: the waiting matches whose photo the person no longer shares go, and the next read is whole,
    /// so one shared again comes back.
    private func keepShared(account: String, generation: Int) async throws {
        let assetIDs = try await database.read { db in
            try LibraryMatch.where { $0.account.eq(account) && $0.state.eq(LibraryMatchState.new) }.select(\.assetID).fetchAll(db)
        }
        let unshared = Set(assetIDs).subtracting(await library.readable(assetIDs))
        guard !unshared.isEmpty else {
            return
        }
        try Task.checkCancellation()
        guard generation == self.generation else {
            throw CancellationError()
        }
        try await database.write { db in
            try LibraryMatch
                .where { $0.account.eq(account) && $0.state.eq(LibraryMatchState.new) && $0.assetID.in(Array(unshared)) }
                .delete()
                .execute(db)
            try LibraryScan.delete().execute(db)
        }
    }

    /// Their galleries, after asking for the details of spots whose stored photos are missing or older than the index;
    /// each photo printed once and kept (downloaded through the image pipeline, at most a few at a time).
    private nonisolated func photos(ofSpots spotIDs: Set<String>) async throws -> SpotPhotos {
        let ids = Array(spotIDs)
        guard !ids.isEmpty else {
            return SpotPhotos()
        }
        let outdated = try await database.read { db in
            try Self.galleries(ofSpots: ids, db).filter { !$0.value.isWhole }.map(\.key)
        }
        if !outdated.isEmpty {
            await spotDetails.load(outdated.sorted())
            try Task.checkCancellation()
        }
        var photos = SpotPhotos()
        photos.galleries = try await database.read { db in try Self.galleries(ofSpots: ids, db) }
        let keys = Set(photos.galleries.values.filter(\.isWhole).flatMap(\.keys))
        let cached = try await database.read { db in
            try LibraryFeaturePrint.where { $0.id.kind.eq(LibraryFeaturePrint.Kind.spotPhoto) && $0.id.key.in(Array(keys)) }
                .fetchAll(db)
        }
        for row in cached {
            photos.prints[row.id.key] = FeaturePrint(data: row.vector)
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
        // INVARIANT: A cancelled download adds no print, like a photo that can't load; throw before those are kept.
        try Task.checkCancellation()
        return photos
    }

    /// Scores the candidates, drops those already on their spot, and keeps the best per spot and day. A print kept for a
    /// photo in `reprinting` (all of them when nil) is made again: the photo may have been edited.
    private nonisolated func evaluate(_ candidates: [LibraryMatcher.Candidate],
                                      account: String,
                                      against spotPhotos: SpotPhotos,
                                      reprinting: Set<String>?,
                                      onProgress: (Double) -> Void) async throws -> Evaluation {
        let reusable = candidates.map(\.asset.id).filter { reprinting?.contains($0) == false }
        let cached = try await database.read { db in
            try LibraryFeaturePrint.where { $0.id.kind.eq(LibraryFeaturePrint.Kind.libraryPhoto) && $0.id.key.in(reusable) }
                .fetchAll(db)
        }
        var prints = Dictionary(
            cached.map { ($0.id.key, FeaturePrint(data: $0.vector)) },
            uniquingKeysWith: { first, _ in first },
        )
        var evaluation = Evaluation()
        var scored = [LibraryMatcher.Scored]()
        for (index, candidate) in candidates.enumerated() {
            try Task.checkCancellation()
            let assetID = candidate.asset.id
            let needsPrint = prints[assetID] == nil && spotPhotos.prints(of: candidate.spot.id)?.isEmpty == false
            let (analysis, print) = await look(at: assetID, printing: needsPrint)
            if let print {
                prints[assetID] = print
                evaluation.prints.append(LibraryFeaturePrint(kind: .libraryPhoto, key: assetID, vector: print.data))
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
            spotPrints: Dictionary(uniqueKeysWithValues: spotIDs.map { ($0, spotPhotos.prints(of: $0) ?? []) }),
        )
        evaluation.matches = LibraryMatcher.best(
            of: kept,
            account: account,
            spotPhotos: Dictionary(uniqueKeysWithValues: spotIDs.map { ($0, spotPhotos.digest(of: $0)) }),
        )
        return evaluation
    }

    /// Nothing seen when the photo has no local thumbnail or Vision fails (the simulator has no model to run it): the match
    /// then rests on place and date alone, and isn't compared with the spot's photos.
    private nonisolated func look(at assetID: String, printing: Bool) async -> (ImageAnalysis, FeaturePrint?) {
        guard let image = await library.image(assetID, Self.thumbnailSide) else {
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

    /// One transaction with the cursor: another account's rows go; the groups looked at again (every one, after a whole
    /// read) lose their waiting matches to what was found; skipped and used groups stay as the person left them.
    private func save(_ result: Result, generation: Int) async throws {
        try Task.checkCancellation()
        guard generation == self.generation else {
            throw CancellationError()
        }
        let account = result.account
        let changed = Array(Set(result.changes.assets.map(\.id)).union(result.changes.deletedIDs))
        try await database.write { db in
            try LibraryMatch.where { $0.account.neq(account) }.delete().execute(db)
            if result.changes.isComplete {
                try LibraryFeaturePrint.where { $0.id.kind.eq(LibraryFeaturePrint.Kind.libraryPhoto) }.delete().execute(db)
            } else if !changed.isEmpty {
                try LibraryFeaturePrint
                    .where { $0.id.kind.eq(LibraryFeaturePrint.Kind.libraryPhoto) && $0.id.key.in(changed) }
                    .delete()
                    .execute(db)
            }
            let waiting = LibraryMatch.where { $0.account.eq(account) && $0.state.eq(LibraryMatchState.new) }
            if let affected = result.affected {
                try waiting.where { $0.id.in(Array(affected)) }.delete().execute(db)
            } else {
                try waiting.delete().execute(db)
            }
            let decided = try Set(
                LibraryMatch.where { $0.account.eq(account) && $0.state.neq(LibraryMatchState.new) }.select(\.id).fetchAll(db)
            )
            let rows = result.found.matches.filter { !decided.contains($0.id) }
            if !rows.isEmpty {
                try LibraryMatch.upsert { rows }.execute(db)
            }
            let prints = result.found.prints + result.spotPrints
            if !prints.isEmpty {
                try LibraryFeaturePrint.upsert { prints }.execute(db)
            }
            try LibraryScan.upsert { result.scan }.execute(db)
        }
    }
}

// MARK: - LibraryMatcher.Candidate + Loose Match

extension LibraryMatcher.Candidate {
    /// Enough of a match to name its spot and day.
    fileprivate var asLooseMatch: LibraryMatch {
        LibraryMatch(
            account: "",
            assetID: asset.id,
            spotID: spot.id,
            day: day,
            takenAt: asset.takenAt,
            distanceMeters: distanceMeters,
            score: 0,
        )
    }
}
