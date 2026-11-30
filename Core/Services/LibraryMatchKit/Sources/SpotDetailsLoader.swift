// MARK: - SpotDetailsLoader

/// Stores the details of spots nothing on screen shows, so their photo keys are known.
public struct SpotDetailsLoader: Sendable {
    /// Returns once the spots' details are stored or couldn't be fetched.
    public var load: @Sendable (_ spotIDs: [String]) async -> Void

    public init(load: @escaping @Sendable (_ spotIDs: [String]) async -> Void) {
        self.load = load
    }
}

extension SpotDetailsLoader {
    public static let none = SpotDetailsLoader { _ in }
}
