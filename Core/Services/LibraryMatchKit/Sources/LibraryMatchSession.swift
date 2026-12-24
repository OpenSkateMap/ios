public import Foundation
public import Observation
import Photos
import PhotosUI
public import SpotModelKit
public import UIKit

// MARK: - LibraryMatchSession

/// Finding the person's shots of spots in their photo library: access, the scan under way, and what they did with each
/// match. The matches themselves are in SQLite (`LibraryMatch`), which screens read, for the signed-in account.
@MainActor
@Observable
public final class LibraryMatchSession {

    // MARK: Types

    public enum Phase: Equatable, Sendable {
        /// Access isn't read yet, or the matches couldn't be checked against it.
        case unknown
        /// Never asked: only Find My Shots asks.
        case notAsked
        case denied
        /// Access narrowed to the photos the person shares: the matches are checked against them before they show.
        case validating
        case scanning(progress: Double)
        case ready
        /// Ready, having looked only at the photos the person chose to share.
        case limited
        /// Turned off in settings: nothing is scanned or kept.
        case off

        // MARK: Computed Properties

        /// Whether matches may show: their photos can't without access, and before it's read (or after it narrowed)
        /// they may not be shared.
        public var showsMatches: Bool {
            switch self {
            case .unknown, .notAsked, .denied, .validating, .off: false
            case .scanning, .ready, .limited: true
            }
        }
    }

    private enum Setting: String {
        case on
        case off
        /// Turned off, and the matches not cleared yet: cleared again at launch, and before it can be turned on.
        case clearing
    }

    private struct Scan {
        let id: Int
        let account: String
        let isLimited: Bool
        let task: Task<Void, Never>
    }

    private enum Activity {
        case idle
        /// `rescanAfter`: spot photos changed after the scan read them, so another follows it.
        case scanning(Scan, rescanAfter: Bool)
    }

    // MARK: Static Properties

    private static let settingKey = "libraryMatch.setting"

    // MARK: Computed Properties

    /// Per device, on until the person turns it off.
    public var isEnabled: Bool {
        phase != .off
    }

    /// From Your Photos is on, but iOS took photo access away.
    public var lostAccess: Bool {
        isEnabled && access == .denied
    }

    /// The signed-in account, whose matches are read and written.
    public var account: String? {
        accountID()
    }

    private var setting: Setting {
        defaults.string(forKey: Self.settingKey).flatMap(Setting.init) ?? .on
    }

    // MARK: Properties

    public private(set) var phase: Phase
    /// Nil until read; read without asking.
    public private(set) var access: PhotoAccess?

    @ObservationIgnored private let engine: LibraryMatchEngine
    @ObservationIgnored private let library: PhotoLibrary
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let accountID: @MainActor @Sendable () -> String?
    @ObservationIgnored private var activity = Activity.idle
    @ObservationIgnored private var lastScanID = 0
    /// While access is given: a spot with a waiting match got new photos, so its match is checked against them.
    @ObservationIgnored private var watching: (account: String, task: Task<Void, Never>)?
    @ObservationIgnored private var clearing: Task<Bool, Never>?
    /// The last of the person's on and off taps, which a turn-on waiting for a clearing gives way to.
    @ObservationIgnored private var enableRequest = 0

    // MARK: Lifecycle

    public init(engine: LibraryMatchEngine,
                library: PhotoLibrary,
                defaults: UserDefaults = .standard,
                account: @escaping @MainActor @Sendable () -> String?) {
        self.engine = engine
        self.library = library
        self.defaults = defaults
        accountID = account
        let setting = defaults.string(forKey: Self.settingKey).flatMap(Setting.init) ?? .on
        phase = setting == .on ? .unknown : .off
        if setting == .clearing {
            Task { await clear() }
        }
    }

    isolated deinit {
        if case .scanning(let scan, _) = activity {
            scan.task.cancel()
        }
        watching?.task.cancel()
    }

    // MARK: Static Functions

    /// Reading it can wait on the photos daemon, which would hold the main thread up.
    @concurrent
    private nonisolated static func access(_ library: PhotoLibrary) async -> PhotoAccess {
        library.access()
    }

    private nonisolated static func scanning(_ engine: LibraryMatchEngine,
                                             account: String,
                                             isLimited: Bool,
                                             report: AsyncStream<Double>.Continuation) async -> LibraryMatchEngine.Outcome {
        let outcome = await engine.scan(account: account, isLimited: isLimited) { report.yield($0) }
        report.finish()
        return outcome
    }

    // MARK: Functions

    /// Reads access without asking, and once it's granted looks at what changed since the last scan. Returns when that
    /// scan ends; a scan under way is joined, unless access or the account changed under it.
    public func refresh() async {
        await apply(Self.access(library), scans: true)
    }

    /// Reads access without asking or scanning: whether Find My Shots has anything to ask.
    public func resolveAccess() async {
        await apply(Self.access(library), scans: false)
    }

    /// Find My Shots: the system asks for access when it hasn't been answered, then the library is scanned.
    public func findMyShots() async {
        await apply(library.requestAccess(), scans: true)
    }

    /// The system asks for access when it hasn't been answered; scanning is left to `refresh()`.
    public func requestAccess() async {
        await apply(library.requestAccess(), scans: false)
    }

    /// With limited access, the system's picker of the photos the person shares; the library is looked at again after.
    /// The system's own prompt to do so at launch is turned off (`PHPhotoLibraryPreventAutomaticLimitedAccessAlert`).
    public func editSharedPhotos(from presenter: UIViewController) async {
        await chooseSharedPhotos(from: presenter)
        await refresh()
    }

