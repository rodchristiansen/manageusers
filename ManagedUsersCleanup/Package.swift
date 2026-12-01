// swift-tools-version:6.0
import PackageDescription

// The app, privileged helper and command line share one executable.
let package = Package(
    name: "ManagedUsersCleanup",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "manageduserscleanup", targets: ["ManagedUsersCleanupApp"])
    ],
    dependencies: [.package(name: "SharedDeviceManageUsers", path: "..")],
    targets: [
        .target(
            name: "ManagedUsersCleanupXPC",
            path: "Sources/ManagedUsersCleanupXPC"
        ),
        .executableTarget(
            name: "ManagedUsersCleanupApp",
            dependencies: [
                "ManagedUsersCleanupXPC",
                "ManagedUsersCleanupHelper",
                .product(name: "ManageUsersCore", package: "SharedDeviceManageUsers"),
            ],
            path: "Sources/ManagedUsersCleanupApp"
        ),
        .target(
            name: "ManagedUsersCleanupHelper",
            dependencies: [
                "ManagedUsersCleanupXPC",
                .product(name: "ManageUsersCore", package: "SharedDeviceManageUsers"),
            ],
            path: "Sources/ManagedUsersCleanupHelper"
        ),
        .testTarget(
            name: "ManagedUsersCleanupAppTests",
            dependencies: ["ManagedUsersCleanupApp", "ManagedUsersCleanupXPC"],
            path: "Tests/ManagedUsersCleanupAppTests"
        )
    ]
)
