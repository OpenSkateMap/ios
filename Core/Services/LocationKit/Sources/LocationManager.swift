public import CoreLocation

// MARK: - LocationPermission

public enum LocationPermission: Equatable, Sendable {
    case notAsked
    case allowed
    case denied
}

// MARK: - LocationManager

/// Core Location answers over IPC, which can hold the main thread up: every call runs off the main actor.
public struct LocationManager: Sendable {
    /// Reading it never asks for permission.
    public var permission: @Sendable () async -> LocationPermission
    /// A fresh fix with its accuracy and time; asks for permission when it hasn't been asked yet.
    public var currentFix: @Sendable () async throws -> CLLocation
    /// The last fix the system has, possibly from an earlier launch, without waiting for a new one; nil unless allowed.
    public var lastLocation: @Sendable () async -> CLLocationCoordinate2D?

    public init(permission: @escaping @Sendable () async -> LocationPermission,
                currentFix: @escaping @Sendable () async throws -> CLLocation,
                lastLocation: @escaping @Sendable () async -> CLLocationCoordinate2D?) {
        self.permission = permission
        self.currentFix = currentFix
        self.lastLocation = lastLocation
    }
}

extension LocationManager {
    /// Reading it never asks for permission.
    public func isAuthorized() async -> Bool {
        await permission() == .allowed
    }

    public func currentLocation() async throws -> CLLocationCoordinate2D {
        try await currentFix().coordinate
    }
}

// MARK: - LocationError

public enum LocationError: Error, Equatable, Sendable {
    case denied
    case unavailable
}

extension LocationManager {
    public static let live = LocationManager { @concurrent in
        switch CLLocationManager().authorizationStatus {
        case .notDetermined: .notAsked
        case .authorizedWhenInUse, .authorizedAlways: .allowed
        default: .denied
        }
    } currentFix: { @concurrent in
        try await liveFix()
    } lastLocation: { @concurrent in
        CLLocationManager().location?.coordinate
    }

    /// Updates keep coming without a location while there's no fix, so it gives up after `fixTimeout`, counted from
    /// when the permission prompt is answered: time spent reading it isn't time spent waiting for a fix.
    private static func liveFix() async throws -> CLLocation {
        try await withThrowingTaskGroup(of: CLLocation.self) { group in
            let (decided, decide) = AsyncStream<Void>.makeStream()
            if CLLocationManager().authorizationStatus != .notDetermined {
                decide.yield()
            }
            group.addTask {
                let session = CLServiceSession(authorization: .whenInUse)
                defer {
                    session.invalidate()
                    decide.finish()
                }
                for try await update in CLLocationUpdate.liveUpdates() {
                    if update.authorizationDenied || update.authorizationDeniedGlobally || update.authorizationRestricted {
                        throw LocationError.denied
                    }
                    if !update.authorizationRequestInProgress {
                        decide.yield()
                    }
                    if let location = update.location {
                        return location
                    }
                }
                throw LocationError.unavailable
            }
            group.addTask {
                for await _ in decided {
                    break
                }
                try await Task.sleep(for: fixTimeout)
                throw LocationError.unavailable
            }
            defer { group.cancelAll() }
            guard let location = try await group.next() else {
                throw LocationError.unavailable
            }
            return location
        }
    }

    private static let fixTimeout = Duration.seconds(15)

    public static let preview = LocationManager {
        .allowed
    } currentFix: {
        CLLocation(latitude: 51.5066, longitude: -0.1169)
    } lastLocation: {
        CLLocationCoordinate2D(latitude: 51.5066, longitude: -0.1169)
    }
}
