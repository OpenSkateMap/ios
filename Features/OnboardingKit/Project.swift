import ProjectDescription
import ProjectDescriptionHelpers

let project = moduleProject(
    name: "OnboardingKit",
    dependencies: [
        .project(target: "ComponentKit", path: "../../Core/UI/ComponentKit"),
        .project(target: "LibraryMatchKit", path: "../../Core/Services/LibraryMatchKit"),
        .project(target: "LocationKit", path: "../../Core/Services/LocationKit"),
        .project(target: "NotificationsKit", path: "../../Core/Services/NotificationsKit"),
        .project(target: "SpotModelKit", path: "../../Core/Models/SpotModelKit"),
        .project(target: "SQLiteKit", path: "../../Core/Foundation/SQLiteKit"),
        .external(name: "FactoryKit"),
        .external(name: "PinLayout"),
        .external(name: "SQLiteData"),
    ],
    mainActorByDefault: true,
    buildableFolders: ["Sources", "Resources"],
    hasTests: true,
    testDependencies: [
        .project(target: "SpotModelKit", path: "../../Core/Models/SpotModelKit"),
        .project(target: "SQLiteKit", path: "../../Core/Foundation/SQLiteKit"),
        .external(name: "CustomDump"),
        .external(name: "SQLiteData"),
    ],
)
