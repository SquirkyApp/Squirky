# Macshot annotation core

Vendored from [sw33tLie/macshot](https://github.com/sw33tLie/macshot), commit
`6fdaa848f590b14b08479394576658e982e80bea`, retrieved 2026-10-25.

Copyright remains with the Macshot authors (sw33tLie and contributors).
These files are licensed under the GNU General Public License version 3;
the upstream license is retained in `Macshot-GPL-3.0.txt`.

| Local file | Upstream path |
| --- | --- |
| `Annotation.swift` | `macshot/Model/Annotation.swift` |
| `AnnotationCodable.swift` | `macshot/Model/AnnotationCodable.swift` |
| `LenientDecoding.swift` | `macshot/Model/LenientDecoding.swift` |
| `SavedCaptureValidation.swift` | `macshot/Model/SavedCaptureValidation.swift` |
| `OutlineTextRenderer.swift` | `macshot/UI/Tools/OutlineTextRenderer.swift` |

The five Swift files are copied without modifications. They provide Macshot's
annotation model, drawing, hit testing, movement, text rendering, persistence,
and decoding validation. DeskZones' capture workflow, editor shell, comments,
and document storage are implemented separately.

The upstream application lifecycle, updater, uploads, recording, preference
storage, and hotkey registrations are not included in this subset.
