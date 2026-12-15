# Hardware compatibility

A result applies to the tested path. The same screen can expose different audio endpoints through different docks. **Reported** means a user observed the behavior on real hardware. All rows need independent testing on the current revision.

| Setup | Reported behavior | Next test |
| --- | --- | --- |
| MacBook Pro, built-in display | Two-zone layout, tab resizing, native speaker and brightness controls | Other display scales and Space changes |
| Samsung LS49A950U over HDMI | Direct and Squirky Audio playback, keyboard volume, extended brightness range | Repeat unplug, replug and wake with audio playing |
| Samsung LS49A950U over DisplayPort or USB-C | Display and speaker detection | Audible playback after changing docks and returning |
| Logitech MX Keys | Media controls and assigned capture shortcut | Other keyboard layouts and key modes |
| Logitech MX Master family | Thumb-button capture through a mapped shortcut | More models and app-specific profiles |
| Stream Deck XL | Launcher mappings have automated checks only | Physical buttons on a clean installation |
| Other displays and docks | Unknown | Native sound, brightness and one reconnect cycle |

## Run a comparison

1. Use disposable windows outside a call. Begin at low volume. Record the revision with `git rev-parse --short HEAD` and macOS version with `sw_vers -productVersion`.
2. Select the physical speaker in macOS Sound and check audibility. If the optional driver is already installed, compare Squirky Audio using **Test sound**. Record macOS output, Squirky destination and audible output separately.
3. Move the pointer between screens and try a brightness step on each. Record which display changed and whether an indicator appeared. A visible indicator alone does not prove hardware brightness changed.
4. Snap two windows into one zone. Expand and contract the stack with ↔. Move the Dock between displays. Reconnect, then repeat after sleep. Check window positions and audio destination after each transition.
5. Repeat with a second connection if available. Restore the original output, volume, layout and brightness. Report the first failed step even if a manual reset fixed it.

## Paste into an issue

```text
Revision and macOS version
Mac family and processor
Display model and connection path (port → dock model → cable → screen)
Input device and remapping software
Layout, scaling and lid position
Optional components enabled
Steps and expected outcome
Actual result before and after reconnect
Reproduction count and workaround
Untested steps
```

Omit serial numbers, device identifiers, account names, meeting details, private URLs and raw logs. Use a clean desktop with dummy documents for screenshots. Include an issue reference and revision when proposing a matrix update.
