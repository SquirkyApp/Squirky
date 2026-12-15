# Squirky for Stream Deck

The plugin adds 24 actions under **Squirky** in the Stream Deck sidebar. Use Stream Deck 7.1 or later on macOS 13 or later and a Squirky build with the shared action router. Older apps can open without handling these links. Install the app update first.

## Set up a page

1. Double-click `org.squirky.app.streamDeckPlugin` and confirm installation in Stream Deck.
2. Create an empty page in your existing profile. Drag actions from **Squirky** onto keys. You can rename keys in Stream Deck.
3. Try **Preview AI Dev**. Check the proposed window destinations before using **Apply workspace**. Try **Next AI Tool** with at least two coding apps open.
4. Select **Capture Region** and draw a rectangle. Allow Screen Recording for Squirky when needed. Use **Copy Screen Text** to copy recognized text from a selection.

A suggested layout for the XL leaves eight keys for favorite apps and existing controls.

| Row | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Work | AI Dev | Research | Meetings | Next AI | Xcode | Search | Rules | Settings |
| Capture | Region | Window | OCR | Library | Color | Ruler | Pointer | Snap |
| Desk | Layouts | Tabs | Audio | Docks | Codex | Claude | Antigravity | Projects |

A warning triangle means macOS reported a launch error. Check the installed app and its version. If a key opens the app without performing the action, check for safe mode, paused controls and permission prompts. The plugin uses static labels and icons. It cannot tell whether a workspace was applied or an agent finished.

The plugin uses only Stream Deck's local registration socket and fixed Squirky links. It reads no window titles, keystrokes from other apps, clipboard contents or screenshots. It does not install a profile, change existing assignments or run user-supplied commands. To remove it, remove the plugin in Stream Deck. The Squirky app remains installed.

## Rebuild

From the repository root with Node.js, npm and the Xcode command-line tools installed, run the offline test and package into a new folder. Packaging invokes the [Elgato CLI](https://docs.elgato.com/streamdeck/sdk/introduction/distribution/) and may require network access.

```sh
bash scripts/check-stream-deck.sh
out="$(mktemp -d)"
plugin="$(node stream-deck/build.js "$out")"
npx -y @elgato/cli@1.10.7 pack "$plugin" --output "$out"
```

The test mocks the [registration and key events](https://docs.elgato.com/streamdeck/sdk/references/websocket/plugin/) and checks every generated link against the app's Swift resolver. Physical hardware testing requires installing the plugin and matching app build.
