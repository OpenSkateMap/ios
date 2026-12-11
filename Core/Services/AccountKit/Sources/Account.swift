public import Foundation

// MARK: - Account

public struct Account: Codable, Equatable, Identifiable, Sendable {
    public enum Role: String, Codable, Sendable {
        case user
        case editor
        case admin
    }

    public var id: String
    public var name: String
    public var email: String
    public var role: Role
    public var createdAt: Date
    public var pushIdentity: String?
    /// Set while the account may apply to curate a city.
    public var curatorInvite: CuratorCity?
    /// On the way to curating a city: at least 5 spots there, short of `needed`.
    public var curatorProgress: CuratorProgress?
    /// Nil until the server first lists them (a session stored before they were kept).
    public var signInMethods: [SignInMethod]?

    public init(id: String,
                name: String,
                email: String,
                role: Role,
                createdAt: Date,
                pushIdentity: String? = nil,
                curatorInvite: CuratorCity? = nil,
                curatorProgress: CuratorProgress? = nil,
                signInMethods: [SignInMethod]? = nil) {
        self.id = id
        self.name = name
        self.email = email
        self.role = role
        self.createdAt = createdAt
        self.pushIdentity = pushIdentity
        self.curatorInvite = curatorInvite
        self.curatorProgress = curatorProgress
        self.signInMethods = signInMethods
    }
}

// MARK: - CuratorCity

public struct CuratorCity: Codable, Equatable, Sendable {
    public var cityID: String
    public var cityName: String
    /// The account's approved new spots in the city that are on the map.
    public var spotsOnMap: Int

    public init(cityID: String, cityName: String, spotsOnMap: Int) {
        self.cityID = cityID
        self.cityName = cityName
        self.spotsOnMap = spotsOnMap
    }
}

// MARK: - CuratorProgress

public struct CuratorProgress: Codable, Equatable, Sendable {
    public var city: CuratorCity
    /// How many spots on the map make the account eligible to apply.
    public var needed: Int

    public init(city: CuratorCity, needed: Int) {
        self.city = city
        self.needed = needed
    }
}

extension Account {
    public static let preview = Account(
        id: "preview",
        name: "Preview Skater",
        email: "preview@privaterelay.appleid.com",
        role: .user,
        createdAt: Date(timeIntervalSince1970: 1_791_590_400),
        signInMethods: [SignInMethod(provider: .apple, email: "preview@privaterelay.appleid.com")],
    )
}
