![Squirky · Tame your Mac](brand/banner.svg)

# Squirky

**A workstation command center for macOS** · Swift, SwiftUI and AppKit · GPLv3 · Developer preview

**[Download for Mac ↓](https://raw.githubusercontent.com/SquirkyApp/squirkyapp.github.io/main/downloads/Squirky-0.1.8-12-mac.dmg)** · 0.1.8 · Build 12 · macOS 12+ · Apple silicon and Intel · [SHA-256 checksum](https://raw.githubusercontent.com/SquirkyApp/squirkyapp.github.io/main/downloads/Squirky-0.1.8-12-mac.dmg.sha256)

**Signed with Developer ID and notarized by Apple.** The [disk image and checksum on GitHub](https://github.com/SquirkyApp/squirkyapp.github.io/tree/main/downloads) correspond to [source revision 05e80f547217](https://github.com/SquirkyApp/Squirky/tree/05e80f547217).

Open the DMG, drag Squirky into Applications and eject the disk. Launch Squirky from Applications and look for the squid in the menu bar. On Apple silicon, choose **Audio and display controls → Install Squirky Audio…** for fixed-volume speakers. The bundled installer needs administrator approval and briefly restarts audio. Finish calls and recordings first. Brightness needs no driver.

[Interactive demo](https://squirkyapp.github.io/) · [Build](#build) · [First tasks](#help-build-it) · [Code map](docs/community/ARCHITECTURE.md) · [Brand kit](brand/README.md)

Put your editor, terminal and browser in one tab strip. Keep a reference window beside them. When you need room, click **↔** and choose the far zone to span both zones, then shrink the stack again without rearranging every window.

![Illustrated Zone Tabs demo showing three apps sharing a stack and expanding across two zones](site/zone-tabs.gif)

[Watch the simulated walkthrough](site/zone-tabs.mp4) · [Pick a first contribution](docs/community/ROADMAP.md) · [Check your hardware](docs/community/COMPATIBILITY.md)

## Try the workflow

1. Open the menu bar app and enable **Zone Tabs**. Open **Permission setup**. On macOS 27.3 or later, start with **Selected apps**. System-wide control grants broad access to your Mac.
2. Snap two ordinary windows to the same zone. Switch tabs and drag a tab sideways to reorder. Drag it away to detach it. **× closes the underlying window.**
3. Drag **↔** to move the whole stack. To span, click **↔**, then click the last zone. The highlight includes the zones in between. Escape cancels.
4. Open **Workspaces** and preview a different arrangement. Check the map before applying. Undo restores windows that still occupy their assigned positions.

## What else is inside?

| When you want to… | Try |
| --- | --- |
| Switch from coding to a call | [Workspace presets and Stream Deck shortcuts](docs/project/WORKSPACES.md) |
| Copy text out of an image | Search for OCR in the command palette or choose **Copy Text** in the screenshot editor |
| Mark up a screenshot | Capture a region or window, then add arrows and comments. Copy again to include edits |
| Move between desks | Save a layout per display and test the keyboard controls on [your hardware](docs/community/COMPATIBILITY.md) |
| Trigger a tool without reaching for the mouse | [Action shortcuts](docs/project/ACTIONS.md) or the [Stream Deck plugin](docs/project/STREAM-DECK-PLUGIN.md) |

## Build

**Building from source** requires Xcode. Start with the app alone. The browser extension and [audio driver](AudioDriver/README.md) are optional. Skip both for window management.

On a Mac with Xcode, run these commands from the checkout for a compile check.

```sh
bash scripts/check-zone-tabs.sh
xcodebuild -project Squirky.xcodeproj -scheme Squirky -configuration Debug \
  -derivedDataPath "$(mktemp -d)" CODE_SIGNING_ALLOWED=NO build
```

To run the app in Xcode or review macOS permissions, see the [developer guide](docs/community/DEVELOPMENT.md). Use synthetic content for testing. Capture requires Screen Recording permission. Choose **Pause** in the menu bar to suspend automation.

## Help build it

Pick one small task. Each task has a starting file and an acceptance check.

| If you like… | Start here | What to share |
| --- | --- | --- |
| Swift | [#1 · Another screen above the laptop](https://github.com/SquirkyApp/Squirky/blob/main/docs/community/ROADMAP.md#task-1) | A geometry test in [ZoneTabChecks.swift](Tests/ZoneTabChecks.swift) |
| Design | [#21 · Make zone feedback clearer](https://github.com/SquirkyApp/Squirky/blob/main/docs/community/ROADMAP.md#task-21) | A high-contrast mockup or a patch for Reduced Transparency |
| Accessibility | [#22 · Try the tab strip with VoiceOver](https://github.com/SquirkyApp/Squirky/blob/main/docs/community/ROADMAP.md#task-22) | The first action that is hard to reach or understand |
| Hardware | [#10 · One Samsung, two cables](https://github.com/SquirkyApp/Squirky/blob/main/docs/community/ROADMAP.md#task-10) | The [test matrix](docs/community/COMPATIBILITY.md) with observed brightness and playback |
| Documentation | [#23 · Try a fresh checkout](https://github.com/SquirkyApp/Squirky/blob/main/docs/community/ROADMAP.md#task-23) | The first unclear instruction and a suggested edit |

[All 24 starting tasks](docs/community/ROADMAP.md) · [Contributor guide](CONTRIBUTING.md) · [Discussions](https://github.com/SquirkyApp/Squirky/discussions)

Read [Contributing](CONTRIBUTING.md), our [Code of Conduct](CODE_OF_CONDUCT.md) and [reporting guidance](SECURITY.md). See the [changelog](CHANGELOG.md) and [extension proposal](docs/community/EXTENSIONS.md).

## Credits

Built on [MacsyZones](https://github.com/rohanrhu/MacsyZones) by Oğuzhan Eroğlu. The screenshot editor incorporates [Macshot](https://github.com/sw33tLie/macshot). The optional audio driver builds on [Proxy Audio Device](https://github.com/briankendall/proxy-audio-device). Thank you to everyone contributing reproducible reports, design work, documentation, tests and patches.

[GPLv3](LICENSE) · [Notices](NOTICE) · [Audio credits](AudioDriver/THIRD-PARTY-NOTICES.md)
