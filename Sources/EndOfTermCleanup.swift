import ArgumentParser
import Darwin
import Foundation

struct EndOfTermCleanup: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "end-of-term",
        abstract: "Empty the configured shared account’s folders at the end of term."
    )

    @Flag(help: "Delete the selected contents. Without this flag, only print the plan.")
    var live = false

    func run() throws {
        let uid = geteuid()
        guard uid != 0, uid == getuid(), let account = getpwuid(uid)?.pointee else {
            throw ValidationError("End of term cleanup must run as the configured GUI user.")
        }
        let preferences = ManageUsersPreferences.system
        guard let configuredUser = preferences.read(ManageUsersPreferences.Key.endOfTermAccount) as? String,
              configuredUser == String(cString: account.pw_name) else {
            return
        }
        let folders = preferences.read(ManageUsersPreferences.Key.endOfTermFolders) as? [String] ?? []
        let home = String(cString: account.pw_dir)
        try TermCleanupFiles.run(home: home, owner: uid, folders: folders, live: live)
    }
}

enum TermCleanupFiles {
    private static let desktopFolders: Set<String> = ["Documents", "Downloads", "Music", "Pictures", "Movies"]

    static func run(home: String, owner: uid_t, folders: [String], live: Bool) throws {
        guard folders.allSatisfy({ desktopFolders.contains($0) }) else {
            throw ValidationError("End of term cleanup contains an unsupported folder.")
        }
        guard !folders.isEmpty else { return }

        let homeFD = open(home, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard homeFD >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(homeFD) }
        var rootInfo = stat()
        guard fstat(homeFD, &rootInfo) == 0, rootInfo.st_uid == owner else {
            throw ValidationError("The configured home directory is not owned by the current account.")
        }

        for folder in Set(folders).sorted() {
            let folderFD = openat(homeFD, folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            if folderFD < 0 && errno == ENOENT { continue }
            guard folderFD >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            defer { close(folderFD) }
            var folderInfo = stat()
            guard fstat(folderFD, &folderInfo) == 0, folderInfo.st_uid == owner, folderInfo.st_dev == rootInfo.st_dev else {
                throw ValidationError("The configured folder is outside the account’s home filesystem.")
            }
            for name in try entries(in: folderFD).filter({ !$0.hasPrefix(".") }).sorted() {
                print(live ? "Removing \(folder)/\(name)" : "Would remove \(folder)/\(name)")
                if live { try removeEntry(name, in: folderFD, device: rootInfo.st_dev) }
            }
        }
    }

    private static func entries(in fd: Int32) throws -> [String] {
        let duplicate = dup(fd)
        guard duplicate >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard let directory = fdopendir(duplicate) else {
            let error = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            close(duplicate)
            throw error
        }
        defer { closedir(directory) }

        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(directory) else {
                if errno != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                return names
            }
            let capacity = Int(entry.pointee.d_namlen) + 1
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: capacity) {
                    String(validatingCString: $0)
                }
            }
            guard let name else { throw POSIXError(.EILSEQ) }
            if name != "." && name != ".." { names.append(name) }
        }
    }

    private static func removeEntry(_ name: String, in parent: Int32, device: dev_t) throws {
        // unlinkat removes a symbolic link itself. Open only actual directories,
        // relative to an already opened parent, before visiting descendants.
        if unlinkat(parent, name, 0) == 0 || errno == ENOENT { return }
        let child = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard child >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(child) }

        var info = stat()
        guard fstat(child, &info) == 0, info.st_dev == device else {
            throw ValidationError("End of term cleanup cannot cross a filesystem boundary.")
        }
        for entry in try entries(in: child) {
            try removeEntry(entry, in: child, device: device)
        }
        guard unlinkat(parent, name, AT_REMOVEDIR) == 0 || errno == ENOENT else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
