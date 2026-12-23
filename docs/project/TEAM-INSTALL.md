# Squirky team installation

Start with the app. The optional audio installer requires Apple silicon and
belongs only on Macs that need software volume for an external speaker. Ask
the release owner for the expected version, build number, Developer ID Team
ID and SHA-256 digest through a trusted channel. A checksum bundled with a
download can catch corruption but cannot authenticate its sender.

Check `RELEASE-MANIFEST.json` for the build and signature information.
Stop if the archive is labeled **INTERNAL PREVIEW**, macOS declines to open it,
or the identity or digest is wrong. Never disable Gatekeeper or install a
developer’s local signing certificate to work around a warning. Use the
approved release only. The release owner’s process is at the end of this guide.

## Requirements and monitor support

- This package uses the architectures recorded in `RELEASE-MANIFEST.json`.
  The current local binaries are Apple Silicon (`arm64`), not Intel/universal.
- The project declares macOS 12 as its deployment minimum. That declaration is
  not a compatibility test of every feature on every macOS version.
- Window snapping and native screenshots require the corresponding macOS
  window access and Screen Recording permissions for Squirky.
- Monitor support depends on the connection, dock and capabilities. Native Mac
  speaker controls use macOS volume; external outputs without writable volume
  can use the optional software audio driver for an explicitly chosen physical
  HDMI, DisplayPort or USB output. Outputs exposing native writable volume keep
  their native controls; aggregate, virtual and loopback routes are excluded
  from the external-monitor candidates. USB audio eligibility does not prove
  the endpoint belongs to the monitor; choose it explicitly and test it.
- Hardware brightness requires a supported DDC/CI path and unambiguous display
  mapping. Squirky only attempts hardware DDC when exactly one external
  display is connected, a unique IOAV service is found, and a brightness read
  succeeds. With multiple external
  displays or no validated hardware path, it uses software dimming. Choose the
  display explicitly; its choice is remembered by display UUID. Software
  dimming does not lower physical backlight power. A monitor that cannot receive DDC commands cannot acquire
  hardware control merely by installing this app. HDR behavior is not tested
  by this package. Do not change monitor modes as an installation step.
- Only one physical destination is forwarded by the Squirky Audio device at
  a time. Unsupported formats/routes may not play; use a native output if needed.

## Install and first run

After the release owner approves the build for your pilot Mac:

1. Compare the archive digest with the approved SHA-256 value. Extract
   the ZIP in Finder. `SHA256SUMS.txt` covers the files inside the package.
2. Quit another copy of Squirky and copy `Squirky.app` into Applications.
   Launch that installed copy. The app runs in the menu bar, without
   requiring a permanent Dock icon.
3. On macOS 27.3 or later, open **Permission setup…** in Squirky.
   Use **Select saved apps** to check open apps from saved groups, or select
   individual apps. Review the list and click **Request access**. Use **Choose Apps**
   if prompted. Squirky checks grants again and looks for matching stacks.
   Access allows reading and interacting with controls in each approved app.
   Selected apps is the default. Leave sensitive apps out. The optional
   **System-wide** request covers future apps too. It allows full control of the
   Mac including app data and keyboard input. Selecting that tab never grants
   permission. Approval and revocation happen in macOS Privacy & Security.
   Older systems require broad Accessibility for
   window management. You can leave window management off on any version.
   To capture across displays, choose **Permission setup… → Request screen access**.
   Approve the macOS prompt. If previously declined, use **Screen Recording settings…**,
   enable Squirky, and reopen the app if prompted. Retry the capture yourself.
   The setup panel never initiates a capture or requests permission on launch.
   With keyboard controls on, hold Control + Option + Command and use Left/Right
   for volume, M for mute or Down/Up for external brightness. Normal media keys
   stay with macOS in shortcut mode. Global keystroke monitoring, dismissal on
   paste and some gestures may be unavailable. Dock badges need Dock access.
4. Open Squirky' menu → **Audio and display controls…**. **Follow macOS speaker selection** keeps keyboard volume and the app aligned with macOS Sound. Physical external outputs without writable volume appear as **Squirky Audio** after bridging; native outputs retain native controls. System alert selection stays separate. Automatic brightness follows the screen under the pointer, including the laptop; select a fixed display if desired. Choose the desired
   speakers and external display using the controls available in this build.
   Start at a low level and use **Test sound**. Verify actual playback, mute,
   volume keys and brightness keys on your specific hardware before enabling
   automatic reconnect behavior for everyday use.
5. Create layouts separately for each display. Test a screenshot region on
   every display and paste it somewhere private to confirm capture permission.

