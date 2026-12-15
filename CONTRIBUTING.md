# Contributing to Squirky

If you use more than one Mac display, you can help even without Xcode. Reproduce one scenario in the [hardware matrix](docs/community/COMPATIBILITY.md), then report both the successes and the failures. A report comparing the same monitor on two cables is especially useful.

## Make your first change

1. Search **Issues** for an existing report. For a small first patch, pick a [roadmap task](docs/community/ROADMAP.md) and open an issue with its task number or improve a test case in [Tests](Tests). For a new feature, describe the user interaction and affected devices before writing a large patch.
2. Fork the project and work from the current `main`. Follow the [developer setup](docs/community/DEVELOPMENT.md). You can run a focused test without launching Squirky or installing any driver.
3. Use the [code map](docs/community/ARCHITECTURE.md) to find the owner of the behavior. Add a failing example, fix it, then run that check again. Keep unrelated formatting and generated project files out of the diff.
4. Open a pull request against `main`. Include the problem, the smallest reproduction, what changed, commands and results, and anything still untested. Mention any permission, stored-setting or migration changes. Use synthetic content for UI examples.
5. For window or device changes, include a physical check when possible. If you lack the hardware, name the missing configuration so another contributor can test it. A passing simulator or policy test does not establish device support.

## Pick a starting point

| Interest | Small first contribution |
| --- | --- |
| Swift and geometry | Add a fixture for an unusual screen arrangement in [ZoneTabChecks.swift](Tests/ZoneTabChecks.swift). |
| Audio and displays | Reproduce a dock transition with two monitors of the same model. Record the selected output and audible result separately. |
| Hardware shortcuts | Test a spare key using the [launcher integration guide](docs/community/EXTENSIONS.md). |
| Documentation | Try a clean build from these instructions and fix the first ambiguous step. |

## Respect users and upstream work

Follow the [code of conduct](CODE_OF_CONDUCT.md). Keep secrets, identifiable screenshots, absolute home paths, device IDs and personal logs out of issues, commits and examples. Use the [security policy](SECURITY.md) for sensitive reports.

Squirky is distributed under [GPL-3.0](LICENSE). Preserve the existing notices in [NOTICE](NOTICE), attribution in imported files and the source map for [Macshot](Squirky/MacshotCore/SOURCE.md). Identify the source and license of new third-party material in your pull request.
