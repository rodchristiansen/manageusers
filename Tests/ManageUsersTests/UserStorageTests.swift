import Foundation
import Testing
@testable import ManageUsersCore

@Test("Home storage collects real user directories without following symbolic links")
func collectHomeStorage() throws {
    let manager = FileManager.default
    let homes = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try manager.createDirectory(at: homes, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: homes) }

    for name in ["student account", "root", "Shared", "Library"] {
        let folder = homes.appendingPathComponent(name, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
    }
    try Data().write(to: homes.appendingPathComponent("ordinary file"))
    try manager.createSymbolicLink(
        at: homes.appendingPathComponent("link"),
        withDestinationURL: homes.appendingPathComponent("student account")
    )
    let sizes = try UserStorage.collect(homes: homes) { _ in "7M" }
    #expect(sizes == ["student account": "7M"])
}

@Test("The command is named for the app's executable and still routes user-storage")
func commandNameAndUserStorageRouting() throws {
    #expect(ManageUsers.configuration.commandName == "manageduserscleanup")
    #expect(ManageUsers.helpMessage().contains("USAGE: manageduserscleanup"))

    let parsed = try ManageUsers.parseAsRoot(["user-storage", "--output", "/tmp/user-storage.plist"])
    let command = try #require(parsed as? UserStorage)
    #expect(command.output == "/tmp/user-storage.plist")
}