    /// The same picker alone; scanning is left to `refresh()`.
    public func chooseSharedPhotos(from presenter: UIViewController) async {
        _ = await PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: presenter)
    }

    /// Off stops the scan and clears every match, kept as pending until that's done; on waits for that clearing and
    /// looks at the library again when access allows, and stays off when it can't be cleared. The last tap wins.
    public func setEnabled(_ isEnabled: Bool) async {
        enableRequest += 1
        let request = enableRequest
        if isEnabled {
            guard phase == .off, await clear(), request == enableRequest else {
                return
            }
            store(.on)
            phase = .unknown
            await refresh()
        } else {
            guard phase != .off else {
                return
            }
            store(.clearing)
            stopScanning()
            phase = .off
            await clear()
        }
    }

    /// Not This One.
    public func skip(_ id: LibraryMatch.ID) async {
        guard let account = accountID() else {
            return
        }
        await engine.setState(.skipped, ofMatch: id, account: account)
    }

    /// The account's matches of these photos, to mark used with the edit that sends them.
    public func use(ofPhotos assetIDs: [String]) async -> LibraryMatchUse {
        guard let account = accountID(), !assetIDs.isEmpty else {
            return LibraryMatchUse(matches: [])
        }
        return await LibraryMatchUse(matches: engine.matches(assetIDs: assetIDs, account: account))
    }

    private func apply(_ access: PhotoAccess, scans: Bool) async {
        self.access = access
        guard isEnabled else {
            stopScanning()
            return
        }
        guard let account = accountID() else {
            stopScanning()
            phase = .unknown
            return
        }
        switch access {
        case .notDetermined:
            stopScanning()
            phase = .notAsked

        case .denied:
            stopScanning()
            phase = .denied

        case .limited, .full:
            let isLimited = access == .limited
            guard scans else {
                if phase == .notAsked || phase == .denied {
                    phase = .unknown
                }
                return
            }
            watchSpotPhotos(of: account)
            if case .scanning(let scan, _) = activity, scan.isLimited == isLimited, scan.account == account {
                return await scan.task.value
            }
            await startScan(account: account, isLimited: isLimited).value
        }
    }

    /// Replaces a scan under way: one at a time, and the newest access decides what's looked at. Narrowed to limited
    /// access, the cards wait until the matches are checked against what's shared.
    private func startScan(account: String, isLimited: Bool) -> Task<Void, Never> {
        var checkedLimited = phase == .limited
        if case .scanning(let scan, _) = activity {
            scan.task.cancel()
            checkedLimited = scan.isLimited && phase != .validating
        }
        lastScanID += 1
        let id = lastScanID
        phase = isLimited && !checkedLimited ? .validating : .scanning(progress: 0)
        let (progress, report) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        let task = Task { [weak self, engine] in
            async let outcome = Self.scanning(engine, account: account, isLimited: isLimited, report: report)
            for await value in progress {
                self?.show(progress: value, of: id)
            }
            let ended = await outcome
            self?.finish(id, outcome: ended)
        }
        activity = .scanning(Scan(id: id, account: account, isLimited: isLimited, task: task), rescanAfter: false)
        return task
    }

    private func show(progress: Double, of id: Int) {
        guard case .scanning(let scan, _) = activity, scan.id == id else {
            return
        }
        phase = .scanning(progress: progress)
    }

    private func finish(_ id: Int, outcome: LibraryMatchEngine.Outcome) {
        guard case .scanning(let scan, let rescanAfter) = activity, scan.id == id else {
            return
        }
        activity = .idle
        let done: Phase = scan.isLimited ? .limited : .ready
        switch outcome {
        case .scanned: phase = done
        case .failed: phase = phase == .validating ? .unknown : done
        case .cancelled: phase = .unknown
        }
        if rescanAfter, outcome != .cancelled {
            _ = startScan(account: scan.account, isLimited: scan.isLimited)
        }
    }

    private func watchSpotPhotos(of account: String) {
        guard watching?.account != account else {
            return
        }
        watching?.task.cancel()
        let task = Task { [weak self, engine] in
            for await _ in engine.spotPhotoChanges(account: account).dropFirst() {
                self?.spotPhotosChanged()
            }
        }
        watching = (account, task)
    }

    private func spotPhotosChanged() {
        switch activity {
        case .scanning(let scan, _):
            activity = .scanning(scan, rescanAfter: true)

        case .idle:
            guard let account = accountID(), account == watching?.account else {
                stopScanning()
                return
            }
            guard phase == .ready || phase == .limited else {
                return
            }
            _ = startScan(account: account, isLimited: phase == .limited)
        }
    }

    private func stopScanning() {
        if case .scanning(let scan, _) = activity {
            scan.task.cancel()
        }
        activity = .idle
        watching?.task.cancel()
        watching = nil
    }

    /// Joins a clearing under way; true once there's nothing left to clear.
    @discardableResult
    private func clear() async -> Bool {
        guard setting == .clearing else {
            return true
        }
        let task = clearing ?? Task { [engine] in
            (try? await engine.reset()) != nil
        }
        clearing = task
        let cleared = await task.value
        if clearing == task {
            clearing = nil
        }
        if cleared, setting == .clearing {
            store(.off)
        }
        return cleared
    }

    private func store(_ setting: Setting) {
        defaults.set(setting.rawValue, forKey: Self.settingKey)
    }
}
