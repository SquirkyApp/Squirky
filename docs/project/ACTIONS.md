# Squirky actions

Open **Squirky → Actions and Automations**. The Actions list and Command Palette use the same commands. Search for an action and choose **Run**. The list reflects your Mac's capabilities and recording state. Safe mode blocks actions. Pause disables global action shortcuts and automatic previews.

## Set up an AI development desk

1. Connect your monitors with the laptop lid in the position you normally use. Finish any monitor setup prompts.
2. Choose **Desk rules**, name the desk and choose **AI Dev**. Click **Add Rule**. To change the workspace later, return to this setup and use **Update Rule**.
3. Choose **Preview** to see where windows would go. Use **Apply workspace** when ready. **Undo last switch** uses the existing [workspace safeguards](WORKSPACES.md).
4. Repeat on another desk with **Meetings** or **Research**. Laptop-only is also a valid setup.

Rules are local and opt-in. Squirky matches the exact set of external display identifiers and the presence of the built-in screen. Ports and monitor ordering are ignored. Docks exposing the same display identifiers are indistinguishable. If an adapter changes the identifiers, save that setup separately. The first observation at app startup establishes a baseline without opening a window. A later match waits for display confirmation and rechecks after 1.5 seconds. Duplicate observations do not repeat the preview. Pause, changes of desk and rule edits cancel a pending preview. A recording, modal dialog or unfinished workspace operation can suppress it. Rules never apply layouts, launch a saved project or change audio. Monitor preferences still work separately.

## Connect buttons

- Under **Keyboard shortcuts**, choose an action, record a combination and click **Assign**. A failed assignment keeps the previous shortcut. Remove a binding here to free the combination.
- In Logi Options+, use the same keyboard shortcut on a spare button. Check app-specific overrides. You can keep the thumb button and camera key on Command-Shift-X.
- The [Stream Deck plugin](STREAM-DECK-PLUGIN.md) adds 24 choices. Use **Next AI** to cycle through running tools or open Codex, Claude and Antigravity individually. **Xcode** targets the installed Apple IDE.
- **Copy Link** appears for actions exposed to external launchers. For example, `squirky://action/workspace-ai-dev` opens a preview and `squirky://action/projects` opens the launcher. Legacy links such as `squirky://workspace/ai-dev` still work. No link accepts shell commands, paths or project launch arguments.

## Projects

Choose **Project Launcher → Add project**. Select a folder, then add installed apps and HTTPS links. Review the destinations before pressing **Launch**. The folder opens in Finder. Apps start separately and links open in the default browser. Launch does not execute repository scripts, open a terminal in that directory or restore individual conversations. Project paths and links are saved in local preferences. Avoid links containing credentials or private access tokens. Forgetting a project leaves its files untouched.

## Recovery

Open **Repair** to see the current display, audio route, keyboard and tab status. Select only the repairs you need. Reconnecting can change speakers, so wait until a call ends. Finding stacks can regroup detached windows. After running a repair, check the status and use **Test sound** in Audio Controls to verify playback.
