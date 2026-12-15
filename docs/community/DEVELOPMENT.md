# Build your first Squirky change

Use a Mac with a full Xcode installation, Git and a logged-in desktop session. The project declares macOS 12.0 as its deployment target and uses Swift 5 language mode. Individual tools can require newer macOS versions. An unsigned compile is a useful first check even if you have no signing identity, external monitor or extra hardware.

## Start with one small test

From the repository root, run the following in Terminal.

```sh
xcodebuild -version
xcrun --find swiftc
bash scripts/check-zone-tabs.sh
```

The last command compiles the tab rules and display coordinates into a temporary executable. Look for the passing stack resize checks. If Xcode tools are unavailable, open Xcode to finish setup and select the installed Xcode under **Settings → Locations → Command Line Tools**.

## Compile the app

```sh
work="$(mktemp -d)"
xcodebuild -project Squirky.xcodeproj -scheme Squirky \
  -configuration Debug -derivedDataPath "$work" \
  CODE_SIGNING_ALLOWED=NO build
ls "$work/Build/Products/Debug/Squirky.app/Contents/MacOS/Squirky"
```

This builds into a fresh temporary directory. It does not install the app or replace any audio components. The expected result is `BUILD SUCCEEDED` and a path to the executable. A successful compile alone does not verify that the app can launch or receive macOS permissions.

## Exercise the UI locally

1. Quit any running copy of Squirky. Use a separate macOS test account if you already depend on the app. Builds with the same bundle ID can share preferences and URL handling.
2. Open `Squirky.xcodeproj` in Xcode, select **Squirky → My Mac** and use **Product → Run**. For a local build, select **Sign to Run Locally** if Xcode needs a signing choice. Keep machine-specific signing changes out of commits.
3. Open the menu bar item. Grant **Accessibility** to the test build only when testing window controls. Enable screen recording permission only for capture features. Reopen the test build if macOS requests it. Leave the audio driver, browser host and hardware integrations uninstalled for this check.
4. Enable Zone Tabs, open two disposable document windows and Shift-drag each into the same zone. Select each tab, reorder one, then drag **↔** into the next zone. Check the highlighted zones, press Escape, then repeat and release. Verify both windows fit below the strip. The **×** closes a real window.
5. Quit from the menu when finished. **Pause Squirky** suspends window automation but does not stop active recordings. For startup trouble, add `--safe-mode` to the scheme's launch arguments for one run.

## Test the affected path

| Change | First check |
| --- | --- |
| Tab input and preview rendering | `bash scripts/check-zone-tab-button.sh` |
| Workspace placement | `bash scripts/check-workspace-plan.sh` |
| Launcher links | `bash scripts/check-action-rules.sh` |
| Speaker fallback | `bash scripts/check-audio-route-fallback.sh` |
| Display pairing | `bash scripts/check-monitor-connections.sh` |
| Capture rectangle | `bash scripts/check-screenshot-selection.sh` |

Run `bash scripts/verify-team.sh` for the aggregate local check. It invokes the individual check scripts, some of which use Python 3, node or macOS GUI frameworks. Inspect skip messages. For example, the brightness lifecycle check uses fake writes and can skip external hardware cases. Record [physical checks](COMPATIBILITY.md) separately.
