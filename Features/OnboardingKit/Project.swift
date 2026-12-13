import ProjectDescription
import ProjectDescriptionHelpers

let project = moduleProject(
    name: "OnboardingKit",
    dependencies: [
        .project(target: "ComponentKit", path: "../../Core/UI/ComponentKit"),
        .project(target: "LibraryMatchKit", path: "../../Core/Services/LibraryMatchKit"),
        .project(target: "LocationKit", path: "../../Core/Services/LocationKit"),
        .project(target: "NotificationsKit", path: "../../Core/Services/NotificationsKit"),
        .external(name: "FactoryKit"),
        .external(name: "PinLayout"),
    ],
    mainActorByDefault: true,
    buildableFolders: ["Sources", "Resources"],
    hasTests: true,
    testDependencies: [
        .project(target: "LocationKit", path: "../../Core/Services/LocationKit"),
        .external(name: "CustomDump"),
        .external(name: "FactoryKit"),
    ],
)
