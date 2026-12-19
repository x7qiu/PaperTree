# Shared PaperTree library

The Mac writes this folder. Android reads it and derives a private catalog for offline use. The Mac [model definitions](../Sources/PaperTreeCore/Models.swift) and [library code](../Sources/PaperTreeCore/Library.swift) describe the on-disk format.

| Path | What the reader uses |
| --- | --- |
| `Library.json` | Optional collection IDs and names, tag relationships, and custom venue aliases. |
| `Papers/<UUID>/metadata.json` | Paper ID, bibliographic fields, tags, collection memberships, trash flag and current PDF filename. |
| `Papers/<UUID>/<file>` | Use the recorded filename. A blank field means there is no PDF. Highlights live inside the PDF. |
| `Papers/<UUID>/notes.md` | Optional Markdown notes. |
| `Papers/<UUID>/Images/<UUID>.png` | Local PNG attachments referenced by the Markdown. |

Check the record ID against the folder UUID. Ignore unknown fields and skip invalid or ambiguous records. Do not follow shortcuts, traverse parent paths, or treat anything under `History` as current. Search indexes, Android downloads, and device progress stay outside Drive.

The Android record key combines the Drive root folder ID and the paper UUID. A PDF replacement may keep its name. Compare the Drive file ID and content checksum or revision before reusing the index. Stale or partial downloads must never replace the last readable copy.

[Example catalog](fixtures/catalog.json) and [example paper](fixtures/metadata.json) are synthetic records consumed by both test suites. The example catalog uses a different filename to keep it separate from real library data. Update both readers and the tests together when changing the file format.
