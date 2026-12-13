# PaperTree guide

[Back to PaperTree](../README.md)

## Start here

Light mode uses sage and warm ivory. Dark mode follows your Mac’s appearance. When the paper list narrows, **Import** becomes a plus icon and **Refresh Citations** becomes a circular arrow.

Open **PaperTree**. PaperTree creates a library in **Documents/PaperTree Library** by default. To start with a different folder, choose **File → Choose Library** before importing. Choose a dedicated folder. The app never moves an existing library when you switch.

1. Drop PDF or UTF-8 BibTeX files on the main pane, or use ⌘I. PaperTree copies PDFs. Your source files stay in place.
2. Select a paper and choose **Edit** to correct metadata, set a citation key, or link related papers. Separate authors with semicolons. A BibTeX record without a PDF has an **Attach PDF** action.
3. Double-click a PDF row or press ⌘O to read the library copy with the Mac’s default PDF app. Choose the default in Finder’s Get Info → Open with. Save highlights into that PDF. PaperTree periodically reindexes changed files and shows embedded text annotations in the inspector. Text selection depends on the PDF’s text layer and annotation geometry. There is no OCR or support for viewer-private annotation databases.
4. Create nested collections from the sidebar. Use a selection’s context menu to toggle memberships, manage tags, rename PDFs, or export BibTeX. Removing a collection preserves papers and promotes its children. Trash is reversible and keeps all files on disk.
5. Use ⌘F for words in metadata, PDF text, annotations and notes. Search matches word prefixes. Filter by year range, any comma-separated venue substring, and all specified tags. A smart collection evaluates a saved filter over the whole active library. Recent lists show the latest 50 items.
6. Press ⌘N with a paper selected to open its notes. Write Markdown, paste a screenshot, insert a template, link another paper, or insert the current PDF annotations. Preview supports inline `$x^2$` and display `$$x^2$$` math. History restores past note snapshots. Changes save after a short pause and when the window loses focus.
7. ⌘T edits the tags assigned to the selected papers. ⇧⌘C copies BibTeX. The context menu also copies a single key. The importer handles ordinary braced, quoted and numeric fields. It does not expand BibTeX macros or resolve cross-references.

## Notes and highlights at a glance

The paper list shows a green note icon beside the title when your Markdown notes contain text or an image, and an amber highlighter for highlights embedded in the PDF. Hover over the icons to see the highlight count. Both appear automatically. Comments, underlines, and strikeouts remain accessible in the inspector.

After an upgrade from 1.0, PaperTree refreshes the local PDF index to distinguish highlights from other annotations. Previously saved Smart Collections keep their other filters. A collection that only filtered by reading status now matches all active papers. Upgrade all Macs before editing a shared library because older versions expect a reading status field.

## Read a paper’s abstract

Single-click a paper to see its details, open the PDF, or launch **My Notes** in a separate window. Double-clicking still opens the PDF. The inspector also shows a note preview, tags, citation tools, related papers, and available annotations.

PaperTree shows a saved abstract first. Otherwise it looks for a labelled abstract in the local PDF text, including for papers already in your library. **From PDF** marks automatically extracted text. Use **Edit…** beside the abstract to correct it and save it to the paper’s metadata. Viewing the preview never changes the PDF or metadata.

Scans and unusual layouts may give incomplete results. Use **Add…** to paste an abstract, or **Look Up Online** for an empty abstract when a DOI or arXiv ID is available. The lookup changes only the draft until you save.

## Explore citations

Click the **Citations** column to sort by count. Unmatched papers stay at the bottom in either direction. **Most Cited** opens with the highest count first.

Select a paper. Choose **References** for the papers it cites, or **Cited by** for later work that cites it. You can also press ⌥⌘R.

- **Load Citations** sends the paper’s identifier to OpenAlex. **Refresh** updates counts and reloads the first page of both lists. Use **Load More** for the next 50 links. The app supports up to 10,000 results per direction.
- **Find Match** lets you search Crossref by title. Check the title, author and year before choosing **Use Match**. You can also enter a DOI, arXiv ID or OpenAlex work ID. Check the matched title, especially for preprints. Matching leaves your paper metadata unchanged.
- Click a result’s title to open it on OpenAlex. **In Library** opens the local paper. Search and **In my library** filter the loaded pages using known IDs.
- **Refresh Citations** in the library header updates counts for all active papers, even when a filter is applied. On narrow windows, look for the circular arrow. Choose **Stop Refresh** to cancel. PaperTree sends identifiers to OpenAlex in batches, skips papers without usable IDs and leaves detailed lists untouched. A dash means unknown. The trophy marks the highest positive count among at least two matched records, including ties.
- **FWCI** is OpenAlex’s field-weighted citation impact. A value of 1 is the expected citation rate for similar works of the same type, year and field. Citation counts alone cannot establish research quality. [How OpenAlex calculates citations](https://help.openalex.org/data/works/citations/)

Citation requests are manual. No PDFs, notes or tags are sent. Citation matches, counts and loaded pages are cached separately on each Mac, under Application Support/PaperTree/Citations. Check the dates for counts and lists separately. The last successful results remain available if a request fails. Editing the paper title or identifier invalidates its match. OpenAlex coverage varies, and linked lists can be shorter than reported totals. If you hit a rate limit, retry later.

## Assign tags

Click a sidebar tag to filter the library. To add a tag, drag it onto a paper row or drag a paper onto the sidebar tag. The highlighted row shows the target. Hold near the top or bottom edge to scroll.

Dragging from or onto a selected row tags the whole selection. An unselected row changes on its own. Drops save immediately and skip duplicates. Press Escape to cancel a drag, ⌘Z to undo a drop, or ⇧⌘Z to redo it. Undo keeps tags the papers already had.

Select one or more papers. Press ⌘T or choose **Manage Tags**. Drag a tag from **All tags** into **Assigned tags**, or click it. The full list scrolls. Use **Find a tag** to narrow it down.

A checkmark means all selected papers have the tag. A fraction such as **1/3** means one of three has it. Dragging that tag adds it to the rest. Click × to remove a tag from the selection. **Save** applies your changes. **Cancel** discards them.

Tags appear alphabetically. Widen the Tags column to reveal more. A +N count shows how many are hidden. Hover over the cell or open Paper Details for the full list.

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

Run `Scripts/package.sh` on Apple Silicon to build and verify the ZIP and SHA-256 file in `dist/`. To publish a version, update the version and build number in `Resources/Info.plist`, update [the release notes](../RELEASE_NOTES.md), and push a matching `vX.Y.Z` tag after the checks on main pass. GitHub Actions tests the tagged source, verifies the packaged app, and publishes both files on GitHub Releases.
