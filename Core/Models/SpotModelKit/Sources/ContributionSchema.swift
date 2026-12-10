import SQLiteData
public import SQLiteKit

extension DatabaseSchema {
    public static let contributions = DatabaseSchema { migrator in
        migrator.registerMigration("Create the submission outbox and history") { db in
            try #sql(
                """
                CREATE TABLE "submission_draft" (
                  "id" TEXT PRIMARY KEY NOT NULL,
                  "title" TEXT NOT NULL,
                  "about" TEXT NOT NULL DEFAULT '',
                  "kind" TEXT NOT NULL,
                  "obstacles" TEXT NOT NULL DEFAULT '[]',
                  "condition" TEXT NOT NULL,
                  "latitude" REAL NOT NULL,
                  "longitude" REAL NOT NULL,
                  "note" TEXT NOT NULL DEFAULT '',
                  "status" TEXT NOT NULL,
                  "problem" TEXT,
                  "attempts" INTEGER NOT NULL DEFAULT 0,
                  "nextAttemptAt" TEXT,
                  "createdAt" TEXT NOT NULL
                ) STRICT
                """
            )
            .execute(db)
            try #sql(
                #"CREATE INDEX "submission_draft_pending" ON "submission_draft"("nextAttemptAt", "createdAt") WHERE "status" = 'pending'"#
            )
            .execute(db)
            try #sql(
                """
                CREATE TABLE "draft_photo" (
                  "id" TEXT PRIMARY KEY NOT NULL,
                  "draftID" TEXT NOT NULL REFERENCES "submission_draft"("id") ON DELETE CASCADE,
                  "position" INTEGER NOT NULL,
                  "fileName" TEXT NOT NULL,
                  "width" INTEGER NOT NULL,
                  "height" INTEGER NOT NULL,
                  "thumbhash" TEXT NOT NULL,
                  "credit" TEXT,
                  "sourceURL" TEXT,
                  "isUploaded" INTEGER NOT NULL DEFAULT 0
                ) STRICT
                """
            )
            .execute(db)
            try #sql(#"CREATE INDEX "draft_photo_draft" ON "draft_photo"("draftID", "position")"#).execute(db)
            try #sql(
                """
                CREATE TABLE "my_submission" (
                  "id" TEXT PRIMARY KEY NOT NULL,
                  "title" TEXT NOT NULL,
                  "kind" TEXT NOT NULL,
                  "cityID" TEXT,
                  "latitude" REAL NOT NULL,
                  "longitude" REAL NOT NULL,
                  "status" TEXT NOT NULL,
                  "rejectReason" TEXT,
                  "spotID" TEXT,
                  "coverThumbhash" TEXT,
                  "createdAt" TEXT NOT NULL,
                  "updatedAt" TEXT NOT NULL
                ) STRICT
                """
            )
            .execute(db)
        }
        migrator.registerMigration("Create the video outbox") { db in
            try #sql(
                """
                CREATE TABLE "video_draft" (
                  "id" TEXT PRIMARY KEY NOT NULL,
                  "spotID" TEXT NOT NULL,
                  "url" TEXT NOT NULL,
                  "caption" TEXT NOT NULL DEFAULT '',
                  "status" TEXT NOT NULL,
                  "problem" TEXT,
                  "attempts" INTEGER NOT NULL DEFAULT 0,
                  "nextAttemptAt" TEXT,
                  "createdAt" TEXT NOT NULL
                ) STRICT
                """
            )
            .execute(db)
            try #sql(
                #"CREATE INDEX "video_draft_pending" ON "video_draft"("nextAttemptAt", "createdAt") WHERE "status" = 'pending'"#
            )
            .execute(db)
        }
        migrator.registerMigration("Add private spot destinations") { db in
            try #sql(#"ALTER TABLE "submission_draft" ADD COLUMN "collectionID" TEXT"#).execute(db)
            try #sql(#"ALTER TABLE "my_submission" ADD COLUMN "collectionID" TEXT"#).execute(db)
        }
        migrator.registerMigration("Suggested edits in the outbox and history") { db in
            try #sql(#"ALTER TABLE "submission_draft" ADD COLUMN "editsSpotID" TEXT"#).execute(db)
            try #sql(#"ALTER TABLE "submission_draft" ADD COLUMN "changedFields" TEXT NOT NULL DEFAULT '[]'"#).execute(db)
            try #sql(#"ALTER TABLE "my_submission" ADD COLUMN "changedFields" TEXT NOT NULL DEFAULT '[]'"#).execute(db)
        }
        migrator.registerMigration("Taken-down spots in the history") { db in
            try #sql(#"ALTER TABLE "my_submission" ADD COLUMN "removalReason" TEXT"#).execute(db)
            try #sql(#"ALTER TABLE "my_submission" ADD COLUMN "removedAt" TEXT"#).execute(db)
        }
        migrator.registerMigration("Suggested edits carry the spot's photo list") { db in
            try #sql(#"ALTER TABLE "submission_draft" ADD COLUMN "photoOrder" TEXT"#).execute(db)
            try #sql(#"ALTER TABLE "submission_draft" ADD COLUMN "basePhotoIDs" TEXT"#).execute(db)
        }
        migrator.registerMigration("Draft photos carry their clips") { db in
            try #sql(#"ALTER TABLE "draft_photo" ADD COLUMN "clip" TEXT"#).execute(db)
        }
        // swiftlint:disable noise_comment - applied migrations and their comments stay as shipped
        migrator.registerMigration("Outbox problems are kinds, not text") { db in
            // Earlier rows hold free text (some of it the server's), which `OutboxProblem` can't read.
            try #sql(#"UPDATE "submission_draft" SET "problem" = NULL"#).execute(db)
            try #sql(#"UPDATE "video_draft" SET "problem" = NULL"#).execute(db)
        }
        migrator.registerMigration("The submission history keeps its cover's key") { db in
            try #sql(#"ALTER TABLE "my_submission" ADD COLUMN "coverKey" TEXT"#).execute(db)
        }
        migrator.registerMigration("The submission history says what each one did") { db in
            try #sql(#"ALTER TABLE "my_submission" ADD COLUMN "reviewNote" TEXT"#).execute(db)
            try #sql(#"ALTER TABLE "my_submission" ADD COLUMN "photoCount" INTEGER NOT NULL DEFAULT 0"#).execute(db)
            try #sql(#"ALTER TABLE "my_submission" ADD COLUMN "photoKeys" TEXT NOT NULL DEFAULT '[]'"#).execute(db)
            try #sql(
                #"ALTER TABLE "my_submission" ADD COLUMN "firstPhotos" INTEGER NOT NULL DEFAULT 0 CHECK ("firstPhotos" IN (0, 1))"#
            )
            .execute(db)
            try #sql(
                #"ALTER TABLE "my_submission" ADD COLUMN "isCover" INTEGER NOT NULL DEFAULT 0 CHECK ("isCover" IN (0, 1))"#
            )
            .execute(db)
        }
        migrator.registerMigration("Contributor stats, celebrations and spot checks") { db in
            try #sql(
                """
                CREATE TABLE "contributor_stats" (
                  "id" TEXT PRIMARY KEY NOT NULL,
                  "points" INTEGER NOT NULL,
                  "level" INTEGER NOT NULL,
                  "levelPoints" INTEGER NOT NULL,
                  "nextLevelPoints" INTEGER NOT NULL,
                  "streakWeeks" INTEGER NOT NULL,
                  "bestStreakWeeks" INTEGER NOT NULL,
                  "totalWeeks" INTEGER NOT NULL,
                  "thisWeekCounted" INTEGER NOT NULL CHECK ("thisWeekCounted" IN (0, 1)),
                  "restWeeks" INTEGER NOT NULL,
                  "typicalReviewHours" INTEGER
                ) STRICT
                """
            )
            .execute(db)
            try #sql(
                """
                CREATE TABLE "celebration_mark" (
                  "id" TEXT PRIMARY KEY NOT NULL,
                  "approvedIDs" TEXT NOT NULL,
                  "level" INTEGER NOT NULL,
                  "streakWeeks" INTEGER NOT NULL,
                  "points" INTEGER NOT NULL,
                  "role" TEXT NOT NULL,
                  "invitedCityName" TEXT
                ) STRICT
                """
            )
            .execute(db)
            try #sql(
                """
                CREATE TABLE "my_spot_check" (
                  "spotID" TEXT PRIMARY KEY NOT NULL,
                  "answer" TEXT NOT NULL,
                  "checkedAt" TEXT NOT NULL
                ) STRICT
                """
            )
            .execute(db)
            try #sql(
                """
                CREATE TABLE "curator_application_sent" (
                  "id" TEXT PRIMARY KEY NOT NULL,
                  "cityID" TEXT NOT NULL,
                  "cityName" TEXT NOT NULL,
                  "sentAt" TEXT NOT NULL
                ) STRICT
                """
            )
            .execute(db)
        }
        migrator.registerMigration("Contributor stats carry the server's weeks") { db in
            try #sql(#"ALTER TABLE "contributor_stats" ADD COLUMN "weeks" TEXT NOT NULL DEFAULT '[]'"#).execute(db)
        }
        // Checks from before carry no account: they're forgotten, so a spot may ask once more.
        migrator.registerMigration("Spot checks name their account") { db in
            try #sql(#"ALTER TABLE "my_spot_check" ADD COLUMN "accountID" TEXT NOT NULL DEFAULT ''"#).execute(db)
        }
        // swiftlint:enable noise_comment
        migrator.registerMigration("Contributor stats count the checks sent") { db in
            try #sql(#"ALTER TABLE "contributor_stats" ADD COLUMN "checksSent" INTEGER"#).execute(db)
        }
    }
}
