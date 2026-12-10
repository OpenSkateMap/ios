import os
import SpotModelKit

// MARK: - CelebrationQueue

/// Finds what's new to celebrate and holds it until the tab shows it: one evaluation at a time, none for an answer
/// already compared, never a baseline from a history that isn't known yet, and the confetti once a foreground session.
@MainActor
final class CelebrationQueue {

    // MARK: Types

    struct Sources {
        /// What the latest stats and history say; nil until the stats have loaded once.
        var input: @MainActor () -> Celebration.Input?
        var mark: @MainActor () async throws -> CelebrationMark?
        var saveMark: @MainActor (CelebrationMark) async -> Void
        /// Pulls the submission history and reloads it; false when it didn't come back.
        var pullHistory: @MainActor () async -> Bool
        var refreshStats: @MainActor () async -> Void
    }

    // MARK: Static Properties

    private static let logger = Logger(subsystem: "com.ertembiyik.openskatemap", category: "contribute")

    // MARK: Properties

    private let sources: Sources
    private var isEvaluating = false
    /// What the last evaluation was made from, so an unchanged answer compares nothing.
    private var lastInput: Celebration.Input?
    /// Found and stored as announced, but not shown yet.
    private var pending: Celebration?
    private var hasBurstConfetti = false

    // MARK: Lifecycle

    init(sources: Sources) {
        self.sources = sources
    }

    // MARK: Functions

    /// The celebration waiting to be shown, else whatever the latest answer brings; `bursts` when it earns the confetti
    /// and none has burst this foreground session.
    func next() async -> (celebration: Celebration, bursts: Bool)? {
        if pending == nil, !isEvaluating {
            isEvaluating = true
            while pending == nil, let input = sources.input(), input != lastInput {
                lastInput = input
                pending = await evaluate(input)
            }
            isEvaluating = false
        }
        return pending.map { ($0, $0.moments.first?.isConfetti == true && !hasBurstConfetti) }
    }

    /// The tab started showing it: it's no longer waiting.
    func delivered(_ celebration: Celebration) {
        if pending == celebration {
            pending = nil
        }
    }

    func confettiBurst() {
        hasBurstConfetti = true
    }

    /// Back from the background: the confetti can burst again, and the same answer is compared again.
    func startForegroundSession() {
        hasBurstConfetti = false
        lastInput = nil
    }

    /// What's new since the last announcement, stored as announced at once. An approval can land before the stats that
    /// pay for it, so stats are fetched once more before announcing one.
    private func evaluate(_ input: Celebration.Input) async -> Celebration? {
        var input = input
        let mark: CelebrationMark?
        do {
            mark = try await sources.mark()
        } catch {
            // INVARIANT: Without the mark, a new one would announce everything again.
            Self.logger.error("The celebration mark didn't read: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
        if let mark {
            if input.approvals.contains(where: { !mark.approvedIDs.contains($0.id) }) {
                await sources.refreshStats()
                input = sources.input() ?? input
            }
        } else {
            // INVARIANT: A baseline from a history that hasn't loaded would announce all of it later.
            guard await sources.pullHistory() else {
                return nil
            }
            input = sources.input() ?? input
        }
        lastInput = input
        let (celebration, next) = Celebration.evaluate(input, since: mark)
        await sources.saveMark(next)
        return celebration
    }
}
