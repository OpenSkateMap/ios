public import FactoryKit
import ImageKit
import SQLiteKit

extension Container {
    public var photoLibrary: Factory<PhotoLibrary> {
        self { .live }
            .singleton
            .onPreview { .preview }
    }

    public var imageClassifier: Factory<ImageClassifier> {
        self { .live }
            .singleton
            .onPreview { .preview }
    }

    public var spotPhotoImages: Factory<SpotPhotoImages> {
        self { .live(urls: self.photoURLBuilder(), loader: self.imageLoader()) }
            .singleton
            .onPreview { .none }
    }

    /// Bound by the app to SpotsKit's detail fetcher.
    public var spotDetailsLoader: Factory<SpotDetailsLoader> {
        self { .none }
    }

    public var libraryMatchEngine: Factory<LibraryMatchEngine> {
        self {
            LibraryMatchEngine(
                database: self.database(),
                library: self.photoLibrary(),
                classifier: self.imageClassifier(),
                spotImages: self.spotPhotoImages(),
                spotDetails: self.spotDetailsLoader(),
            )
        }
        .singleton
    }

    /// The signed-in account's id, which every match is kept under; bound by the app to the session's account.
    public var libraryMatchAccount: Factory<@MainActor @Sendable () -> String?> {
        self { { nil } }
    }

    /// Not account-scoped: its phase follows the device's photo access, and it reads and writes the matches of
    /// `libraryMatchAccount`'s account only. The account-end handler's `LibraryMatchEngine.reset()` cancels the scan
    /// and clears the matches.
    @MainActor
    public var libraryMatchSession: Factory<LibraryMatchSession> {
        self {
            LibraryMatchSession(
                engine: self.libraryMatchEngine(),
                library: self.photoLibrary(),
                account: self.libraryMatchAccount(),
            )
        }
        .singleton
    }
}
