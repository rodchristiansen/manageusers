import ManageUsersCore

@main
struct ManageUsersEntry {
    static func main() async {
        await ManageUsersCLI.run()
    }
}
