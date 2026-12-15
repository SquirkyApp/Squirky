# Squirky team maintenance

These instructions cover an existing Apple Developer ID installation in `/Applications`. See the team install guide for first-time setup. The maintenance tool intentionally refuses the locally signed development app and driver. Never disable Gatekeeper or install the developer's local signing certificate.

## Prepare

1. Obtain the expected Apple Team ID, approved release build, archive digest and a trusted copy of `manage-team-install.sh` from IT. Compare the digest with `shasum -a 256` before extracting the archive. A checksum delivered alongside an untrusted file cannot establish who sent it.
2. Keep the previous approved archive. Back up user data before a downgrade or a release that changes stored settings. Save edits and quit Squirky in all sessions. Wait for any recording or meeting to finish.
3. Use a logged-in administrator with write access to Applications. Run app maintenance without sudo. If company policy prevents changes, contact IT. The tool never initiates a download. macOS trust checks may need network access if notarization information is unavailable locally.

## Update or roll back

From the verified release directory containing the maintenance script and app, replace the example ID with the one IT provided. The first command validates the replacement without modifying the installation. Check the reported build against the approved release before running the second command.

```bash
TEAM=ABCDE12345
/bin/bash ./manage-team-install.sh update "$TEAM" "$PWD/Squirky.app"
/bin/bash ./manage-team-install.sh update "$TEAM" "$PWD/Squirky.app" --apply
```

The tool checks the bundle identity and pinned signing team of both apps. It requires a higher integer build for updates, a compatible native architecture and macOS version, Hardened Runtime, notarization and Gatekeeper approval for the replacement. It rechecks the staged copy, atomically exchanges the app directories and verifies the installed app. Failed final validation triggers an immediate swap back. The tool prints its staging path for recovery. If interrupted, ask IT to inspect both copies before moving anything. On success the prior copy goes to Trash.

Open Squirky from Applications. Check version, permissions, layouts, tab order, screenshot capture and speaker selection. If the new app fails the pilot checks, quit it and use the trusted maintenance script with the prior **approved** app. Update the example path below.

```bash
PRIOR="$HOME/Downloads/PreviousRelease/Squirky.app"
/bin/bash ./manage-team-install.sh rollback "$TEAM" "$PRIOR"
/bin/bash ./manage-team-install.sh rollback "$TEAM" "$PRIOR" --apply
```

Rollback requires a lower signed build and repeats the replacement checks. It changes only the app. It cannot reverse data migrations, browser extension upgrades or HAL driver changes. Restore a compatible backup if the previous app cannot read newer settings. Keep separate pilot and stable release lists with IT. Do not roll back to a revoked or withdrawn version.

## Remove the optional audio driver

First select physical speakers for both output and sound effects in macOS Sound. Check call apps for pinned Squirky speaker choices. End recordings and calls, disable Start at login if removing the app, quit Squirky on all accounts and confirm the physical speakers play normally.

```bash
/bin/bash ./manage-team-install.sh remove-driver "$TEAM"
```

For the privileged step, IT should deploy the reviewed script to a root-owned location that other users cannot edit. The example assumes IT installed that copy in `/Library/Management/Squirky`. Do not run an unverified downloaded script as root.

```bash
sudo /bin/bash /Library/Management/Squirky/manage-team-install.sh remove-driver "$TEAM" --apply
```

This checks the expected driver signature, bundle identifier and physical routes and moves only `/Library/Audio/Plug-Ins/HAL/SquirkyAudio.driver` to `/private/var/root/SquirkyAudio.driver.disabled`. A prior disabled copy blocks replacement. Restart the Mac to unload the driver. Check that Squirky Audio has disappeared and native media and alerts play. IT can then discard the disabled copy and any prior installer backup at `/Library/Application Support/Squirky/AudioDriverRollback/SquirkyAudio.driver` after review. Reinstall with an approved signed installer if needed. Other drivers, system installer receipts and user preferences remain untouched.

## Remove the application and companion

1. Disable **Start at login** and quit Squirky. Review the audio removal steps above if the driver is installed. Removing just the app leaves the driver installed.
2. Run the following commands with the verified script. The second moves the app to Trash.

```bash
/bin/bash ./manage-team-install.sh uninstall "$TEAM"
/bin/bash ./manage-team-install.sh uninstall "$TEAM" --apply
```

3. In each browser profile where enabled, remove **Squirky Full Page Capture**. Quit the browsers. In Finder, use Go to Folder and open `~/Library/Application Support`. Remove only the file `org.squirky.app.capture.json` inside each applicable folder below after checking that its path points to the Squirky capture host.
   - `Google/Chrome/NativeMessagingHosts`
   - `Microsoft Edge/NativeMessagingHosts`
   - `BraveSoftware/Brave-Browser/NativeMessagingHosts`

   Move `Squirky/BrowserCapture` to Trash. Keep its parent folder if retaining screenshots. Repeat per user where installed.
4. Review System Settings for Login Items, Accessibility and Screen Recording permissions. Remove Squirky entries if present. Remove any Squirky shortcuts you configured in Logi Options+ and Stream Deck. Verify normal window behavior, audio and keyboard controls.

### Optional data removal

By default your work remains on the Mac. To remove data, first export wanted screenshots, recordings and layouts. With the app closed, review `~/Library/Application Support/Squirky` (including captures and diagnostics) and `~/Library/Application Support/org.squirky.app` (including layouts and history). Only move them to Trash if the user wants that data removed. Clear preferences with `defaults delete org.squirky.app` as the affected user. Review files exported to other folders separately. Never delete a shared browser or audio plug-in directory.
