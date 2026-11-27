public import Foundation
public import SQLiteData

// MARK: - MySubmission

@Table("my_submission")
public struct MySubmission: Identifiable, Equatable, Sendable {
    public let id: String
    public var title: String
    public var kind: SpotKind
    public var cityID: String?
    public var latitude: Double
    public var longitude: Double
    public var status: SubmissionStatus
    public var rejectReason: String?
    public var spotID: String?
    public var collectionID: String?
    @Column(as: [SpotEditField].JSONRepresentation.self)
    public var changedFields: [SpotEditField]
    public var coverKey: String?
    public var coverThumbhash: String?
    public var removalReason: SpotRemovalReason?
    public var removedAt: Date?
    public var createdAt: Date
    public var updatedAt: Date
    /// The approving curator's word to the submitter.
    public var reviewNote: String?
    /// The photos it adds: once approved, those of them on the spot now; before that, its new uploads.
    public var photoCount: Int
    /// Those photos' keys, in the spot's order once approved, so the submitter sees their own pending ones.
    @Column(as: [String].JSONRepresentation.self)
    public var photoKeys: [String]
    /// Approved, and the spot had no photo before its photos went on it.
    public var firstPhotos: Bool
    /// Approved, and one of its photos is the spot's cover now.
    public var isCover: Bool

    public init(id: String,
                title: String,
                kind: SpotKind,
                cityID: String?,
                latitude: Double,
                longitude: Double,
                status: SubmissionStatus,
                rejectReason: String?,
                spotID: String?,
                collectionID: String? = nil,
                changedFields: [SpotEditField] = [],
                coverKey: String? = nil,
                coverThumbhash: String?,
                removalReason: SpotRemovalReason? = nil,
                removedAt: Date? = nil,
                createdAt: Date,
                updatedAt: Date,
                reviewNote: String? = nil,
                photoCount: Int = 0,
                photoKeys: [String] = [],
                firstPhotos: Bool = false,
                isCover: Bool = false) {
        self.id = id
        self.title = title
        self.kind = kind
        self.cityID = cityID
        self.latitude = latitude
        self.longitude = longitude
        self.status = status
        self.rejectReason = rejectReason
        self.spotID = spotID
        self.collectionID = collectionID
        self.changedFields = changedFields
        self.coverKey = coverKey
        self.coverThumbhash = coverThumbhash
        self.removalReason = removalReason
        self.removedAt = removedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.reviewNote = reviewNote
        self.photoCount = photoCount
        self.photoKeys = photoKeys
        self.firstPhotos = firstPhotos
        self.isCover = isCover
    }
}

extension MySubmission {
    public var isEdit: Bool {
        !changedFields.isEmpty
    }
}
