# Workspaces for a team

Open **Workspaces** from Squirky or search for a workspace in the command palette.
Choose a role, open the suggested apps and refresh the preview. The map shows
numbered destinations on the current displays. Check the list for apps that
would stay in place. Click **Apply workspace** to move windows. **Undo last switch**
restores windows that are still at their applied positions. Reconnect the original
displays first if the monitor arrangement has changed.

## Starter layouts

| Workspace | Main app | Supporting apps | Stream Deck URL |
| --- | --- | --- | --- |
| AI Dev | Coding tool | Terminal, browser | `squirky://workspace/ai-dev` |
| Research | Browser | Notes, PDF or reference manager | `squirky://workspace/research` |
| Meetings | Meeting app | Notes, browser | `squirky://workspace/meetings` |
| Design | Design app | Finder, browser | `squirky://workspace/design` |
| Prepress | PDF viewer | Browser, Finder | `squirky://workspace/prepress` |
| Customer Service | Mail | Chat, browser | `squirky://workspace/support` |
| Project Management | Browser | Chat, calendar | `squirky://workspace/projects` |
| Management | Browser | Mail, calendar | `squirky://workspace/management` |

Each URL opens a preview. On Stream Deck, assign **System → Website** to a key
and paste the URL. On a single display, the main window gets the left portion
and the supporting windows share the right. With more screens, the main window
gets the largest available display.

Use **Save current arrangement…** to choose individual windows and save their
current positions locally. When several windows belong to the same app, the
local layout uses salted title digests to disambiguate them where possible.
Windows without a unique match are skipped. Restore a starter only when you
want to discard the saved layout for that role.

## Sharing a template

1. On the sender's Mac, select a workspace and review the numbered preview.
   Choose **Team templates → Export preview…** to save the proposed positions.
   Only the placements shown in the preview are exported. Send the JSON file
   through an approved channel.
2. On the recipient's Mac, choose the role to personalize. Select **Team templates
   → Import and preview…** and review the list and map. Open one eligible window
   per app, then refresh. Missing displays, unavailable apps and ambiguous windows
   are skipped. **Exit preview** returns to the prior local layout.
3. Click **Apply template** to move the matching windows. Undo is available just as
   for a starter. To keep the result, click **Save current arrangement…**, select
   windows and confirm any replacement. Importing alone leaves saved layouts intact.

The template contains the format version, app bundle identifiers, screen ranks and
relative rectangles. Bundle identifiers reveal which apps are included. Screen
ranks use descending usable area, with ties broken locally by display identifier.
Check the preview on equal-sized monitors. Titles, digests, hardware identifiers,
file paths and document content are excluded. Squirky does not launch apps,
execute instructions, transmit files or open URLs from a template.

The reader accepts version 1 JSON files up to 64 KiB, 1–48 unique app identifiers
and screen indices 0–15. Invalid data and out-of-range positions are rejected.
A projected frame smaller than 80 × 60 points is skipped. Apps can impose larger
minimum sizes. Review any warnings after applying a template.

## Meeting mode

Choose **Meetings**. Check the macOS speaker and microphone names and use **Open app**
to launch an installed meeting client. This check reads device availability and
names without recording, playing audio or changing routes. A call app may select
other devices. Check its own settings before joining. Refresh the preview after
opening your apps and use **Apply workspace** when ready.

**Start meeting mode** prevents idle system sleep for 30, 60, 90 or 120 minutes.
The screen may still lock. End it early from Workspaces. Pausing Squirky or
putting the Mac to sleep also ends the timer. **Undo last switch** restores the
last workspace move separately, so a timer expiring during a call cannot move
windows or disrupt a presentation.
