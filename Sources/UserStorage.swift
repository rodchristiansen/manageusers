import ArgumentParser
import Foundation

struct UserStorage: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "user-storage",
        abstract: "Record the disk usage of local home folders"
    )

    @Option(help: "Absolute path of the property list to write")
    var output: String

    func run() throws {
        guard geteuid() == 0 else {
            throw ValidationError("Collecting home folder sizes requires root.")
        }

        guard output.hasPrefix("/") else {
            throw ValidationError("The output path must be absolute.")
        }

        let sizes = try Self.collect(
            homes: URL(fileURLWithPath: "/Users", isDirectory: true),
            measure: Self.measureUsage
        )
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        let report = URL(fileURLWithPath: output)
        try encoder.encode(sizes).write(to: report, options: .atomic)
    }

    static func collect(homes: URL, measure: (URL) throws -> String) throws -> [String: String] {
        let excludedNames: Set<String> = ["root", "Shared", "Library"]
        let children = try FileManager.default.contentsOfDirectory(
            at: homes, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]
        )
        var sizes: [String: String] = [:]
        for home in children where !excludedNames.contains(home.lastPathComponent) {
            let properties = try home.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard properties.isDirectory == true, properties.isSymbolicLink != true else { continue }
            sizes[home.lastPathComponent] = try measure(home)
        }
        return sizes
    }

    private static func measureUsage(_ home: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/du")
        process.arguments = ["-sh", home.path]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0,
              let size = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isWhitespace).first else {
            throw ValidationError("Could not measure the home folder at \(home.path).")
        }
        return String(size)
    }
}
