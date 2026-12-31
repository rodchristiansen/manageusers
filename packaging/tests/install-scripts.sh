#!/bin/zsh --no-rcs
# Runs the package scripts against throwaway target roots and checks what they
# remove, keep and write. Nothing outside the temporary folder is touched: every
# run passes the folder as the install target, and the postinstall stops before
# launchd when the target is not the start-up volume.
#
# Usage: packaging/tests/install-scripts.sh
set -u

SCRIPTS="${0:A:h:h}/scripts"
APP_MACOS="/Applications/Utilities/Managed Users Cleanup.app/Contents/MacOS"
APP_EXECUTABLE="${APP_MACOS}/manageduserscleanup"
WORK=$(/usr/bin/mktemp -d) || exit 1
planted=()
cleanup() {
    local old_log
    for old_log in "${planted[@]}"; do
        [[ -L "${old_log}" ]] && /bin/rm -f "${old_log}"
    done
    /bin/rm -rf "${WORK}"
}
trap cleanup EXIT
failures=0

check() {
    if eval "$2"; then
        print -r -- "ok    $1"
    else
        print -r -- "FAIL  $1"
        failures=$((failures + 1))
    fi
}

new_root() {
    ROOT="${WORK}/$1"
    /bin/mkdir -p "${ROOT}/usr/local/bin" "${ROOT}/usr/local/manageusers" \
        "${ROOT}/Library/Management/Scripts" "${ROOT}/Library/LaunchDaemons" "${ROOT}/etc"
    print "keep me" > "${ROOT}/Library/Management/Scripts/Unrelated.sh"
    print "keep me" > "${ROOT}/usr/local/bin/othertool"
}

# The scripts read the macOS version from MANAGEUSERS_OS_VERSION when it is
# set, as they read the target from their third argument.
OS_VERSION=15.2
run() {
    MANAGEUSERS_OS_VERSION="${OS_VERSION}" "${SCRIPTS}/$1" pkg "${WORK}" "${ROOT}" / >/dev/null 2>&1
    rc=$?
}

absent() { [[ ! -e "$1" && ! -L "$1" ]]; }

# The scripts run as root, so they must not write in a folder other users can
# write to: a link planted there would make root write somewhere else. Older
# builds logged to these two names. Plant a link at each name that is free
# before any script runs; the last checks show nothing was written through it.
canary="${WORK}/canary"
: > "${canary}"
before=""
for name in manageusers-preinstall.log manageusers-postinstall.log; do
    old_log="/private/tmp/${name}"
    if [[ ! -e "${old_log}" && ! -L "${old_log}" ]] && /bin/ln -s "${canary}" "${old_log}" 2>/dev/null; then
        planted+=("${old_log}")
    fi
    before+="$(/usr/bin/stat -f '%N %z %m %Y' "${old_log}" 2>/dev/null)"$'\n'
done

# An upgrade from the layout the last builds left on macOS 14 and later: both
# paths are symlinks to the app's executable.
new_root linked
/bin/ln -s "${APP_EXECUTABLE}" "${ROOT}/usr/local/manageusers/manageusers"
/bin/ln -s "${APP_EXECUTABLE}" "${ROOT}/usr/local/bin/manageusers"
run preinstall
check "linked: preinstall exits 0" '[[ ${rc} -eq 0 ]]'
check "linked: /usr/local/bin/manageusers removed" 'absent "${ROOT}/usr/local/bin/manageusers"'
check "linked: /usr/local/manageusers removed" 'absent "${ROOT}/usr/local/manageusers"'
check "linked: another tool in /usr/local/bin kept" '[[ -f "${ROOT}/usr/local/bin/othertool" ]]'
check "linked: unrelated script in /Library/Management kept" '[[ -f "${ROOT}/Library/Management/Scripts/Unrelated.sh" ]]'

# The payload layout of those builds: a binary in its own folder, a symlink to
# it on the PATH.
new_root payload
print "binary" > "${ROOT}/usr/local/manageusers/manageusers"
/bin/ln -s /usr/local/manageusers/manageusers "${ROOT}/usr/local/bin/manageusers"
run preinstall
check "payload: /usr/local/bin/manageusers removed" 'absent "${ROOT}/usr/local/bin/manageusers"'
check "payload: /usr/local/manageusers removed" 'absent "${ROOT}/usr/local/manageusers"'

