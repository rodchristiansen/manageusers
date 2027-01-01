#!/bin/bash
# Builds the manageusers installer package: one app, one executable, no links.
#
# Layout:
#   /Applications/Utilities/Managed Users Cleanup.app  the Prefs / Run / Logs window;
#       Contents/MacOS/manageduserscleanup is also the command line and the
#       privileged helper
#   /etc/paths.d/manageusers                           puts Contents/MacOS on the PATH
#   /Library/LaunchDaemons/com.github.manageusers.helper.plist
#                                                      the helper's on-demand LaunchDaemon
# Data and logs live under /Library/Managed Users; the tool creates them.
# Nothing is installed in /usr/local, and nothing is a symlink.
#
# The app is built by ManagedUsersCleanup/Makefile (make app). Set
# SIGNING_IDENTITY_APP to have it sign the app bundle.
#
# Usage: packaging/build-pkg.sh <version> <output-dir> [installer-signing-identity]
set -euo pipefail

VERSION="${1:?version}"
OUT="${2:?output directory}"
SIGN="${3:-}"
IDENTIFIER="com.github.rodchristiansen.manageusers"
HELPER_LABEL="com.github.manageusers.helper"
APP_REL="Applications/Utilities/Managed Users Cleanup.app"
# The app's deployment target. The distribution refuses an older macOS, and the
# preinstall does the same before it removes anything.
MINIMUM_MACOS="14.0"

cd "$(dirname "$0")/.."
REPO="$(pwd)"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
ROOT="$WORK/root"
mkdir -p "$ROOT/Applications/Utilities" "$ROOT/Library/LaunchDaemons" "$ROOT/etc/paths.d"

# The command is the app's own executable, found through the PATH.
echo "/$APP_REL/Contents/MacOS" > "$ROOT/etc/paths.d/manageusers"
chmod 644 "$ROOT/etc/paths.d/manageusers"

# The app bundle runs the GUI and the helper from one executable, stamped with
# the package version (YYYY.MM.DD.HHMM, split into 2026.10.06 and 1342).
make -C "$REPO/ManagedUsersCleanup" app VERSION="$VERSION"
ditto "$REPO/ManagedUsersCleanup/build/pkg-root/$APP_REL" "$ROOT/$APP_REL"

# The command reports the version of the build it is part of, read from the
# app's Info.plist. Stop here if it says anything else.
reported=$("$ROOT/$APP_REL/Contents/MacOS/manageduserscleanup" --version)
if [[ "$reported" != "$VERSION" ]]; then
    echo "manageduserscleanup --version says '$reported', expected '$VERSION'" >&2
    exit 1
fi

# The system LaunchDaemon. The bundle's copy uses BundleProgram, which only
# SMAppService understands; launchd needs ProgramArguments. No RunAtLoad and no
# KeepAlive: launchd starts the helper only when the window connects to its
# Mach service, so installing the package runs nothing.
DAEMON="$ROOT/Library/LaunchDaemons/$HELPER_LABEL.plist"
cp "$ROOT/$APP_REL/Contents/Library/LaunchDaemons/$HELPER_LABEL.plist" "$DAEMON"
/usr/libexec/PlistBuddy -c "Delete :BundleProgram" "$DAEMON"
/usr/libexec/PlistBuddy -c "Set :ProgramArguments:0 /$APP_REL/Contents/MacOS/manageduserscleanup" "$DAEMON"
chmod 644 "$DAEMON"
if /usr/libexec/PlistBuddy -c "Print :RunAtLoad" "$DAEMON" >/dev/null 2>&1 \
    || /usr/libexec/PlistBuddy -c "Print :KeepAlive" "$DAEMON" >/dev/null 2>&1; then
    echo "The helper LaunchDaemon must stay on demand: remove RunAtLoad and KeepAlive" >&2
    exit 1
fi

# One executable and no links: stop if anything else got into the payload.
if [[ -n "$(find "$ROOT" -type l -print -quit)" || -e "$ROOT/usr" ]]; then
    echo "The payload must hold no symlinks and nothing under /usr" >&2
    exit 1
fi

# Clear extended attributes where possible so the payload carries none.
find "$ROOT" -exec xattr -s -c {} + 2>/dev/null || true

# Install the app where the payload says, never over a copy found elsewhere, and
# whatever version is already there: the package version is the one that counts.
pkgbuild --analyze --root "$ROOT" "$WORK/component.plist"
i=0
while /usr/libexec/PlistBuddy -c "Print :$i" "$WORK/component.plist" >/dev/null 2>&1; do
    for key in BundleIsRelocatable BundleIsVersionChecked; do
        /usr/libexec/PlistBuddy -c "Set :$i:$key false" "$WORK/component.plist" 2>/dev/null \
            || /usr/libexec/PlistBuddy -c "Add :$i:$key bool false" "$WORK/component.plist"
    done
    i=$((i + 1))
done
if [[ $i -eq 0 ]]; then
    echo "pkgbuild found no bundle to configure in $ROOT" >&2
    exit 1
fi

pkgbuild --root "$ROOT" --component-plist "$WORK/component.plist" --identifier "$IDENTIFIER" \
    --version "$VERSION" --ownership recommended --scripts packaging/scripts --install-location / \
    "$WORK/component.pkg"
# Build the distribution by hand so it can carry the minimum macOS: Installer
# then refuses an older Mac before any script runs.
productbuild --synthesize --package "$WORK/component.pkg" "$WORK/distribution.xml"
/usr/bin/sed -i '' "s|</installer-gui-script>|    <volume-check><allowed-os-versions><os-version min=\"$MINIMUM_MACOS\"/></allowed-os-versions></volume-check>\\
</installer-gui-script>|" "$WORK/distribution.xml"
if ! grep -q "<os-version min=\"$MINIMUM_MACOS\"/>" "$WORK/distribution.xml"; then
    echo "Could not set the minimum macOS in the distribution" >&2
    exit 1
fi
if [[ -n "$SIGN" ]]; then
    productbuild --distribution "$WORK/distribution.xml" --package-path "$WORK" \
        --identifier "$IDENTIFIER" --version "$VERSION" \
        --sign "$SIGN" --timestamp "$OUT/ManageUsers-${VERSION}.pkg"
else
    productbuild --distribution "$WORK/distribution.xml" --package-path "$WORK" \
        --identifier "$IDENTIFIER" --version "$VERSION" \
        "$OUT/ManageUsers-${VERSION}.pkg"
fi
echo "Built $OUT/ManageUsers-${VERSION}.pkg"
