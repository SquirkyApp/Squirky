# Roadmap and first contributions

Our first goal is a reliable trip from a laptop to a dock and back. Verify one workflow end to end before adding another preference. The second milestone is a source preview that a new contributor can reproduce on another Mac. A signed desktop release and third-party extensions come later.

## Open work

Check Issues before starting. Pick a task, describe your approach, and attach the evidence in the last column. The list is a planning snapshot. Issue threads track ownership and completion. Use synthetic content and omit device identifiers.

| Area | Label | Task | Starting point | Acceptance check |
| --- | --- | --- | --- | --- |
| Tabs | good first issue | Test a vertical display above the laptop | Tests/ZoneTabChecks.swift | Add a fixture with a negative AX origin and prove the strip is inside the upper screen after a Dock move. |
| Tabs | good first issue | Cover a resize cancelled by Escape | Tests/ZoneTabButtonChecks.swift | Queue a drag then Escape and assert there is one cancellation, no resize and no dangling preview. |
| Tabs | help wanted | Add keyboard equivalents for stack resize | Squirky/ZoneTabs.swift | Demonstrate growth and contraction without dragging. Reject irregular spans and preserve tab order. |
| Tabs | hardware testing | Reproduce tab recovery between two docks | docs/community/COMPATIBILITY.md | Record strip counts and order before sleep and after wake on a different layout. Check title bar visibility. |
| Windows | good first issue | Test a mirrored layout becoming extended | Tests/DisplayLayoutChecks.swift | Add synthetic display identities and show the original arrangement survives the transition. |
| Windows | help wanted | Explain unavailable workspace destinations in the preview | Squirky/Workspaces.swift | Show a reason per skipped window and leave its frame untouched on Apply and Undo. |
| Windows | advanced | Verify workspace rollback after partial failure | Squirky/WorkspaceFrameWriter.swift | Inject a refusal halfway through a batch. Restore only owned frames and show which moves failed. |
| Displays | hardware testing | Document an LG USB-C monitor | docs/community/COMPATIBILITY.md | Report the cable path, pointer display, visible brightness change and whether software dimming was used. |
| Displays | hardware testing | Test a Dell monitor through a dock | docs/community/COMPATIBILITY.md | Compare direct and docked brightness and audio, including after one sleep cycle. |
| Displays | hardware testing | Check a Samsung display on two transports | docs/community/COMPATIBILITY.md | Compare HDMI with USB-C or DisplayPort, check audible output and verify manual headphone selection survives reconnect. |
| Displays | hardware testing | Check an ASUS monitor with the laptop open | docs/community/COMPATIBILITY.md | Check both pointer targets, disconnect, reconnect and report whether the laptop brightness changes unexpectedly. |
| Audio | good first issue | Test headset selection during delayed speaker discovery | Tests/AudioRouteFallbackChecks.swift | Cover a headset selected between fallback and endpoint readiness. Check that repeated notifications preserve the headset. |
| Audio | advanced | Build a simulated audio arrival sequence | Tests/MonitorConnectionChecks.swift | Replay audio-first and display-first arrivals with two same-model monitors. Verify at most one approved route change. |
| Audio | help wanted | Distinguish selected and audible speakers in guidance | Squirky/AudioControls.swift | Explain application-specific routing next to Test sound. Never claim a successful stream proves audibility. |
| Capture | good first issue | Add a reverse-drag test on a portrait screen | Tests/ScreenshotSelectionChecks.swift | Use a portrait fixture at 2x scale and check first and last selected pixels in both drag directions. |
| Capture | help wanted | Offer a review step for OCR text | Squirky/ScreenText.swift | Allow correcting text before copying through a separate action. Preserve the existing direct-copy shortcut. |
| Capture | help wanted | Test annotation recovery with missing fonts | Tests/ScreenshotEditorRendering.swift | Reopen a synthetic document naming an unavailable font. Verify text remains visible and editable. |
| Automation | good first issue | Document three Stream Deck actions with examples | docs/project/STREAM-DECK-PLUGIN.md | Show setup, expected result and one recovery step per action using routes recognized by the Swift resolver. |
| Automation | help wanted | Add a shortcut conflict explanation | Squirky/ActionBindings.swift | Show which binding failed and how to clear it. Test assigning a duplicate and then reassigning a free key. |
| Automation | advanced | Prototype a read-only extension manifest | docs/community/EXTENSIONS.md | Parse valid metadata, reject unsupported versions and demonstrate that parsing runs no third-party code. |
| Design | help wanted | Improve resize feedback with reduced transparency | Squirky/ZoneTabs.swift | Verify selected zones are distinguishable by outline or pattern in both appearances, with and without color. |
| Design | hardware testing | Walk through the tab strip with VoiceOver | Squirky/ZoneTabs.swift | Record keyboard reachability and announced labels for selection, close, resize and move. Use fictional titles. |
| Testing | good first issue | Record a fresh checkout build on another Mac | docs/community/DEVELOPMENT.md | Document macOS, CPU family, Xcode version, first command run and result. Remove local paths from excerpts. |
| Testing | help wanted | Make hardware prerequisites clear before the test run | scripts/verify-team.sh | Print which checks need a display or permissions and report unavailable checks separately from passed checks. |