For unsupported hardware, switch macOS back to a native physical speaker output
and report the monitor model, cable/dock, Mac model and macOS version. A successful
slider readback alone is not proof that physical speakers or brightness work.

## Optional audio driver

For an HDMI or other fixed-volume speaker, open **Audio and display controls…**
and select **Install Squirky Audio… → Open Installer**. Full DMGs carry this
installer inside Squirky.app. The team ZIP instead supplies
`Optional audio driver/SquirkyAudio.pkg` separately when built with audio.
Brightness never requires this package. The driver requires administrator
approval, installs `SquirkyAudio.driver` in
`/Library/Audio/Plug-Ins/HAL`, and briefly restarts system audio. **Do not install
or update it during a call or recording.** It keeps one previous Squirky driver
rollback when replacing an existing installation. It does not uninstall
MonitorControl, Proxy Audio Device, or other utilities.

After installation, explicitly configure the connected physical speaker
output in Squirky and choose the managed **Squirky Audio** route. Confirm sound
before relying on it. The virtual device stays silent if its destination is
absent. Selecting another physical output in macOS should allow normal native
playback without using the companion.

Teams and other call apps can pin their own speaker independently of macOS.
Choose the managed Squirky output in that app for managed external volume,
or choose MacBook speakers inside the call app when moving a call there.
Changing the macOS selector cannot be assumed to redirect a pinned call app.

To remove the audio driver, first choose a native output for both media and
system sounds and stop calls/recordings. Quit Squirky. An administrator can
then remove only `/Library/Audio/Plug-Ins/HAL/SquirkyAudio.driver` and restart
the Mac. See `TEAM-MAINTENANCE.md` for the managed removal workflow.

## Keyboard, Logitech and browser capture

- Capture uses Command–Shift–X. Logitech button mappings are configured in each
  person's Logi Options+ profiles; the developer's mappings are not included.
  Record the complete shortcut physically and check per-app overrides.
- Brightness/media keys depend on the keyboard and macOS permissions. Verify
  the selected target rather than assuming a monitor model is supported.
- Full-page browser capture is optional and currently requires Python 3 and the
  browser companion. Extract `Squirky-Corresponding-Source.zip`, read
  `browser-extension/README.md`, and run `scripts/install-browser-capture-host.sh`
  from that source directory. It installs only into the current user's browser
  support directories; review the script and browser permissions first. Load
  the extension explicitly in Chrome/Edge/Brave. Safari/Firefox full-page capture
  is not provided by this companion. Region/window capture works independently.

## Feedback and source

For the pilot, verify speaker switching, low-volume playback, reconnect recovery,
brightness target, captures, and tab switching before using them in a meeting.
Keep the native macOS speaker selector available as the fallback.

`Squirky-Corresponding-Source.zip` contains build sources, tests, build/install
scripts and retained license notices, with a source hash manifest. Source is provided under the retained licenses, including
GPL-3 for Squirky/Macshot-derived code and the driver's third-party notices.
The Developer ID release builds directly from a Git export of the commit in
`RELEASE-MANIFEST.json`. Local preview packages may include tracked edits and
prebuilt binaries with no proven correspondence to that snapshot.

The source excludes private project history and Git metadata. The source
README's project-history links may therefore be absent; use this guide for the
pilot and the Xcode project/build scripts for rebuilding. No signing private
keys or Apple account credentials are included.


## Release owner procedure

Use an Apple Silicon build Mac with Xcode and Python 3.9 or later. Keep a
release ledger with the last distributed integer build number, commit, Xcode
version and archive SHA-256. Increase the build number even for a hotfix.
Use up to nine digits and set the previous build to zero only on first issue.

1. Check out the intended commit on a clean `main`. Review the changes, app
   permissions and contents of the source export. Run `bash scripts/verify-team.sh`.
   Use this offline check for a proposed version and build number. It checks
   committed source inputs without compiling, contacting Apple or writing a release.

   ```sh
   python3 scripts/release-team.py ../Squirky-Releases --dry-run \
     --version 1.0.0 --previous-build 1 --build 2
   ```

