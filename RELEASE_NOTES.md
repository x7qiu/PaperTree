[**Download PaperTree 1.3.0**](https://github.com/x7qiu/PaperTree/releases/download/v1.3.0/PaperTree-1.3.0-macOS-arm64.zip) · Apple Silicon · macOS 14+

### Write live Markdown notes

Press **⌘N** on a paper. Edit equations, check off tasks and paste screenshots. Switch to **Source** to see the Markdown.

<img src="https://raw.githubusercontent.com/x7qiu/PaperTree/v1.3.0/docs/screenshots/notes.png" width="620" alt="Live Markdown note with LaTeX, a checklist, a paper link and highlighted Python">

Notes stay in `notes.md`. **History** restores earlier drafts. [Editor shortcuts](https://github.com/x7qiu/PaperTree/blob/v1.3.0/docs/Guide.md#write-notes)

### Find the right paper

Choose a search scope. Use quotes for a phrase. Try `author:Chen year:2026`.

![Search results with matches in titles, abstracts, notes and PDF pages](https://raw.githubusercontent.com/x7qiu/PaperTree/v1.3.0/docs/screenshots/search.png)

### Organize tags into branches

Drag a tag onto its parent. Drag left to move it back out. Scroll while dragging. Press **⌘Z** to undo.

![PaperTree library with a color-coded tag tree, paper details and citations](https://raw.githubusercontent.com/x7qiu/PaperTree/v1.3.0/docs/screenshots/library.png)

### Review imports and back up your library

Compare duplicates before replacing a PDF. Earlier copies keep their highlights in History.

**Library Settings** now checks for missing files, moves libraries and creates verified ZIP backups.

<img src="https://raw.githubusercontent.com/x7qiu/PaperTree/v1.3.0/docs/screenshots/storage.png" width="570" alt="Library statistics and controls for moving and backing up a library">

### Choose Light, Dark or System

Use **View → Appearance**. Your choice applies across libraries on this Mac.

<img src="https://raw.githubusercontent.com/x7qiu/PaperTree/v1.3.0/docs/screenshots/appearance.png" width="464" alt="Appearance settings with three previews">

*Screenshots use sample data.*

### Install or upgrade

Quit PaperTree. Unzip the download and move PaperTree to Applications. The app is ad-hoc signed and has not been notarized by Apple. [macOS may block it.](https://support.apple.com/en-us/102445)

The PDF search index rebuilds automatically on first launch. Full-text results and highlights appear as indexing finishes. Update all Macs that edit a shared library before using nested tags or saved search scopes.

[Backup and migration guide](https://github.com/x7qiu/PaperTree/blob/v1.3.0/docs/Guide.md#manage-and-migrate-your-library) · [Full changelog](https://github.com/x7qiu/PaperTree/compare/v1.2.0...v1.3.0)

<details>
<summary>Verify the download</summary>

Download the ZIP and checksum into one folder. Run this command there.

```sh
shasum -a 256 -c PaperTree-1.3.0-macOS-arm64.zip.sha256
```

</details>
