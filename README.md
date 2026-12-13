<p align="center">
  <img src="docs/PaperTree.png" alt="PaperTree logo" width="128" height="128">
</p>

<h1 align="center">PaperTree</h1>

<p align="center">
  A personal research library for macOS.<br>
  <a href="https://github.com/x7qiu/PaperTree/releases/latest"><strong>Download for Apple Silicon</strong></a> ·
  <a href="#start-here">Quick start</a> ·
  <a href="#development">Build from source</a>
</p>

PaperTree keeps your PDFs, Markdown notes, and metadata in a folder you control. Organize one paper into several collections without copying it, search the full text of your library, and open papers in your favorite PDF reader.

| Organize | Read and write | Find and cite |
| --- | --- | --- |
| Nested collections, smart filters, colored tags, and reading status | External PDF annotations, separate notes windows, offline LaTeX preview, and note history | Local full-text search, duplicate detection, metadata lookup, and BibTeX export |

## Install

The prebuilt app requires **macOS 14 or later on Apple Silicon**. Download the app ZIP from [Releases](https://github.com/x7qiu/PaperTree/releases/latest), unzip it, and drag **PaperTree.app** to Applications. The release notes include a SHA-256 verification command.

> [!NOTE]
> The app is ad-hoc signed and has not been notarized by Apple. macOS may block the downloaded app. See [Apple’s guidance on opening apps](https://support.apple.com/en-us/102445) or [build PaperTree locally](#development).

## Start here

Open **PaperTree**. PaperTree creates a library in **Documents/PaperTree Library** by default. To start with a different folder, choose **File → Choose Library** before importing. Choose a dedicated folder. The app never moves an existing library when you switch.

1. Drop PDF or UTF-8 BibTeX files on the main pane, or use ⌘I. PaperTree copies PDFs. Your source files stay in place.
2. Select a paper and choose **Edit** to correct metadata, set a citation key, or link related papers. Separate authors with semicolons. A BibTeX record without a PDF has an **Attach PDF** action.
3. Double-click a PDF row or press ⌘O to read the library copy with the Mac’s default PDF app. Choose the default in Finder’s Get Info → Open with. Save highlights into that PDF. PaperTree periodically reindexes changed files and shows embedded text annotations in the inspector. Text selection depends on the PDF’s text layer and annotation geometry. There is no OCR or support for viewer-private annotation databases.
4. Create nested collections from the sidebar. Use a selection’s context menu to toggle memberships, change status, manage tags, rename PDFs, or export BibTeX. Removing a collection preserves papers and promotes its children. Trash is reversible and keeps all files on disk.
5. Use ⌘F for words in metadata, PDF text, annotations and notes. Search matches word prefixes. Filter by year range, any comma-separated venue substring, all specified tags and status. A smart collection evaluates a saved filter over the whole active library. Recent lists show the latest 50 items.
6. Press ⌘N with a paper selected to open its notes. Write Markdown, paste a screenshot, insert a template, link another paper, or insert the current PDF annotations. Preview supports inline `$x^2$` and display `$$x^2$$` math. History restores past note snapshots. Changes save after a short pause and when the window loses focus.
7. ⌘T edits the tags assigned to the selected papers. ⇧⌘C copies BibTeX. The context menu also copies a single key. The importer handles ordinary braced, quoted and numeric fields. It does not expand BibTeX macros or resolve cross-references.

## Change a tag everywhere

Right-click a tag in the sidebar or the paper inspector and choose **Rename Tag…** or **Delete Tag…**. Check the number of affected papers before confirming. The change includes papers in Trash. Deleting a tag keeps the PDFs, notes, and other tags. Use **Tag Color** to change its color across the library.

A rename keeps the tag’s color. If the name already exists, **Merge Tags** combines the two without duplicates and keeps the destination color. Smart Collection tag filters follow renames. Deleting a tag removes its filter condition, so a collection with no remaining filters shows all active papers. Free-text queries stay unchanged.

When entering several tags in a filter or with ⌘T, put double quotes around a name containing commas, for example `"Design, History", Art`. The rename field always accepts a single name, including commas.

## Data, privacy and Google Drive

* Each paper has a stable directory under `Papers/<UUID>/` containing metadata.json, the optional PDF, notes.md when edited, and Images when needed. Library.json stores collection definitions and preferences after your first change. Preserve History directories. They contain previous JSON and Markdown revisions, including deleted text, and grow with editing.
* Keep the SQLite search index under Application Support/PaperTree local. A second Mac builds its own index. ⇧⌘R refreshes the library and reprocesses PDF text. Allow time for initial indexing.
* For Google Drive, **mirror** a dedicated folder and use Choose Library on both Macs. To move an existing library, quit the app, copy the entire library into a mirrored folder, let Drive finish, then select the copy. Retain the original until verified. File transfers and sync status are managed by Drive. The app works offline with locally available files.
* Let sync finish before switching Macs. Avoid editing the same files concurrently. PaperTree checks for intervening local changes before writing, preserves metadata and Markdown snapshots under History, and warns about detected conflicts. To recover JSON, quit on both Macs, back up the library, inspect the relevant History folder, copy the desired revision over its corresponding file, and sync before reopening. Cloud conflicts can arrive after either Mac saves. There is no automatic cross-device merge, and PDF version recovery depends on the viewer or storage provider. Keep independent backups.
* Automatic online lookup sends detected identifiers to Crossref or arXiv. Turn it off in Library Settings to keep imports offline. Manual lookup is available from Edit. Verify extracted fields, especially when identifiers occur in references. PDFs and notes are never uploaded by the metadata lookup. Choosing a synced folder lets that service transfer your library.
* The app is ad-hoc signed for local use. It has no backend or account requirement.

## Development

Use Swift 6 or newer with the macOS SDK. The repository includes the offline renderer and fonts.

```sh
Scripts/swiftpm.sh test
Scripts/build.sh
open dist/PaperTree.app
```

The SwiftPM wrapper sets framework paths for Swift Testing with standalone Command Line Tools. Build the bundle to include the offline WebKit preview assets. Sources/PaperTreeCore contains the storage, indexing, parsing and PDF logic. Sources/PaperTree contains the SwiftUI interface. To regenerate the icon, run `swift Scripts/Icon.swift .build/PaperTree.iconset` followed by `iconutil -c icns .build/PaperTree.iconset -o Resources/PaperTree.icns`.

The offline renderer bundles markdown-it 14.1.1 and KaTeX 0.16.22 with their licenses in Resources/Web. The app disables raw HTML and remote images in Markdown.


## Releases

Run `Scripts/package.sh` on Apple Silicon to build and verify the ZIP and SHA-256 file in `dist/`. To publish a version, update the version and build number in `Resources/Info.plist`, update [the release notes](RELEASE_NOTES.md), and push a matching `vX.Y.Z` tag after the checks on main pass. GitHub Actions tests the tagged source, verifies the packaged app, and publishes both files on GitHub Releases.

## License

PaperTree is available under the [MIT License](LICENSE). The bundled renderer and its dependencies retain their [own license notices](Resources/Web/).
