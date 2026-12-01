import Darwin
import Foundation
import XCTest
@testable import ManageUsersCore

final class EndOfTermCleanupTests: XCTestCase {
    private func withHome(_ action: (URL) throws -> Void) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try action(home)
    }

    func testPreviewAndCleanupMatchFolderContentsAndPreserveLinkTargets() throws {
        try withHome { home in
            let documents = home.appendingPathComponent("Documents")
            let downloads = home.appendingPathComponent("Downloads")
            let subdirectory = documents.appendingPathComponent("subdirectory")
            let hidden = documents.appendingPathComponent(".keep")
            let protected = downloads.appendingPathComponent("untouched")
            let link = documents.appendingPathComponent("link")
            let files = FileManager.default
            try files.createDirectory(at: subdirectory, withIntermediateDirectories: true)
            try files.createDirectory(at: downloads, withIntermediateDirectories: true)
            try Data().write(to: hidden)
            try Data().write(to: subdirectory.appendingPathComponent(".nested"))
            try Data().write(to: protected)
            try files.createSymbolicLink(at: link, withDestinationURL: downloads)

            try TermCleanupFiles.run(home: home.path, owner: geteuid(), folders: ["Documents"], live: false)
            XCTAssertTrue(files.fileExists(atPath: subdirectory.path))
            XCTAssertTrue(files.fileExists(atPath: protected.path))
            XCTAssertTrue(files.fileExists(atPath: link.path))

            try TermCleanupFiles.run(home: home.path, owner: geteuid(), folders: ["Documents"], live: true)
            XCTAssertEqual(try files.contentsOfDirectory(atPath: documents.path), [".keep"])
            XCTAssertTrue(files.fileExists(atPath: protected.path))
        }
    }

    func testRejectsFolderSymlinksAndUnknownFolders() throws {
        try withHome { home in
            let elsewhere = home.appendingPathComponent("Elsewhere")
            let protected = elsewhere.appendingPathComponent("untouched")
            let files = FileManager.default
            try files.createDirectory(at: elsewhere, withIntermediateDirectories: true)
            try Data().write(to: protected)
            try files.createSymbolicLink(at: home.appendingPathComponent("Documents"), withDestinationURL: elsewhere)

            XCTAssertThrowsError(try TermCleanupFiles.run(home: home.path, owner: geteuid(), folders: ["Documents"], live: true))
            XCTAssertThrowsError(try TermCleanupFiles.run(home: home.path, owner: geteuid(), folders: ["../Elsewhere"], live: true))
            XCTAssertTrue(files.fileExists(atPath: protected.path))
        }
    }
}