2. Confirm the release Mac has a valid Developer ID Application certificate
   and the approved team’s Keychain profile for `notarytool`. The optional
   driver package also needs Developer ID Installer. Follow
   [Apple’s notarization instructions](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
   Keep keys and account credentials out of the repository.
3. For an authorized submission, substitute the approved team and profile.
   Append `--with-audio` only when testing the separate audio installer.
   This submits executable products to Apple. It never installs software or
   distributes files to teammates.

   ```sh
   python3 scripts/release-team.py ../Squirky-Releases --submit \
     --version 1.0.0 --previous-build 1 --build 2 \
     --team "$APPLE_TEAM_ID" --profile "$NOTARY_PROFILE"
   ```

4. The release script runs the check suite in a clean source export, builds
   from that export, confirms signing identities and hardened runtime, and
   requires accepted notarization. It staples tickets, reopens the ZIP,
   compares payload hashes and checks stapled tickets and Gatekeeper before
   copying to the output directory. Retain the release manifest and source
   with the archive. Signing timestamps and tickets vary across builds.
5. On a clean pilot Mac, download the ZIP through the intended distribution
   channel. Check the SHA-256 from the trusted channel. Inside the extracted
   folder, run `shasum -a 256 -c SHA256SUMS.txt` if command-line tools are
   available. Verify first launch, permission denial and recovery, setup,
   updating, rollback and removal. For audio, check physical sound output
   and recovery after sleep and a dock change. Keep the previous approved
   artifact available. See `TEAM-MAINTENANCE.md` for maintenance commands.

For engineering inspection only, `bash scripts/package-team-release.sh --app-only
../Squirky-Previews` packages a local prebuilt app without requiring an
installed driver. This preview workflow does not sign for distribution,
notarize or establish binary provenance. Keep preview files local.

## Universal download for direct distribution

Use a clean main checkout on the signing Mac. Never ship a personal build.
The standard DMG includes the optional Apple silicon HAL installer inside
the universal app. Sign the driver with Developer ID Application and the
package with Developer ID Installer for the same team. The release tool verifies
the notarized package before embedding and checks it again on the mounted DMG.
Only the explicit flag `--app-only` omits the audio installer.
An unsigned rehearsal package is only used inside a disposable test image.
In Xcode → Settings → Apple Accounts → Manage Certificates, create a Developer
ID Application identity for the enrolled team if one is missing. The signature
exposes the certificate holder's name. Review this before public distribution.

Run `scripts/setup-notary.command` in Terminal. With multiple teams, use
`xcrun notarytool store-credentials Squirky --team-id "$TEAM_ID" --apple-id "$APPLE_ID"`
directly for the intended team. Enter an app-specific password only at Apple's
secure prompt. Keep the Keychain and private signing keys outside the repository.

For example, set TEAM_ID locally and update the release numbers each time.

```sh
python3 scripts/release-team.py ../Squirky-Releases --rehearse-dmg \
  --version 0.1.1 --build 5 --previous-build 4
python3 scripts/release-team.py ../Squirky-Releases --submit --dmg \
  --version 0.1.1 --build 5 --previous-build 4 --team "$TEAM_ID" --profile Squirky
```

Rehearsal discards its ad hoc image. Submission signs the app with Hardened
Runtime and a secure timestamp, notarizes and staples the app, then signs,
notarizes and staples the disk image. It checks Gatekeeper and the mounted
payload before exporting the DMG and SHA-256 file. The image carries licenses
and corresponding source. Neither command installs or publishes anything.
Test a browser download on a separate Mac before replacing the preview links.

### Update checks

Starting in 0.1.2, Squirky checks https://squirkyapp.github.io/ once a day by
default and retries hourly after a failed check while running. GitHub receives
a normal web request. No layouts, screenshots or device identifiers are added.
Settings → Updates lets you disable automatic checks or check now. A menu item
appears when a new build is available. Installation remains manual.

Publish the verified signed DMG and checksum first, then update the primary
download link in both copies of index.html. Use Squirky-X.Y.Z-BUILD-mac.dmg
with increasing build numbers. Run scripts/check-updates.sh against the
published page before announcing a release. Older builds need a manual update.

### Isolated check for permission recovery

Use a test Mac or a disposable macOS VM with no existing Squirky installation.
Keep the daily-use installation intact. Use two nonsensitive sample windows
that support resizing, such as TextEdit and Preview with blank documents.

1. Start with window access off. Confirm the menu opens. Decline the optional
   system-wide request and confirm no apps gained access.
2. Open both sample windows before approving either. Authorize just TextEdit.
   Confirm that only TextEdit snaps, then close the setup window.
3. In System Settings, grant Preview access as well. Return directly to Preview.
   Snap the existing window into the same zone. Check for two tabs, switch
   between them, and confirm the active title bar is unobstructed.
4. Reopen setup several times. Verify the strip stays stable. Revoke Preview
   in System Settings, return to the desktop, then grant it again. Verify
   that movement tracking stops and resumes without restarting the app.
5. Sleep and wake, then confirm both windows still respond. Record OS version,
   app build, grant scope and outcomes. Keep window titles out of reports.

Screen capture has independent permission. The system-wide control option is
unnecessary for this test. A simulated permission test does not certify live
macOS consent or window behavior.
