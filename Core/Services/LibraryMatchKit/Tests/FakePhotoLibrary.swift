import Foundation
import Synchronization
import UIKit
@testable import LibraryMatchKit

// MARK: - FakePhotoLibrary

/// A photo library in memory with Vision's answers set by hand. Each change bumps a version, which a token names, so a
/// read since a token returns what was added or deleted after it.
final class FakePhotoLibrary: Sendable {

    // MARK: Types

    struct State {
        var access = PhotoAccess.notDetermined
        /// What the system's prompt answers.
        var answer = PhotoAccess.full
        var prompts = 0
        var version = 0
        var assets = [String: (asset: LibraryAsset, version: Int)]()
        /// Changed photos that no longer count (their location removed), by the version that changed them.
        var unlocated = [String: Int]()
        /// With limited access, the photos the person shares; nil shares them all.
        var shared: Set<String>?
        var deleted = [String: Int]()
        var analyses = [String: ImageAnalysis]()
        /// By the image's owner: an asset id, or `photo:<key>` for a spot's photo.
        var prints = [String: FeaturePrint]()
        var spotPhotoImages = [String: UIImage]()
        var downloads = [String]()
        var images = [String: UIImage]()
        var owners = [ObjectIdentifier: String]()
        var reads = [String]()
        /// The library photos Vision looked at, in order.
        var analyzed = [String]()
        var expiresTokens = false
        var holdsRead = false
        /// The held read stays held when its scan is cancelled, until `releaseReads()`.
        var holdIgnoresCancellation = false
        var heldReads = [UUID: CheckedContinuation<Void, Never>]()
        var cancelledReads = Set<UUID>()

        func isShared(_ asset: LibraryAsset) -> Bool {
            shared?.contains(asset.id) != false
        }
    }

    // MARK: Computed Properties

    var reads: [String] {
        state.withLock(\.reads)
    }

    var analyzed: [String] {
        state.withLock(\.analyzed)
    }

    /// The spot photos downloaded, in order.
    var downloads: [String] {
        state.withLock(\.downloads)
    }

    var spotImages: SpotPhotoImages {
        SpotPhotoImages { [self] key in
            state.withLock { state in
                state.downloads.append(key)
                return state.spotPhotoImages[key]
            }
        }
    }

    var prompts: Int {
        state.withLock(\.prompts)
    }

    var library: PhotoLibrary {
        PhotoLibrary { [self] in
            state.withLock(\.access)
        } requestAccess: { [self] in
            state.withLock { state in
                if state.access == .notDetermined {
                    state.prompts += 1
                    state.access = state.answer
                }
                return state.access
            }
        } changes: { [self] token in
            let (holds, ignoresCancellation) = state.withLock { state in
                defer { state.holdsRead = false }
                return (state.holdsRead, state.holdIgnoresCancellation)
            }
            if holds {
                await hold(ignoringCancellation: ignoresCancellation)
                guard !Task.isCancelled else {
                    return LibraryChanges(isComplete: false, assets: [], deletedIDs: [], token: nil)
                }
            }
            return state.withLock { state in
                let since = token.flatMap { String(data: $0, encoding: .utf8) }.flatMap(Int.init)
                let newToken = Data(String(state.version).utf8)
                guard let since, !state.expiresTokens else {
                    state.reads.append("all")
                    return LibraryChanges(
                        isComplete: true,
                        assets: state.assets.values.map(\.asset).filter(state.isShared).sorted { $0.id < $1.id },
                        deletedIDs: [],
                        token: newToken,
                    )
                }
                state.reads.append("since \(since)")
                return LibraryChanges(
                    isComplete: false,
                    assets: state.assets.values.filter { $0.version > since }.map(\.asset).filter(state.isShared)
                        .sorted { $0.id < $1.id },
                    deletedIDs: Set(state.deleted.filter { $0.value > since }.keys)
                        .union(state.unlocated.filter { $0.value > since }.keys),
                    token: newToken,
                )
            }
        } assets: { [self] from, to in
            state.withLock { state in
                state.assets.values.map(\.asset).filter { $0.takenAt >= from && $0.takenAt < to && state.isShared($0) }
                    .sorted { $0.id < $1.id }
            }
        } image: { [self] assetID, _ in
            state.withLock { $0.images[assetID] }
        } images: { [self] assetID, _ in
            AsyncStream { continuation in
                if let image = state.withLock({ $0.images[assetID] }) {
                    continuation.yield(image)
                }
                continuation.finish()
            }
        } imageData: { assetID in
            Data(assetID.utf8)
        } readable: { [self] assetIDs in
            state.withLock { state in
                Set(assetIDs.filter { state.assets[$0] != nil && state.shared?.contains($0) != false })
            }
        }
    }

