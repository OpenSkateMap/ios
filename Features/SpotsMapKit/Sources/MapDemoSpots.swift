import Foundation
import SpotModelKit

/// Barcelona's street spots as the introduction's map shows them, with photos shipped in the app: never the database.
enum MapDemoSpots {

    // MARK: Static Properties

    static let barcelona = City(
        id: "demo-barcelona",
        slug: "barcelona",
        name: "Barcelona",
        countryCode: "ES",
        minLatitude: 41.32,
        minLongitude: 2.07,
        maxLatitude: 41.47,
        maxLongitude: 2.23,
    )

    /// The spot the finger opens.
    static let macba = spot(
        "macba",
        "MACBA",
        .plaza,
        41.383,
        2.1665,
        SpotsMapKitFiles.demoMacba,
        "2/cJDYKujIacdmaveriHlrRQUwxF",
        ["ledges", "gap", "banks"],
    )

    /// Its neighbour across the square, which the zoom splits from it.
    static let coromines = spot(
        "coromines",
        "Plaça Joan Coromines",
        .plaza,
        41.3838,
        2.1679,
        SpotsMapKitFiles.demoCoromines,
        "GwgGDYCJRXrviKaKmaS0WFpP+MVl",
        ["ledges", "manual pads"],
    )

    static let all = [
        macba,
        coromines,
        spot(
            "universitat",
            "Universitat",
            .street,
            41.3868,
            2.1637,
            SpotsMapKitFiles.demoUniversitat,
            "GQgGDYDflneFWniId6iIenmvTPLW",
        ),
        spot("correos", "Correos", .plaza, 41.3815, 2.1815, SpotsMapKitFiles.demoCorreos, "HwgKHYSveYeNd3iNeKiGZLlwkAon"),
        spot("arc", "Arc de Triomf", .plaza, 41.3912, 2.1808, SpotsMapKitFiles.demoArc, "XggKFYIwaGd8d3dcd8h4mI+T4hcL"),
        spot("parallel", "Paral·lel", .street, 41.3746, 2.1652, SpotsMapKitFiles.demoParallel, "1hgKFYKQV2mKd3d3h4iIloCcCFlZ"),
        spot("glories", "Glòries", .plaza, 41.4035, 2.1872, SpotsMapKitFiles.demoGlories, "3vcJHYQ4ZWkvZoh9Z4ephpmAkghH"),
        spot("sol", "Plaça del Sol", .plaza, 41.4011, 2.1568, SpotsMapKitFiles.demoSol, "mhgGDYKPZGdEd5iLhviJbK9++rum"),
        spot(
            "font-magica",
            "Font Màgica Stairs",
            .street,
            41.3713,
            2.1517,
            SpotsMapKitFiles.demoFontMagica,
            "mRgOFYKceHevh4ebhYdmaPasgJ0L",
        ),
        spot("clot", "Parc del Clot", .street, 41.4095, 2.1883, SpotsMapKitFiles.demoClot, "HhgKFYRxiXVvmGh8mIiFgayisAo4"),
        spot("sants", "Sants", .plaza, 41.379, 2.1405, SpotsMapKitFiles.demoSants, "4QcGDYCfZojYVofaaXerlkRnQGQF"),
    ]

    // MARK: Static Functions

    /// What the open spot's page shows: no about text (it would read in one language) and nobody's name.
    static func detail(of spot: SpotIndex, now: Date = Date()) -> SpotDetail {
        SpotDetail(
            id: spot.id,
            about: "",
            obstacles: spot.obstacles,
            addedByID: nil,
            addedByName: nil,
            createdAt: now.addingTimeInterval(-90 * 86400),
            version: 1,
            fetchedAt: now,
            upvotes: 214,
            downvotes: 3,
            lastCheckedAt: now.addingTimeInterval(-2 * 86400),
        )
    }

    // swiftlint:disable:next function_parameter_count - one row of the table above
    private static func spot(_ id: String,
                             _ title: String,
                             _ kind: SpotKind,
                             _ latitude: Double,
                             _ longitude: Double,
                             _ photo: SpotsMapKitFile,
                             _ thumbhash: String,
                             _ obstacles: [String] = []) -> SpotIndex {
        SpotIndex(
            id: "demo-\(id)",
            title: title,
            kind: kind,
            condition: .skateable,
            cityID: barcelona.id,
            latitude: latitude,
            longitude: longitude,
            version: 1,
            coverKey: photo.url.absoluteString,
            coverWidth: 900,
            coverHeight: 600,
            coverThumbhash: thumbhash,
            obstacles: obstacles,
            photoCount: 1,
        )
    }
}