# The 2.x layout: a binary on the PATH and the ManageUsers.sh symlink to it.
new_root two
/bin/rmdir "${ROOT}/usr/local/manageusers"
print "binary" > "${ROOT}/usr/local/bin/manageusers"
/bin/ln -s /usr/local/bin/manageusers "${ROOT}/Library/Management/Scripts/ManageUsers.sh"
run preinstall
check "2.x: /usr/local/bin/manageusers removed" 'absent "${ROOT}/usr/local/bin/manageusers"'
check "2.x: ManageUsers.sh symlink removed" 'absent "${ROOT}/Library/Management/Scripts/ManageUsers.sh"'
check "2.x: unrelated script kept" '[[ -f "${ROOT}/Library/Management/Scripts/Unrelated.sh" ]]'
check "2.x: Scripts folder kept" '[[ -d "${ROOT}/Library/Management/Scripts" ]]'

# Things that are not ours: the legacy bash script, symlinks that point
# somewhere else, and another file in the tool's old folder.
new_root foreign
print "#!/bin/bash" > "${ROOT}/Library/Management/Scripts/ManageUsers.sh"
/bin/ln -s /opt/other/manageusers "${ROOT}/usr/local/bin/manageusers"
/bin/ln -s "${APP_EXECUTABLE}" "${ROOT}/usr/local/manageusers/manageusers"
print "keep me" > "${ROOT}/usr/local/manageusers/notes.txt"
run preinstall
check "foreign: legacy ManageUsers.sh script kept" '[[ -f "${ROOT}/Library/Management/Scripts/ManageUsers.sh" && ! -L "${ROOT}/Library/Management/Scripts/ManageUsers.sh" ]]'
check "foreign: symlink to another tool kept" '[[ -L "${ROOT}/usr/local/bin/manageusers" ]]'
check "foreign: our symlink in the old folder removed" 'absent "${ROOT}/usr/local/manageusers/manageusers"'
check "foreign: other file in the old folder kept" '[[ -f "${ROOT}/usr/local/manageusers/notes.txt" ]]'

new_root foreignlink
/bin/ln -s /opt/other/script.sh "${ROOT}/Library/Management/Scripts/ManageUsers.sh"
/bin/rmdir "${ROOT}/usr/local/manageusers"
/bin/mkdir -p "${ROOT}/opt/other"
/bin/ln -s "${ROOT}/opt/other" "${ROOT}/usr/local/manageusers"
run preinstall
check "foreign: ManageUsers.sh symlink to another script kept" '[[ -L "${ROOT}/Library/Management/Scripts/ManageUsers.sh" ]]'
check "foreign: a symlink in place of the old folder kept" '[[ -L "${ROOT}/usr/local/manageusers" ]]'

# A clean Mac: nothing to remove, nothing created.
new_root clean
/bin/rmdir "${ROOT}/usr/local/manageusers"
run preinstall
check "clean: preinstall exits 0" '[[ ${rc} -eq 0 ]]'
check "clean: nothing created in /usr/local" 'absent "${ROOT}/usr/local/manageusers" && absent "${ROOT}/usr/local/bin/manageusers"'

# A macOS older than the app supports: the preinstall refuses, and the tool
# that Mac already has stays exactly as it was.
new_root older
print "binary" > "${ROOT}/usr/local/manageusers/manageusers"
/bin/ln -s /usr/local/manageusers/manageusers "${ROOT}/usr/local/bin/manageusers"
/bin/ln -s /usr/local/bin/manageusers "${ROOT}/Library/Management/Scripts/ManageUsers.sh"
OS_VERSION=13.7.1
run preinstall
check "older macOS: preinstall refuses" '[[ ${rc} -ne 0 ]]'
check "older macOS: the old binary is kept" '[[ -f "${ROOT}/usr/local/manageusers/manageusers" ]]'
check "older macOS: the PATH symlink is kept" '[[ -L "${ROOT}/usr/local/bin/manageusers" ]]'
check "older macOS: the ManageUsers.sh symlink is kept" '[[ -L "${ROOT}/Library/Management/Scripts/ManageUsers.sh" ]]'
OS_VERSION=garbage
new_root garbage
print "binary" > "${ROOT}/usr/local/manageusers/manageusers"
run preinstall
check "unparseable version: preinstall refuses and removes nothing" '[[ ${rc} -ne 0 && -f "${ROOT}/usr/local/manageusers/manageusers" ]]'

