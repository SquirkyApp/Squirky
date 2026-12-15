#!/bin/bash
# Maintainer-distributed offline tool. Use the expected Team ID from IT.
# No automatic downloads, profile writes, permission changes or forced quits.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
umask 077

die() { printf 'Squirky: %s\n' "$*" >&2; exit 1; }
usage() {
    cat <<'HELP'
Usage (read-only unless --apply is last):
  bash manage-team-install.sh update TEAMID /absolute/path/Squirky.app [--apply]
  bash manage-team-install.sh rollback TEAMID /absolute/path/Squirky.app [--apply]
  bash manage-team-install.sh uninstall TEAMID [--apply]
  bash manage-team-install.sh remove-driver TEAMID [--apply]
Quit Squirky first. Only remove-driver --apply requires administrator privileges.
HELP
}

valid_build() { [[ "$1" =~ ^[1-9][0-9]{0,8}$ ]]; }
check_direction() {
    valid_build "$2" && valid_build "$3" || die 'Expected integer builds from 1 through 999999999.'
    case "$1" in
        update) (( $3 > $2 )) || die 'An update must increase the build number.' ;;
        rollback) (( $3 < $2 )) || die 'Rollback requires a previous approved build.' ;;
        *) die 'Unknown version operation.' ;;
    esac
}

