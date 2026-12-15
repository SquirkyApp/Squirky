# Squirky 1.0 pilot

**Status — engineering candidate.** Hold team distribution until Apple signing, notarization, Gatekeeper and a clean-Mac install pass. Pilot the app alone first. Keep the audio installer separate. No driver installation is needed for window management, capture, workspaces or native speakers.

## Setup for a pilot user

1. Follow [the installation guide](TEAM-INSTALL.md). Open **Settings → General** from the menu bar. Allow Accessibility for moving windows. Grant Screen Recording only when using a capture feature.
2. Choose a layout for each display. Hold Shift while dragging a test window. Enable Zone Tabs and snap a second window to the same zone. Click, reorder and detach one tab. The × button closes the actual app window.
3. Preview a [starter workspace](WORKSPACES.md). Check every proposed destination, apply and undo. Only share exported team templates. Keep individual settings and capture libraries private.
4. Choose **Screenshots** to set clipboard-only capture or retention. Automatic saves remain on by default. Retention defaults to forever. A shorter retention period can move existing captures to Trash. Recordings, exports and browser temporary files have separate lifetimes.
5. Open **Command Palette** to find the ruler, mouse spotlight, recent colors, batch rename, clipboard tools, keyboard shortcuts and floating window preview. The preview requires macOS 14 or newer and shows a read-only image refreshed once a second. Close it to stop. Use disposable files when testing rename. Undo is limited to the last batch in this session.
6. Clipboard history is off by default. Enabling it keeps up to 12 items of plain text in memory. Unmarked sensitive text may be included. Sleep, session lock, pause and quit clear it. Use plain-text copy followed by Command-V to paste.
7. In **Settings → Shortcuts**, verify that Control-Option-Command-P is available. This shortcut or **Pause Squirky** suspends snapping, strips, registered shortcuts and device automation. Active recordings continue. For an audio problem select a physical output and enable native bypass. Check the call app's own speaker setting too.
8. **Settings → Recovery** saves and restores a local checkpoint of window settings. Export a report there only if you wish to share it. It contains versions, permission flags, counts and audio readiness. Review before sharing. No screenshot, clipboard, window title, device identifier or log file is attached.
9. For startup trouble quit and use `open -a Squirky --args --safe-mode`. Two interrupted starts within three minutes trigger recovery on the next attempt. Use **Quit** and reopen to try normal mode. See [maintenance](TEAM-MAINTENANCE.md) for rollback and removal.

10. Test [Actions and Automations](ACTIONS.md) with a spare key. Preview two desks and return to the first. Verify one preview per transition, no automatic window movement, no preview while paused and no launch of project contents from an external link.

## Acceptance record

Assign three to five consenting testers covering an Apple Silicon laptop, a USB-C dock, and HDMI or dual external displays. Include a nondeveloper and a frequent meeting user. Use nonconfidential test windows and a test call. Record each result against the actual commit and build, OS version, hardware class and connection type. Avoid names, machine identifiers, customer data and screenshots of live work.

| Check | Evidence required for release | Current evidence |
| --- | --- | --- |
| Build | Clean main, source manifest, notices, complete test log | Local automated suite and signed development build |
| Distribution | Apple identities, accepted tickets, downloaded ZIP, clean Mac install, denial and regrant | Offline release fixtures only |
| Window management | 100 sleep cycles, 50 monitor changes, no repeated jumps or dropped groups | 100 simulated wake and dock cycles with transient display lists and reused IDs |
| Tabs | 1,000 switches, drag, close, app reopen, Dock movement on both displays | Simulated order changes plus local menu pause and recovery |
| Audio | 100 switches, manual override, call app, mute, dock swap, unplug, native bypass | 100 simulated swaps with disappearing endpoints and reused IDs, live audio pending |
| Capture | Each screen, permission denied, OCR, editable reopen, clipboard-only, expiration | Automated fixtures, pilot pending |
| Privacy | Report review, sleep and lock clear history, browser helper opt-in | Automated allowlist and private pasteboard checks |
| Performance | Idle CPU under 1% of one core, stable RSS over a workday | Local 120.1 s sample on Dec 12, 2026 averaged 0.31% overall and 0.10% during 72.4 idle seconds with two groups and six reserved windows. Eight-hour baseline on 81ec619 completed with 951 samples, no gaps or recorded reservation failures and 0.106% idle CPU. First and last 118 samples had median RSS of 68,568 and 62,368 KiB respectively. Only 91 seconds were classified as active, so repeat under normal load |
| Maintenance | Upgrade, rollback, uninstall, audio driver removal and restart | Isolated fixture checks, physical Macs pending |

Run `bash scripts/verify-team.sh` locally. On an idle pilot machine use `python3 scripts/pilot-health.py` for a one-minute sample or use the workday sampler below. Keep the JSON locally. A process restart interrupts the sample. Window counts come from the last completed diagnostic snapshot.

