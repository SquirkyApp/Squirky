#!/bin/bash
# Test only isolated fixtures. Never invoke an --apply command on a live path.
set -euo pipefail
source "$(cd "$(dirname "$0")" && pwd)/manage-team-install.sh"
work="$(mktemp -d -t squirky-maintenance)"
trap '/usr/bin/find "$work" -depth -delete' EXIT
reject() {
    if ( "$@" ) >/dev/null 2>&1; then die "Unexpectedly accepted $*"; fi
}
check_direction update 123 124
check_direction rollback 124 123
reject check_direction update 123 123
reject check_direction update 123 122
reject check_direction rollback 123 124
reject check_direction update 123 0124
reject check_direction update 123 '99+82'
reject main update 'bad team' /tmp/Squirky.app
reject main rollback ABCDE12345
reject main uninstall ABCDE12345 --unknown
mkdir "$work/Applications" "$work/download"
installed="$work/Applications/Squirky.app"
candidate="$work/download/Squirky.app"
mkdir "$installed" "$candidate"
echo 11 > "$installed/build"; echo 12 > "$candidate/build"
team=ABCDE12345
reject verify_identity "$candidate" org.squirky.app
ln -s "$candidate" "$work/link"
reject verify_identity "$work/link" org.squirky.app
route() {
    printf '{"SPAudioDataType":[{"_items":[{"coreaudio_default_audio_output_device":"spaudio_yes","coreaudio_default_audio_system_device":"%s","coreaudio_device_transport":"coreaudio_device_type_%s"}]}]}' "$1" "$2" | check_audio_routes
}
route spaudio_yes builtin
reject route spaudio_yes virtual
reject route no usb
reject route spaudio_yes unknown

# Stub trust, process checks and Trash only inside this fixture process.
app_build() { cat "$1/build"; }
require_quit() { :; }
trash_item() { [[ "$1" == "$work"/Applications/.squirky-update.* ]]; }
verify_candidate() {
    [[ "$(app_build "$1")" == "$expected" ]] || die 'Wrong fixture build'
    if [[ "$1" == "$installed" && "$fail_verification" == yes ]]; then die 'Injected post-install failure'; fi
}
action=update; apply=no; fail_verification=no
update_app "$installed" "$candidate"
[[ "$(app_build "$installed")" == 11 ]]
apply=yes
update_app "$installed" "$candidate"
[[ "$(app_build "$installed")" == 12 ]]
echo 11 > "$candidate/build"
action=rollback
update_app "$installed" "$candidate"
[[ "$(app_build "$installed")" == 11 ]]
echo 13 > "$candidate/build"
action=update; fail_verification=yes
reject update_app "$installed" "$candidate"
[[ "$(app_build "$installed")" == 11 ]]
reject rename_bundle "$installed" "$candidate" 4
[[ "$(app_build "$installed")" == 11 && "$(app_build "$candidate")" == 13 ]]
echo 'PASS: update direction, identity rejection, physical routes, dry run, atomic replacement, rollback, failed verification restoration, exclusive removal'
