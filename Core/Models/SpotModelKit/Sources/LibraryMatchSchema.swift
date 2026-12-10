import SQLiteData
public import SQLiteKit

extension DatabaseSchema {
    /// Found on this device from its photo library, never synced; cleared when the account ends.
    public static let libraryMatches = DatabaseSchema { migrator in
        migrator.registerMigration("Create library matches") { db in
            try #sql(
                """
                CREATE TABLE "library_match" (
                  "id" TEXT PRIMARY KEY NOT NULL,
                  "assetID" TEXT NOT NULL,
                  "spotID" TEXT NOT NULL,
                  "day" TEXT NOT NULL,
                  "takenAt" TEXT NOT NULL,
                  "distanceMeters" REAL NOT NULL,
                  "score" REAL NOT NULL,
                  "state" TEXT NOT NULL
                ) STRICT
                """
            )
            .execute(db)
            try #sql(#"CREATE INDEX "library_match_asset" ON "library_match"("assetID")"#).execute(db)
            try #sql(
                """
                CREATE TABLE "library_scan" (
                  "id" INTEGER PRIMARY KEY NOT NULL,
                  "changeToken" BLOB,
                  "isLimited" INTEGER NOT NULL,
                  "spotsDigest" TEXT NOT NULL,
                  "scannedAt" TEXT NOT NULL
                ) STRICT
                """
            )
            .execute(db)
        }
        migrator.registerMigration("Matches are checked against the spot's photos") { db in
            try #sql(#"ALTER TABLE "library_match" ADD COLUMN "spotPhotos" TEXT NOT NULL DEFAULT ''"#).execute(db)
            try #sql(
                """
                CREATE TABLE "library_feature_print" (
                  "id" TEXT PRIMARY KEY NOT NULL,
                  "vector" BLOB NOT NULL
                ) STRICT
                """
            )
            .execute(db)
        }
        // swiftlint:disable noise_comment - applied migrations and their comments stay as shipped
        // Rows from before carry no account, so no account reads them and the next scan deletes them; prints are a cache.
        migrator.registerMigration("Library rows belong to an account; prints are kept by kind and key") { db in
            try #sql(#"ALTER TABLE "library_match" ADD COLUMN "account" TEXT NOT NULL DEFAULT ''"#).execute(db)
            try #sql(#"CREATE INDEX "library_match_account" ON "library_match"("account", "state")"#).execute(db)
            try #sql(#"ALTER TABLE "library_scan" ADD COLUMN "account" TEXT NOT NULL DEFAULT ''"#).execute(db)
            try #sql(#"DROP TABLE "library_feature_print""#).execute(db)
            try #sql(
                """
                CREATE TABLE "library_feature_print" (
                  "kind" TEXT NOT NULL,
                  "key" TEXT NOT NULL,
                  "vector" BLOB NOT NULL,
                  PRIMARY KEY ("kind", "key")
                ) STRICT
                """
            )
            .execute(db)
        }
        // swiftlint:enable noise_comment
    }
}
