# Squirky code map

Squirky is a SwiftUI and AppKit menu bar app. Most changes start in [Squirky](../../Squirky). The diagram traces selected user interactions. Some menu commands call a controller directly.

```mermaid
flowchart TD
  Keys[Global shortcuts] --> Tools[DeskTools]
  Deck[Stream Deck] --> URL[App URL handler]
  URL --> Rules[DeskActionRoute]
  Rules --> Tools
  Menu[Menu and palette] --> Tools
  Tools --> Work[Workspace preview]
  Work -->|Apply| Writer[WorkspaceFrameWriter]
  Writer --> AX[macOS Accessibility]
  Drag[Window drag] --> Snap[Snap and span rules]
  Snap --> Placed[PlacedWindows]
  Placed --> Tabs[ZoneTabs]
  Tabs --> AX
  Tools --> Capture[Screenshots and OCR]
  Capture --> Edit[Editor and MacshotCore]
  Events[Display and wake events] --> Connections[MonitorConnections]
  Connections --> Audio[AudioControls]
  Audio --> Core[CoreAudio]
  Core -->|Optional| Driver[Squirky Audio]
  Connections --> Light[MonitorBrightness]
```

| Behavior | Start here | What to preserve |
| --- | --- | --- |
| Launch and pause | [App.swift](../../Squirky/App.swift), [DeskSession.swift](../../Squirky/DeskSession.swift) | Closing a settings window leaves the utility running. Check pause and safe mode before automation. |
| Snapping | [Squirky.swift](../../Squirky/Squirky.swift), [DisplayCoordinates.swift](../../Squirky/DisplayCoordinates.swift) | Resolve the destination display and current Space. Convert between AppKit and Accessibility coordinates once. |
| Stack movement | [ZoneTabs.swift](../../Squirky/ZoneTabs.swift), [ZoneTabRules.swift](../../Squirky/ZoneTabRules.swift), [States.swift](../../Squirky/States.swift) | The group key includes the entire span. Verify geometry before committing assignments. |
| Workspaces | [WorkspacePlan.swift](../../Squirky/WorkspacePlan.swift), [Workspaces.swift](../../Squirky/Workspaces.swift), [WorkspaceFrameWriter.swift](../../Squirky/WorkspaceFrameWriter.swift) | Preview without moving windows. Recheck identities before applying or undoing. |
| Monitors | [MonitorConnectionRules.swift](../../Squirky/MonitorConnectionRules.swift), [AudioRouteFallback.swift](../../Squirky/AudioRouteFallback.swift) | Distinguish incomplete discovery from confirmed disconnect. Preserve explicit speaker selections. |
| Capture | [Screenshots.swift](../../Squirky/Screenshots.swift), [ScreenshotEditor.swift](../../Squirky/ScreenshotEditor.swift), [ScreenText.swift](../../Squirky/ScreenText.swift) | Keep capture, editing and copying distinct. Use generated images for tests. |

## Example trace

If the ↔ handle previews the wrong area, begin with the pointer in AppKit coordinates. Follow `spanDestination` through `resizePoint` and the grid or zone calculation. Check the selected rectangles before investigating Accessibility writes. If the preview is right but the windows move back, follow `applyStack` through its delayed frame readback and rollback. Add a geometry test in [ZoneTabChecks.swift](../../Tests/ZoneTabChecks.swift) or an event test in [ZoneTabButtonChecks.swift](../../Tests/ZoneTabButtonChecks.swift).

See [development](DEVELOPMENT.md) for commands and [extensions](EXTENSIONS.md) for launcher boundaries.