    var classifier: ImageClassifier {
        ImageClassifier { [self] image in
            state.withLock { state in
                guard let owner = state.owners[ObjectIdentifier(image)] else {
                    return ImageAnalysis()
                }
                state.analyzed.append(owner)
                return state.analyses[owner] ?? ImageAnalysis()
            }
        } featurePrint: { [self] image in
            try state.withLock { state in
                guard let print = state.owners[ObjectIdentifier(image)].flatMap({ state.prints[$0] }) else {
                    throw FeaturePrintError.unavailable
                }
                return print
            }
        }
    }

    // MARK: Properties

    let readHeld: AsyncStream<Void>
    /// A held read that ignores cancellation reports it here, still held.
    let heldReadCancelled: AsyncStream<Void>

    private let state = Mutex(State())
    private let reportHeld: AsyncStream<Void>.Continuation
    private let reportCancelled: AsyncStream<Void>.Continuation

    // MARK: Lifecycle

    init(access: PhotoAccess = .notDetermined) {
        (readHeld, reportHeld) = AsyncStream.makeStream()
        (heldReadCancelled, reportCancelled) = AsyncStream.makeStream()
        state.withLock { $0.access = access }
    }

    // MARK: Functions

    func add(_ asset: LibraryAsset, labels: [String: Float] = [:], largestFace: Double = 0, print: FeaturePrint? = nil) {
        state.withLock { state in
            state.version += 1
            state.assets[asset.id] = (asset, state.version)
            state.analyses[asset.id] = ImageAnalysis(labels: labels, largestFace: largestFace)
            state.prints[asset.id] = print
            let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
            state.images[asset.id] = image
            state.owners[ObjectIdentifier(image)] = asset.id
        }
    }

    /// A photo on the map, as the image pipeline would load it.
    func addSpotPhoto(_ key: String, print: FeaturePrint) {
        state.withLock { state in
            let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
            state.spotPhotoImages[key] = image
            state.owners[ObjectIdentifier(image)] = "photo:\(key)"
            state.prints["photo:\(key)"] = print
        }
    }

    func delete(_ assetID: String) {
        state.withLock { state in
            state.version += 1
            state.assets[assetID] = nil
            state.deleted[assetID] = state.version
        }
    }

    /// Its location removed: the photo is still there, but no longer read.
    func removeLocation(of assetID: String) {
        state.withLock { state in
            state.version += 1
            state.assets[assetID] = nil
            state.unlocated[assetID] = state.version
        }
    }

    func share(_ assetIDs: Set<String>?) {
        state.withLock { $0.shared = assetIDs }
    }

    func setAccess(_ access: PhotoAccess) {
        state.withLock { $0.access = access }
    }

    func answerPrompt(with access: PhotoAccess) {
        state.withLock { $0.answer = access }
    }

    func expireTokens() {
        state.withLock { $0.expiresTokens = true }
    }

    func holdNextRead(ignoringCancellation: Bool = false) {
        state.withLock { state in
            state.holdsRead = true
            state.holdIgnoresCancellation = ignoringCancellation
        }
    }

    func releaseReads() {
        let held = state.withLock { state in
            defer { state.heldReads = [:] }
            return state.heldReads.values
        }
        for continuation in held {
            continuation.resume()
        }
    }

    /// Held first, then reported, so a release right after the report always finds it; cancelling the reader lets it go,
    /// as a read that stops when its scan is cancelled, unless it ignores cancellation.
    private func hold(ignoringCancellation: Bool) async {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let isCancelled = state.withLock { state in
                    guard !state.cancelledReads.contains(id) else {
                        return true
                    }
                    state.heldReads[id] = continuation
                    return false
                }
                if isCancelled {
                    continuation.resume()
                } else {
                    reportHeld.yield()
                }
            }
        } onCancel: {
            guard !ignoringCancellation else {
                reportCancelled.yield()
                return
            }
            state.withLock { state in
                state.cancelledReads.insert(id)
                return state.heldReads.removeValue(forKey: id)
            }?.resume()
        }
    }
}
