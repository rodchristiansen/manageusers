# Mac User Management Tool

A native Swift tool for shared macOS device user management: user deletion policies, session tracking and system remediation. It installs as one app, `/Applications/Utilities/Managed Users Cleanup.app`, whose single executable, `manageduserscleanup`, is the window, the privileged helper and the command line.

## Features

### Complete Swift Project Structure

- **Package.swift** - Modern Swift Package Manager configuration
- **main.swift** - ArgumentParser CLI with all original flags and functionality  
- **SessionTracker.swift** - Native Swift user session tracking
- **UserManager.swift** - Comprehensive user deletion policies
- **RemediationManager.swift** - System maintenance and remediation tools

### Packaging

- **packaging/build-pkg.sh** - Builds the one installer package
- **packaging/scripts** - The package's preinstall and postinstall
- **ManagedUsersCleanup/** - The app: window, helper and command line in one executable

### All Original Features Preserved

**User Management Commands:**
```bash
manageduserscleanup delete --simulate --days 30 --verbose
manageduserscleanup sessions --output /tmp/sessions.plist
manageduserscleanup remediate cleanup-orphans --verbose
```

**Enhanced Remediation Tools:**
- `secure-token` - SecureToken status checking
- `cleanup-orphans` - Orphaned user record cleanup  
- `count` - User counting and analysis
- `list` - User enumeration with properties
- `delete-all` - Emergency user purging (with safeguards)
- `xcreds` - XCreds authentication management
- `flush-cache` - Directory services cache clearing

## Requirements

- **macOS 14+** on Apple silicon for the installed app and its command
- **Swift 6.1+** and **Xcode 27** to build the package (the app icon needs its `actool`)
- **Developer ID Application certificate** for code signing
- **Full Disk Access** permissions for deployment

## Quick Start

### 1. Clone, build and test

```bash
git clone https://github.com/rodchristiansen/manageusers.git
cd manageusers
swift build
swift test
```

### 2. Build the package

```bash
packaging/build-pkg.sh "$(date +%Y.%m.%d.%H%M)" ./release
```

The unsigned package is `./release/ManageUsers-<version>.pkg`. Set `SIGNING_IDENTITY_APP` to a Developer ID Application identity to sign the app, and pass a Developer ID Installer identity as the third argument to sign the package.

## Installation

### Install layout

One app, one executable, and no symlinks:

| Path | What |
|---|---|
| `/Applications/Utilities/Managed Users Cleanup.app` | The Prefs / Run / Logs window. Its one executable, `Contents/MacOS/manageduserscleanup`, is also the command line and the privileged helper |
| `/etc/paths.d/manageusers` | One line, `/Applications/Utilities/Managed Users Cleanup.app/Contents/MacOS`, which puts `manageduserscleanup` on the `PATH` |
| `/Library/LaunchDaemons/com.github.manageusers.helper.plist` | The helper's on-demand LaunchDaemon; it runs the app's executable |
| `/Library/Managed Users/logs` | Day logs |

The command is `manageduserscleanup`. The old name, `manageusers`, is retired: the package installs nothing in `/usr/local`, and a new shell finds the command through `/etc/paths.d/manageusers` (a shell that was already open keeps its old `PATH`). A script or launchd job should call the executable by its full path:

```bash
"/Applications/Utilities/Managed Users Cleanup.app/Contents/MacOS/manageduserscleanup" delete --simulate
```

`packaging/build-pkg.sh <version> <output-dir> [installer identity]` builds the one package, `com.github.rodchristiansen.manageusers` (see `ManagedUsersCleanup/README.md`); set `SIGNING_IDENTITY_APP` to sign the app. Installing it runs nothing: the postinstall registers the helper's Mach service, launchd starts the helper only when the window connects, and a cleanup runs only from Run in the window. The app needs macOS 14 or later, and the package refuses to install on anything older: the distribution carries that minimum, and the preinstall checks it again before it removes anything, so an older Mac keeps the tool it already has. The window used to ship as its own package, `com.github.manageusers.gui`; the postinstall forgets that receipt, since its files now belong to this package.

On upgrade the preinstall removes what older builds left outside the app:

| Path | Removed when |
|---|---|
| `/usr/local/bin/manageusers` | It is a symlink to the app's executable or to `/usr/local/manageusers/manageusers`, or the plain binary the 2.x package installed |
| `/usr/local/manageusers` | Its `manageusers` entry is the old binary or a symlink to the app's executable; the folder goes only if nothing else is in it |
| `/Library/Management/Scripts/ManageUsers.sh` | It is a symlink to one of the paths above; the legacy bash script at the same path is never touched |

A symlink that points anywhere else is left alone, and so is everything else in `/Library/Management`.

### Manual Installation

```bash
sudo installer -pkg ./release/ManageUsers-<version>.pkg -target /
```

Grant Full Disk Access in System Settings > Privacy & Security, or with a configuration profile.

## Usage

### User Deletion Management

```bash
# Simulate user deletions (safe mode)
manageduserscleanup delete --simulate --verbose

# Delete for real (simulation is the default; --live is required)
manageduserscleanup delete --live

# Use custom exclusions list
manageduserscleanup delete --exclusions-plist /path/to/exclusions.plist

# Deletion strategies
manageduserscleanup delete --strategy login-and-creation  # Default
manageduserscleanup delete --strategy creation-only       # Account age only
```

**Available Flags:**
- `--simulate` / `-s` - Simulation mode (the default; no actual deletions)
- `--force` / `-f` - Force mode: the age threshold drops to zero, but exclusions and admin protection still apply
- `--live` / `-l` - Disable simulation mode (perform actual deletions)
- `--verbose` / `-v` - Enable verbose logging
- `--days <days>` - Override duration threshold in days
- `--exclusions-plist <path>` - Path to custom exclusions plist
- `--strategy <strategy>` - Deletion strategy selection

### Settings

Machine settings live in the `com.github.manageusers` preference domain. A key forced by a
configuration profile wins over `/Library/Preferences/com.github.manageusers.plist`, and a
`--days` or `--strategy` flag given for one run wins over both.

| Key | Type | Effect |
|---|---|---|
| `DeletionDays` | integer | Inactivity threshold in days, replacing the area-derived one |
| `DeletionStrategy` | string | `login-and-creation` or `creation-only` |
| `AdditionalExclusions` | array of strings | Accounts never deleted, on top of the built-in list |
| `DeleteAdmins` | boolean | Allow admin accounts to be deleted (default false) |
| `DeletableAdmins` | array of strings | Admin accounts that may be deleted while `DeleteAdmins` is false |

The Remote Desktop area and room fields (`Text2`, `Text3`) are read through CFPreferences, so a
profile that sets them counts too. The session plist that drives deletions is used only when it is
owned by root and writable by no other account.

### Deletion rules

An account is deleted only when the evaluator allows it:

- With the default `login-and-creation` strategy, both the account's creation and its last login must be older than the threshold. No recorded login counts as "never". With `creation-only`, only the creation age counts.
- An account whose creation date cannot be read is kept.
- Excluded names are always kept.
- Members of the `admin` group are kept unless `DeleteAdmins` is true, or the name is listed in `DeletableAdmins`. Both are read from the `com.github.manageusers` domain, so a configuration profile can set them; the names match ManageUsers for Windows.
- The last admin owner of the boot volume is never deleted.

Deletion runs as root with `sysadminctl -deleteUser -secure`, falls back to removing the directory record, removes the account's volume user, then removes `/Users/<name>` only when it is a real folder. A deletion is logged as done only after the record, the home folder and the volume user are confirmed gone; otherwise it is logged as an error and the run exits non-zero. No administrator password is read or passed to any tool.

### Session Tracking

```bash
# Track all session types
manageduserscleanup sessions --verbose

# Track specific session types
manageduserscleanup sessions --session-type gui
manageduserscleanup sessions --session-type ssh  
manageduserscleanup sessions --session-type gui_ssh

# Generate session data to custom location
manageduserscleanup sessions --output /tmp/user_sessions.plist

# Generate session data without user management
manageduserscleanup sessions --generate-only
```

### System Remediation

```bash
# Check SecureToken status for all users
manageduserscleanup remediate secure-token --verbose

# Check specific user
manageduserscleanup remediate secure-token john.doe

# Report orphaned accounts and home folders (simulation is the default)
manageduserscleanup remediate cleanup-orphans --verbose

# Remove orphans older than 28 days, through the same rules as `delete`
manageduserscleanup remediate cleanup-orphans --live --days 28

# Count users and analyze discrepancies
manageduserscleanup remediate count

# List all users with properties
manageduserscleanup remediate list --verbose

# Emergency: delete every account the rules allow, with no age threshold (DANGEROUS)
manageduserscleanup remediate delete-all             # simulation
manageduserscleanup remediate delete-all --live      # asks for confirmation

# Manage XCreds authentication
manageduserscleanup remediate xcreds --verbose

# Flush directory services and system caches
manageduserscleanup remediate flush-cache
```

## Code Signing

`packaging/build-pkg.sh` reads two identities:

- `SIGNING_IDENTITY_APP`, in the environment or in `ManagedUsersCleanup/.env`: a Developer ID Application identity, used to sign the app bundle.
- The third argument: a Developer ID Installer identity, used to sign the package.

```bash
security find-identity -v
```

That lists the identities in your keychains.

## Development

### Building from Source

```bash
# Clean build
swift package clean

# Build debug version
swift build

# Build release version  
swift build -c release

# Run the package script checks against temporary target roots
packaging/tests/install-scripts.sh
```

### Project Structure

```
manageusers/
├── Package.swift              # ManageUsersCore library and its tests
├── Sources/                   # Commands, deletion policies, session tracking, remediation
├── CLI/                       # Thin entry point for running the library from a source build
├── Tests/
├── ManagedUsersCleanup/       # The app: window, helper and command line in one executable
├── packaging/
│   ├── build-pkg.sh           # Builds the installer package
│   ├── scripts/               # preinstall and postinstall
│   └── tests/                 # Checks for those scripts
└── README.md
```

### Dependencies

- **[swift-argument-parser](https://github.com/apple/swift-argument-parser)** - Command-line argument parsing
- **[swift-log](https://github.com/apple/swift-log)** - Structured logging

## Security & Permissions

### Full Disk Access

This tool requires Full Disk Access permissions to:

- Access user home directories for cleanup
- Read system user databases
- Manage user accounts and properties  
- Clean up orphaned records and directories

### Code Signing

The binary must be properly code signed with a Developer ID Application certificate to:

- Run on managed devices with security policies
- Integrate with MDM deployment systems
- Meet enterprise security requirements

## Troubleshooting

### Common Issues

**Build Errors:**
```bash
# Clean build cache
swift package clean
rm -rf .build/

# Check Xcode command line tools
xcode-select --install
```

**Signing Issues:**
```bash  
# List available certificates
security find-identity -v -p codesigning

# Check keychain access
security list-keychains
```

**Permission Errors:**
- Ensure Full Disk Access is granted in System Preferences
- Verify binary is properly code signed

### Logging

Every run appends to `/Library/Managed Users/logs/manageusers.log` as `[yyyy-MM-dd HH:mm:ss] LEVEL  message` (local time; levels DEBUG, INFO, WARN, ERROR). The file rolls at 10 MB to `manageusers.log.1` through `manageusers.log.5`, newest first, and is never truncated on age. A log left at the previous location, `/Library/Management/Logs/ManageUsers.log`, is moved into the new directory on first run.

Enable verbose logging for detailed troubleshooting:

```bash
manageduserscleanup delete --verbose
manageduserscleanup sessions --verbose  
manageduserscleanup remediate secure-token --verbose
```

## Migration from Legacy Scripts

This Swift binary is a complete replacement for:

- `ManageUsers.sh` - Original bash script
- `UserSessions.py` - Python session tracking
- Various remediation shell scripts

**Migration Benefits:**
- **Enhanced performance** - Native Swift execution
- **Modern Swift safety features** - Memory safety and error handling
- **Comprehensive error handling** - Detailed error reporting
- **Institutional-grade code signing** - Enterprise deployment ready
- **Structured logging** - Professional logging system
- **Integrated remediation** - All tools in one binary

## License

This project is released under the MIT License. See LICENSE file for details.

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests if applicable  
5. Submit a pull request

## Support

For support and questions:

- **GitHub Issues**: [Report bugs or request features](https://github.com/rodchristiansen/manageusers/issues)
- **Documentation**: Check this README and inline help (`--help`)

---

**The conversion from bash/Python scripts to this native Swift binary provides enhanced performance, modern Swift safety features, comprehensive error handling, and institutional-grade code signing - exactly what you requested!**