# Connect a launcher or propose a tool

## Available today

Squirky exposes a limited set of commands through the `squirky://` URL scheme. With one locally built copy running, try the following from Terminal.

```sh
open 'squirky://action/palette'
open 'squirky://action/workspace-research'
```

The second link opens a workspace preview. Review destinations before applying. In **Actions and Automations**, use **Copy Link** for an exposed action or assign a keyboard shortcut and map a spare hardware button to it. Check application-specific overrides in your device utility.

The [Stream Deck integration](../../stream-deck/plugin.js) runs outside Squirky. Its [test](../../scripts/check-stream-deck.sh) uses stubbed launches. Run `bash scripts/check-stream-deck.sh` with Node.js available before changing an action identifier.

## Add a built-in action

1. Register a stable ID, user-facing title, search terms and callback in [DeskTools.swift](../../Squirky/DeskTools.swift). Expose the action only when its capability is available.
2. Keep it internal by default. For an interactive action suitable for launch from a browser, review [DeskActionRoute](../../Squirky/ActionRules.swift) and add an explicit route. Treat links as untrusted input. Do not accept arbitrary paths, shell commands or launch arguments.
3. Exercise normal use, denied permission, pause, safe mode and repeated invocation. Add tests for unknown links and malformed inputs. Run `bash scripts/check-action-rules.sh` and `bash scripts/check-action-bindings.sh`.
4. Document any new device access or retained state. Keep old IDs working when changing labels so existing buttons continue to work.

## Proposed plugin boundary

Squirky does not currently load third-party Swift bundles. For an initial plugin experiment, use an external launcher and a single existing preview action. Keep a future manifest declarative and versioned. A minimal example for discussion follows.

```json
{
  "schemaVersion": 1,
  "id": "org.example.research",
  "title": "Preview research workspace",
  "action": "workspace-research"
}
```

This example cannot be installed today. The first review should cover duplicate IDs, unknown versions, malformed manifests, disabled integrations and removal. Keep permission prompts and workspace confirmation inside Squirky. Extensions should receive no window contents, device identifiers or clipboard data. Any future executable plugin model needs a separate design review covering isolation, lifecycle, consent and revocation.
