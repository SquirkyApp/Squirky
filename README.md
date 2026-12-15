# Squirky

**Tame your Mac.** A workstation command center for macOS.

Put your editor, terminal and browser in one tab strip. Keep a reference window beside them. When you need room, drag **↔** to span both zones, then shrink the stack again without rearranging every window.

![Illustrated Zone Tabs demo showing three apps sharing a stack and expanding across two zones](site/zone-tabs.gif)

[Watch the simulated walkthrough](site/zone-tabs.mp4) · [Pick a first contribution](docs/community/ROADMAP.md) · [Check your hardware](docs/community/COMPATIBILITY.md)

## Try the workflow

1. Open the menu bar app and enable **Zone Tabs**. Allow Accessibility for window control.
2. Snap two ordinary windows to the same zone. Switch tabs and drag a tab sideways to reorder. Drag it away to detach it. **× closes the underlying window.**
3. Use **⠿** to move the stack. Drag **↔** to highlight a span and release to resize it. Escape cancels.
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

**Source preview for developers.** There is no notarized installer here. Start with the app alone. The browser extension and [audio driver](AudioDriver/README.md) are optional. Skip both for window management.

On a Mac with Xcode, run these commands from the checkout for a compile check.

```sh
bash scripts/check-zone-tabs.sh
xcodebuild -project Squirky.xcodeproj -scheme Squirky -configuration Debug \
  -derivedDataPath "$(mktemp -d)" CODE_SIGNING_ALLOWED=NO build
```

To run the app in Xcode or review macOS permissions, see the [developer guide](docs/community/DEVELOPMENT.md). Use synthetic content for testing. Capture requires Screen Recording permission. Choose **Pause** in the menu bar to suspend automation.

## Help build it

- **Have a Mac and 10 minutes?** Test one connection in the [compatibility matrix](docs/community/COMPATIBILITY.md). Tell us what you actually saw or heard.
- **Learning Swift?** Start with the [first issues](docs/community/ROADMAP.md), including small geometry fixtures that need no extra monitor.
- **Know AppKit or CoreAudio?** See the [architecture map](docs/community/ARCHITECTURE.md) and help test wake, dock changes and window recovery.

Read [Contributing](CONTRIBUTING.md), our [Code of Conduct](CODE_OF_CONDUCT.md) and [reporting guidance](SECURITY.md). See the [changelog](CHANGELOG.md) and [extension proposal](docs/community/EXTENSIONS.md).

## Credits

Built on [MacsyZones](https://github.com/rohanrhu/MacsyZones) by Oğuzhan Eroğlu. The screenshot editor incorporates [Macshot](https://github.com/sw33tLie/macshot). The optional audio driver builds on [Proxy Audio Device](https://github.com/briankendall/proxy-audio-device). Thank you to everyone contributing reproducible reports, design work, documentation, tests and patches.

[GPLv3](LICENSE) · [Notices](NOTICE) · [Audio credits](AudioDriver/THIRD-PARTY-NOTICES.md)
