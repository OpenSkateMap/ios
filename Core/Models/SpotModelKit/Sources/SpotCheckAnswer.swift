public import SQLiteData

// MARK: - SpotCheckAnswer

/// What someone at a spot says about it: still skateable, a visit, knobbed or gone.
public enum SpotCheckAnswer: String, CaseIterable, Sendable, QueryBindable {
    case skateable
    case visited
    case knobbed
    case gone

    /// Knobbed and gone go to curators as an edit; the others confirm at once.
    public var goesToCurators: Bool {
        self == .knobbed || self == .gone
    }
}