# The minimum itself and a current macOS: the preinstall goes ahead.
for OS_VERSION in 14.0 26.2; do
    new_root "current-${OS_VERSION}"
    print "binary" > "${ROOT}/usr/local/manageusers/manageusers"
    /bin/ln -s /usr/local/manageusers/manageusers "${ROOT}/usr/local/bin/manageusers"
    run preinstall
    check "macOS ${OS_VERSION}: preinstall exits 0" '[[ ${rc} -eq 0 ]]'
    check "macOS ${OS_VERSION}: the old layout is removed" 'absent "${ROOT}/usr/local/manageusers" && absent "${ROOT}/usr/local/bin/manageusers"'
done
OS_VERSION=15.2

# The postinstall writes the PATH entry and creates no link.
new_root post
/bin/rmdir "${ROOT}/usr/local/manageusers"
print "plist" > "${ROOT}/Library/LaunchDaemons/com.github.manageusers.helper.plist"
run postinstall
check "postinstall: exits 0 on a target that is not the start-up volume" '[[ ${rc} -eq 0 ]]'
check "postinstall: paths.d names the app's MacOS folder" '[[ "$(/bin/cat "${ROOT}/etc/paths.d/manageusers")" == "${APP_MACOS}" ]]'
check "postinstall: paths.d is one line" '[[ "$(/usr/bin/wc -l < "${ROOT}/etc/paths.d/manageusers" | /usr/bin/tr -d " ")" == 1 ]]'
check "postinstall: no /usr/local/bin/manageusers" 'absent "${ROOT}/usr/local/bin/manageusers"'
check "postinstall: no /usr/local/manageusers" 'absent "${ROOT}/usr/local/manageusers"'
check "postinstall: no symlink anywhere in the target" '[[ -z "$(/usr/bin/find "${ROOT}" -type l)" ]]'
print "/somewhere/else" > "${ROOT}/etc/paths.d/manageusers"
run postinstall
check "postinstall: an edited paths.d entry is put back" '[[ "$(/bin/cat "${ROOT}/etc/paths.d/manageusers")" == "${APP_MACOS}" ]]'

# Every path that logs, once more, before the planted links are checked.
new_root logs
print "plist" > "${ROOT}/Library/LaunchDaemons/com.github.manageusers.helper.plist"
OS_VERSION=13.7.1
run preinstall
OS_VERSION=15.2
run preinstall
run postinstall
/bin/rm -f "${ROOT}/Library/LaunchDaemons/com.github.manageusers.helper.plist"
run postinstall
after=""
for name in manageusers-preinstall.log manageusers-postinstall.log; do
    after+="$(/usr/bin/stat -f '%N %z %m %Y' "/private/tmp/${name}" 2>/dev/null)"$'\n'
done
check "logging: a link planted at an old /private/tmp log name is not followed" '[[ ! -s "${canary}" ]]'
check "logging: nothing at the old /private/tmp log names is created or changed" '[[ "${before}" == "${after}" ]]'
check "logging: neither script names a temporary folder" '! /usr/bin/grep -Eq "(^|[^[:alnum:]_])(/private)?/(var/)?tmp(/|\"|\$| )|TMPDIR" "${SCRIPTS}/preinstall" "${SCRIPTS}/postinstall"'
missing_output=$(MANAGEUSERS_OS_VERSION=15.2 "${SCRIPTS}/postinstall" pkg "${WORK}" "${ROOT}" / 2>&1)
check "logging: messages go to the script's own output" '[[ "${missing_output}" == *"ERROR: helper LaunchDaemon plist not found"* ]]'

if (( failures > 0 )); then
    print -r -- "${failures} check(s) failed"
    exit 1
fi
print -r -- "All checks passed"