verify_identity() {
    local path="$1" bundle="$2" req
    [[ -d "$path" && ! -L "$path" && -f "$path/Contents/Info.plist" ]] || die "Missing or linked bundle at $path."
    req="anchor apple generic and identifier \"$bundle\" and certificate leaf[subject.OU] = \"$team\" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
    /usr/bin/codesign --verify --strict --deep "$path" || die "Invalid signed contents in $path."
    /usr/bin/codesign --verify --strict -R="$req" "$path" || die "Wrong Developer ID team or bundle at $path."
    [[ "$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$path/Contents/Info.plist")" == "$bundle" ]] ||
        die 'Unexpected Info.plist identity.'
}

app_build() {
    verify_identity "$1" org.squirky.app
    /usr/bin/plutil -extract CFBundleVersion raw -o - "$1/Contents/Info.plist" || die 'Missing build number.'
}

verify_candidate() {
    local path="$1" build
    build="$(app_build "$path")" || die 'Cannot verify candidate.'
    [[ "$build" == "$expected" ]] || die 'Candidate build changed during staging.'
    /usr/bin/codesign -dv --verbose=4 "$path" 2>&1 | /usr/bin/grep -E 'flags=.*runtime' >/dev/null ||
        die 'Hardened Runtime required.'
    /usr/bin/codesign --verify --strict -R='notarized' "$path" || die 'Cannot confirm notarization.'
    /usr/sbin/spctl --assess --type execute "$path" || die 'Gatekeeper refused the app.'
    # Check native architecture without requiring Xcode on the user's Mac.
    /usr/bin/osascript -l JavaScript -e '
        ObjC.import("Foundation")
        function run(args) {
            const app = $.NSBundle.bundleWithPath(args[0])
            const arch = args[1] === "arm64" ? 16777228 : 16777223
            if (!ObjC.deepUnwrap(app.executableArchitectures).includes(arch))
                throw Error("No native binary for this Mac")
            const os = ObjC.unwrap(app.objectForInfoDictionaryKey("LSMinimumSystemVersion"))
            if (!/^\d+(\.\d+){0,2}$/.test(os)) throw Error("Invalid minimum system version")
            const v = os.split(".").map(Number)
            if (!$.NSProcessInfo.processInfo.isOperatingSystemAtLeastVersion({
                majorVersion:v[0], minorVersion:v[1]||0, patchVersion:v[2]||0
            })) throw Error("This Mac needs a newer macOS")
        }' "$path" "$(/usr/bin/uname -m)" || die 'Compatibility check failed.'
}

require_quit() {
    local status=0
    /usr/bin/pgrep -x Squirky >/dev/null || status=$?
    [[ $status != 0 ]] || die 'Save edits and quit Squirky in every session before applying.'
    [[ $status == 1 ]] || die 'Process inspection failed.'
}

# A single rename keeps the installed path intact even across a crash.
rename_bundle() {
    /usr/bin/osascript -l JavaScript -e '
        ObjC.bindFunction("renamex_np", ["int",["char *","char *","unsigned int"]])
        function run(args) {
            if ($.renamex_np(args[0],args[1],Number(args[2])) !== 0)
                throw Error("Atomic rename refused. Check permissions and destination.")
        }' "$1" "$2" "$3"
}

trash_item() {
    /usr/bin/osascript -l JavaScript -e '
        ObjC.import("Foundation")
        function run(args) {
            const url = $.NSURL.fileURLWithPath(args[0])
            if (!$.NSFileManager.defaultManager.trashItemAtURLResultingItemURLError(url,null,null))
                throw Error("Could not move item to Trash")
        }' "$1"
}

update_app() {
    local installed="$1" candidate="$2" old expected stage
    [[ "$candidate" == /*/Squirky.app && ! "$candidate" -ef "$installed" ]] || die 'Specify the absolute path of another Squirky.app.'
    old="$(app_build "$installed")"
    expected="$(app_build "$candidate")"
    check_direction "$action" "$old" "$expected"
    verify_candidate "$candidate"
    printf '%s build %s to %s for team %s. Settings and driver will be preserved.\n' "$action" "$old" "$expected" "$team"
    [[ "$apply" == yes ]] || return 0
    require_quit
    stage="$(/usr/bin/mktemp -d "${installed%/*}/.squirky-update.XXXXXXXX")"
    printf 'Staging in %s\n' "$stage"
    /usr/bin/ditto "$candidate" "$stage/Squirky.app"
    verify_candidate "$stage/Squirky.app"
    require_quit
    [[ "$(app_build "$installed")" == "$old" ]] || die 'Installed build changed during staging.'
    rename_bundle "$stage/Squirky.app" "$installed" 2
    if ! (set -e; verify_candidate "$installed"); then
        rename_bundle "$stage/Squirky.app" "$installed" 2 || die "Recovery needed. Previous build retained in $stage."
        die "Restored the previous build. Inspect the failed candidate in $stage."
    fi
    trash_item "$stage" || die "Replacement verified. Move the previous copy in $stage to Trash manually."
    printf 'Verified build %s installed. Open Squirky from Applications.\n' "$expected"
}

check_audio_routes() {
    /usr/bin/osascript -l JavaScript -e '
        ObjC.import("Foundation")
        const data = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile
        const rows = JSON.parse(ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data,$.NSUTF8StringEncoding))).SPAudioDataType
        const devices = rows.reduce((a,group) => a.concat(group._items || []),[])
        for (const role of ["system","output"]) {
            const active = devices.filter(d => d["coreaudio_default_audio_"+role+"_device"] === "spaudio_yes")
            if (active.length !== 1 ||
                !/^coreaudio_device_type_(builtin|usb|hdmi|displayport|thunderbolt|bluetooth)$/.test(active[0].coreaudio_device_transport))
                throw Error("Select physical speakers for both media and system sounds")
        }'
}

remove_driver() {
    local driver=/Library/Audio/Plug-Ins/HAL/SquirkyAudio.driver
    local disabled=/private/var/root/SquirkyAudio.driver.disabled dir
    for dir in /Library /Library/Audio /Library/Audio/Plug-Ins /Library/Audio/Plug-Ins/HAL; do
        [[ -d "$dir" && ! -L "$dir" ]] || die 'Unexpected audio directory.'
    done
    verify_identity "$driver" org.squirky.AudioDriver
    /usr/sbin/system_profiler SPAudioDataType -json | check_audio_routes || die 'Could not verify physical audio routes.'
    printf 'Will move only %s outside HAL. End calls first. Restart the Mac afterwards.\n' "$driver"
    [[ "$apply" == yes ]] || return 0
    [[ $EUID == 0 ]] || die 'Administrator privileges required for driver removal.'
    require_quit
    [[ ! -e "$disabled" && ! -L "$disabled" ]] || die "Review prior disabled driver at $disabled before continuing."
    rename_bundle "$driver" "$disabled" 4
    printf 'Driver disabled at %s. Restart your Mac to unload the driver.\n' "$disabled"
}

main() {
    if [[ "${1:-}" == --help ]]; then usage; return; fi
    [[ $# -ge 2 ]] || { usage; exit 2; }
    local action="$1" team="$2" apply=no candidate installed=/Applications/Squirky.app
    shift 2
    [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || die 'Provide the 10-character Team ID approved by IT.'
    case "$action" in
        update|rollback) [[ $# -gt 0 ]] || die 'Missing app path.'; candidate="$1"; shift ;;
        uninstall|remove-driver) ;;
        *) usage; exit 2 ;;
    esac
    if [[ $# == 1 && "$1" == --apply ]]; then apply=yes
    elif [[ $# != 0 ]]; then die 'Unexpected argument.'; fi
    if [[ "$action" == remove-driver ]]; then remove_driver; return; fi
    [[ "$apply" == no || $EUID != 0 ]] || die 'Use a logged-in Mac administrator without sudo for app changes.'
    if [[ "$action" == uninstall ]]; then
        verify_identity "$installed" org.squirky.app
        echo 'Will move Squirky.app to Trash. User data, browser companion and audio driver will remain.'
        if [[ "$apply" == yes ]]; then require_quit; trash_item "$installed"; fi
    else
        update_app "$installed" "$candidate"
    fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
