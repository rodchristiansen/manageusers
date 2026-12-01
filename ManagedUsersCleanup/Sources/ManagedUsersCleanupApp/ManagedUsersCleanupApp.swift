//
//  ManagedUsersCleanupApp.swift
//  Managed Users Cleanup
//
//  SwiftUI window for manageusers: its preferences, a simulated or live run with live
//  output, and the log of every run.
//

import ManageUsersCore
import ManagedUsersCleanupHelper
import ManagedUsersCleanupXPC
import ServiceManagement
import SwiftUI

@main
struct ManagedUsersCleanupEntry {
    @MainActor
    static func main() async {
        if URL(fileURLWithPath: CommandLine.arguments[0]).lastPathComponent == "manageusers" {
            await ManageUsersCLI.run()
            return
        }
        switch CommandLine.arguments.dropFirst().first {
        case nil:
            ManagedUsersCleanupApp.main()
        case .some(let argument) where argument.hasPrefix("-psn_"):
            ManagedUsersCleanupApp.main()
        case "--register-daemons":
            exit(await configureDaemon(register: true))
        case "--unregister-daemons":
            exit(await configureDaemon(register: false))
        case "--helper":
            guard geteuid() == 0 else {
                FileHandle.standardError.write(Data("The helper must run as root.\n".utf8))
                exit(1)
            }
            HelperDaemon.run()
        default:
            await ManageUsersCLI.run()
        }
    }

    @MainActor
    private static func configureDaemon(register: Bool) async -> Int32 {
        guard geteuid() == 0 else {
            FileHandle.standardError.write(Data("Daemon registration requires root.\n".utf8))
            return EXIT_FAILURE
        }
        let service = SMAppService.daemon(plistName: "\(kHelperMachServiceName).plist")
        if service.status == .enabled || service.status == .requiresApproval {
            do {
                try await service.unregister()
            } catch {
                print("Could not unregister the helper: \(error.localizedDescription)")
                if !register { return EXIT_FAILURE }
            }
        }
        guard register else { return EXIT_SUCCESS }

        // launchd may still be tearing down the job after unregister returns.
        for attempt in 1...15 {
            do {
                try service.register()
                if service.status == .enabled { return EXIT_SUCCESS }
            } catch {
                if service.status == .enabled { return EXIT_SUCCESS }
                if attempt == 15 { print(error.localizedDescription) }
            }
            if service.status == .requiresApproval {
                print("The helper requires approval in Login Items & Extensions.")
                return EXIT_FAILURE
            }
            if attempt < 15 {
                try? await Task.sleep(for: .seconds(1))
            }
        }
        return EXIT_FAILURE
    }
}

struct ManagedUsersCleanupApp: App {
    @State private var xpcClient = XPCClient()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(xpcClient)
                .frame(minWidth: 700, minHeight: 500)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 850, height: 748)
    }
}