### Workday measurement

Run `python3 scripts/workday-health.py "$HOME/Library/Application Support/Squirky/Diagnostics/workday-$(date +%Y%m%d-%H%M%S)"` in a terminal that stays open, or use a one-shot launch agent with the same arguments. Each run needs a new directory. Leave the installed app running while using the Mac normally. The collector does not keep the Mac awake.

- Check `report.json` for progress. The sampler writes a fresh checkpoint about every 30 seconds. It completes after 28,800 measured seconds. Sleep and missed intervals extend the finish time. The workday includes idle time.
- `samples.jsonl` contains aggregate process measurements and available tab counts. Inspect the first and last hour of RSS, sustained growth, peak, gaps and reservation failures. Compare idle CPU with the idle goal separately from active CPU. A completed measurement still needs review.
- An app restart or missing process interrupts the run. Logging out, rebooting or killing the sampler may leave a stale running checkpoint. Check the modification time and process before counting a run. Preserve partial evidence separately and start over on a single build.
- The sampler records no key contents, screenshots, app titles or speaker identifiers. The input clock only classifies activity. Results stay on the Mac.

### Dock recovery checks

With a test call running, compare native Mac speakers and the optional virtual output. Sleep on one dock and wake on another. Verify the detected monitor and actual sound, including when two displays share a model name. Change the output manually while the HDMI device is arriving. Verify it stays selected. Repeat with the same display reconnected, then with no monitor.

The connection detector waits for two matching UUID and display-number readings 400 ms apart. After eight incomplete or conflicting readings it releases the automatic fallback hold and defers discovery to the watchdog. A confirmed empty external display list represents laptop-only operation. Missing identities remain unknown. Saved audio retries recheck the attached displays before applying a choice.

### Local qualification without Apple enrollment

Use the existing local signing identity on the development Mac. Keep team distribution on hold. Do not use a local preview to qualify Gatekeeper or ask testers to disable security checks.

The tab fallback normally runs every 1.2 seconds. After eight seconds without a click, scroll or key press it checks every fourth tick, about 4.8 seconds. Passive badge updates can take that long. Wake recovery and display settling keep the faster checks. App activation, snap and screen notifications still trigger their own refreshes.

For a short performance check, close Settings and run `python3 scripts/pilot-health.py --seconds 90 --interval 2`. The overall CPU result includes active work. The idle result includes only intervals that started at least eight seconds after the last monitored input and remained quiet. The tool reads elapsed times without collecting keycodes or text. A null idle result means there were no qualifying intervals. Use at least 60 seconds of idle evidence for the short check. Keep the full workday memory check separate.

Stop a rollout on data loss, an unexpected screen or audio change, a crash loop or an inaccessible desktop. Record the reproduction steps and use the previous approved release. Retest the affected hardware before expanding access. Pilot and stable builds are manually promoted. There is no background update feed.

## Remaining engineering boundaries

A live preview does not change another app's window level. Some apps disallow screen capture. Hardware brightness depends on the monitor and cable. Two windows of the same app can be ambiguous after relaunch. Services currently share the app process, except the optional audio driver and browser helper. Safe mode and cancellation cannot isolate a fatal process crash. Separate process isolation and fleet-wide managed deployment remain future work.

### Speaker destination regression check

With one paired external monitor, choose its working HDMI or DisplayPort destination in **Audio and display controls → Speakers**. Reopen the app. Monitor Connections should show the new selection, and the previous approved endpoint should still work if the same display identity returns through the old dock. With multiple paired displays, select an already paired speaker to remember a preference for that exact combination. Pair unrecognized endpoints through Monitor Connections. Choosing a Mac speaker, USB headset or a monitor with no saved speaker profile does not create a new pairing.

Verify both directions between desks with actual playback. Check that the virtual destination matches the physical monitor, that a Mac speaker choice during connection wins, and that brightness still follows its configured target. The same model name alone never authorizes a speaker change. Forgetting a display removes its saved combination preferences.

With **Follow macOS speaker selection** on, unplug the last external display while using Squirky Audio. After display detection settles, check that the old HDMI or DisplayPort destination disappears from Squirky even if CoreAudio still lists it. Confirm sound through the Mac or the available fallback. Reconnect the paired display and check playback once its audio endpoint appears. Repeat with a headset selected before reconnect and again with a manual output change during discovery. Both choices should survive. Test with the call app following the system default. An app pinned to the virtual device can bypass the system fallback.

### Tab stack resize

Drag **↔** on a stack. Check that available zones appear on that display, selected zones use the accent color, and numbers follow **Show zone numbers**. Release in the other zone or near the Dock to expand, then drag back into the first zone to contract. Try expanding the right stack to the left. Escape or a drop on a different display should clear the preview without resizing. Use **⠿** for moving the entire stack.
