/// What the server made of a check.
public struct SpotCheckResult: Equatable, Sendable {
    /// Made within 150 m of the spot with a fix accurate to 100 m: only these count.
    public var atSpot: Bool
    public var counted: Bool
    /// The edit a knobbed or gone report made.
    public var editID: String?
    /// That edit's status: approved when it applied at once, pending while it's with the curators.
    public var editStatus: SubmissionStatus?

    public init(atSpot: Bool, counted: Bool, editID: String? = nil, editStatus: SubmissionStatus? = nil) {
        self.atSpot = atSpot
        self.counted = counted
        self.editID = editID
        self.editStatus = editStatus
    }
}
