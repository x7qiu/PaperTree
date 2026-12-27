# PaperTree guide

[Back to PaperTree](../README.md) · [Read on Android](#read-on-android)

## Start here

Open **PaperTree → Settings…** (⌘,) or **View → Appearance** to choose **System**, **Light** or **Dark**. System follows macOS by default. Light uses sage and warm ivory. The choice takes effect immediately in all PaperTree windows and stays on this Mac across libraries.

When the paper list narrows, **Import** becomes a plus icon and **Refresh Citations** becomes a circular arrow.

Open **PaperTree**. PaperTree creates a library in **Documents/PaperTree Library** by default. To start with a different folder, choose **File → Choose Library** before importing. Choose a dedicated folder. The app never moves an existing library when you switch.

1. Drop PDF or UTF-8 BibTeX files on the main pane, or use ⌘I. PaperTree copies PDFs. Your source files stay in place.
2. Select a paper and choose **Edit** to correct metadata, set a citation key, or link related papers. Separate authors with semicolons. In **Conference or journal**, type two characters to see suggestions from other active papers. Choose a suggestion or type a new name. A BibTeX record without a PDF has an **Attach PDF** action.
3. Double-click a PDF row or press ⌘O to read the library copy with the Mac’s default PDF app. Choose the default in Finder’s Get Info → Open with. Save highlights into that PDF. PaperTree periodically reindexes changed files and shows embedded text annotations in the inspector. Text selection depends on the PDF’s text layer and annotation geometry. There is no OCR or support for viewer-private annotation databases.
4. Create nested collections from the sidebar. Drag one or more papers onto a collection to add them. Use the selection’s context menu to remove memberships, manage tags, rename PDFs, or export BibTeX. Removing a collection preserves papers and promotes its children. Trash is reversible and keeps all files on disk.
5. Use ⌘F to [search papers and notes](#search-papers-and-notes). Filter by year range, any comma-separated venue substring, and all specified tags. A smart collection evaluates a saved filter over the whole active library. Recent lists show the latest 50 items.
6. Press ⌘N with a paper selected to open its notes. Write Markdown, paste a screenshot, insert a template, link another paper, or insert the current PDF annotations. The [Live Editor](#write-notes) displays formatted Markdown as you type. History restores past note snapshots. Changes save after a short pause and when the window loses focus.
7. ⌘T edits the tags assigned to the selected papers. ⇧⌘C copies BibTeX. The context menu also copies a single key. The importer handles ordinary braced, quoted and numeric fields. It does not expand BibTeX macros or resolve cross-references.

## Organize your sidebar

Click **Library**, **Collections**, **Smart Collections**, **Tags** or **Venues** to collapse or reopen a section. PaperTree remembers these choices on this Mac. The sidebar totals always cover the active library. The number above the paper list reflects the current search and filters.

Click the star in a paper’s details to add it to **Favorites**. Click again to remove it. To star several papers, select them and choose **Add to Favorites** from the context menu.

**Untagged** shows papers with no assigned tags. Add a tag by dragging, or select several papers and press ⌘T. They leave the list automatically. A parent tag counts a paper once even if it has several tags in that branch. Papers in Trash are excluded.

### Collections

The number beside a collection counts distinct papers in that collection and its subcollections. A paper filed in several of them counts once in the parent. Smart Collections show how many papers match their saved rules. Both totals exclude Trash and stay the same during temporary searches.

Drag a collection onto another collection to make it a subcollection. A horizontal bar marks the new parent. The collection keeps its papers and subcollections. To move it back out, drop it on the **Collections** heading or the **Top level** target at the bottom of the sidebar. You can also drag to the sidebar’s left edge. Press **⌘Z** to undo a move or **⇧⌘Z** to redo it.

Drag a paper onto a collection or subcollection. The highlighted row shows the destination. To add several papers together, select them first and drag any selected row. You can scroll the sidebar during a drag. Press **Escape** to cancel.

Each paper keeps its original PDF and all existing memberships. PaperTree skips duplicates. **⌘Z** undoes only the new memberships and **⇧⌘Z** restores them. Smart Collections use saved filters and cannot accept drops.

### Venues and years

Click a venue to see all its papers. Use the chevron beside it to show years, newest first. **No venue** and **Unknown year** help you find incomplete records. The year comes from the paper’s Year field.

PaperTree groups familiar spellings like **ACM SIGCOMM** and **SIGCOMM** under one name. It recognizes a built-in set of conference names and common publication-year variants. Other names remain separate unless you group them. Hover over a venue in the paper list to see the original.

1. Choose **File → Manage Venues…** or click the sliders beside **Venues**.
2. Search for a saved venue or display name. Enter the same **Display as** name on any rows that belong together.
3. Click **Save**. To undo a rule, open the row’s **…** menu and choose **Use Automatic Name**. Choose **Use Original Name** to keep a spelling separate from an automatic group.

The paper list, details and venue tree use display names. Search and Smart Collection venue filters can match both original and display names. Edit Details still shows the original text. BibTeX, filenames and PDF files are unchanged. Custom rules live in `Library.json` and travel with your library. Update every Mac to 1.4 or later before editing shared library settings.

## Write notes

Select one or more papers and press **⌘N**. Each paper opens in its own tab in the Notes window. Open the same paper again to return to its tab. Use **⌘W** to close the current tab.

<img src="screenshots/tabs.png" width="660" alt="Three notes open in Mac tabs, with Saved and Save in the bottom right">

PaperTree saves each note to its own `notes.md` about 650 milliseconds after you stop typing. Switching tabs, leaving the editor, closing a tab or quitting also triggers a save. Click **Save** in the bottom right or press **⌘S** to save immediately. **Saved** means the local file is up to date. Google Drive syncs it separately. If another device changed the note, check **History** before reloading.

The Live Editor displays headings, emphasis, quotes, lists, tables, local images, math and fenced code in place. Click inside formatted text to edit its Markdown. Click a rendered equation, image or table to reveal its source. Move the cursor outside it to see the result.

- The default note font size is 17 px. Use **⌘+** and **⌘−** in a note or choose **PaperTree → Settings… → Notes → Font size** (12–32 px). **⌘0** resets the size. The preference applies to Live Editor and Source across libraries on this Mac.
- **Source** shows the same note with all Markdown visible. Switch back to **Live Editor** without losing your selection or undo history.
- Use **⌘B** for bold, **⌘I** for italics, and **⌘K** for a link. **⌘Z** undoes an edit and **⇧⌘Z** redoes it. In the library, ⌘I still imports papers.
- Start a new line with `- ` to begin a bullet, even immediately after a paragraph. Press **Tab** anywhere in an item to nest it under its previous sibling. **Shift+Tab** moves it up one level. Select several sibling items to move them together. Children and continuation lines move with each item. Press **⌘Z** to undo. Live Editor lines up wrapped text under the first word. A lone dash keeps the preceding paragraph in body text. Use `---` directly below text for an underlined heading.
- Right-click a red underline for macOS spelling suggestions. **Ignore Spelling** skips the word while that note is open. **Learn Spelling** adds it to your Mac’s dictionary. Code, math and link destinations are excluded. Turn checking on or off in **PaperTree → Settings… → Notes**.
- Type `- [ ]` followed by a space and some text to create a task. Click the box to toggle it. Return continues a list.
- Use `$x^2$` for inline math or `$$x^2$$` for display math. The editor also accepts `\(...\)` and `\[...\]`.
- Start a fenced code block with three backticks and a language such as `python`, `swift`, `js`, `ts`, `c++`, `rust`, `go`, `json` or `bash`. End it with three backticks.
- Paste a screenshot or use **Insert → Insert Image…**. Images are stored as PNG files under the paper’s `Images/` folder. Use **Insert → Link Paper** to insert a reference at the cursor. ⌘-click a link to open it.
- Use **History** to restore a saved version. PaperTree keeps the current version in history before restoring. The note remains a plain `notes.md` file.

### Link papers in notes

Type **@** in a note to see recent papers. Keep typing a title, author, year, tag, or keyword to search your library. Use **↑** and **↓** to choose a match, then press **Return** or click it. **Escape** dismisses the list. You can also use **Insert → Link Paper**.

The Live Editor shows an author–year citation. Hover for details and quick access to the PDF, when attached, or the paper’s notes. **⌘-click** opens the notes in a tab. In Source, the citation is a Markdown link. You can edit its label without changing the paper ID.

Select the cited paper in your library. **Referenced in Notes** groups saved mentions by source paper. Click an excerpt to open the note and briefly highlight the paragraph. Citing the same paper twice in one paragraph creates one backlink. Separate paragraphs and list items each have their own backlink.

Backlinks use the local search index. Existing paper links keep their labels. Editing or removing a link updates the list when the note saves. PaperTree skips notes in Trash and leaves the cited paper’s files unchanged.

## Import a revised paper

Drop files into PaperTree or press ⌘I. When a PDF matches a previous import, DOI or arXiv ID, PaperTree compares the library and incoming copies. An exact title match also prompts you and offers **Import Separately** for distinct papers.

- **Keep Existing** is the default. When importing into a collection, this adds the existing paper to that collection. A paper in Trash stays there unless you choose to restore it.
- **Replace PDF** keeps the record, filename, notes, tags, collections, citation key and links. Save and close the current PDF first. If the new PDF has different details, you can also apply its supplied bibliographic fields. Matching BibTeX imports offer **Replace Details** and leave the PDF intact.
- **Skip Remaining Duplicates** skips this match and further duplicates in the batch. New papers still import. A matching DOI or arXiv ID can still fill a record that has no PDF attached.

Highlights stay embedded in their own PDF. Before replacing a different PDF, PaperTree saves the old version under `History/PDFs` in the paper’s folder. Right-click the paper and select **Show Previous PDFs in Finder** to open that folder. Identical files take no extra history space.

## Search papers and notes

Press **⌘F**. The menu beside the magnifying glass switches between **Everything**, **Title & Author**, **Metadata**, **PDF Content**, and **Notes & Highlights**. Searches stay within the selected sidebar view and any active filters. Saved Smart Collections keep their search scope. Older saved searches default to Everything.

| Try | Result |
| --- | --- |
| `wire guard` | Both terms must match the paper. They can match different fields or parts of one word. |
| `"packet processing"` | Adjacent words in order within one field or PDF page. |
| `author:Smith year:2023` | Author and publication year together. |
| `title:"data path" venue:NSDI` | A phrase in the title and a venue. |
| `tag:"Network Security"` | A phrase within a tag. |
| `notes:revisit pdf:latency` | A note and a PDF passage in the same paper. |

A prefix overrides the menu for that term. Other prefixes include `abstract:`, `identifier:`, `highlight:`, `comment:` and `references:`. Use **Filter** for exact tags and date ranges.

Unquoted terms match word prefixes. For longer terms PaperTree also looks inside words and tolerates a single typo in titles, authors and tags. Quotes turn off approximate matching. A local spelling rule recognizes some technical abbreviations and hyphenated terms.

Title matches rank above incidental mentions. Recognized reference sections carry the least weight. The line beneath each result shows the strongest match, with page numbers for PDFs and annotations. Hover over it for more context. Click a column to sort manually. Most Cited and the recent views keep their own order.

Search runs on your Mac. The first launch after this update rebuilds the local PDF index automatically. Some matches will appear only after indexing finishes. Scanned pages need a text layer.

<img src="screenshots/filters.png" width="396" alt="Filter papers by search scope, tags, venue and years, then save a Smart Collection">

## Notes and highlights at a glance

The paper list shows a green note icon beside the title when your Markdown notes contain text or an image, and an amber highlighter for highlights embedded in the PDF. Hover over the icons to see the highlight count. Both appear automatically. Comments, underlines, and strikeouts remain accessible in the inspector.

After an upgrade from 1.0, PaperTree refreshes the local PDF index to distinguish highlights from other annotations. Previously saved Smart Collections keep their other filters. A collection that only filtered by reading status now matches all active papers. Upgrade all Macs before editing a shared library because older versions expect a reading status field.

## Read a paper’s abstract

Single-click a paper to see its details, open the PDF, or launch **My Notes** in a separate window. Double-clicking still opens the PDF. The inspector also shows a note preview, tags, citation tools, related papers, and available annotations.

PaperTree shows a saved abstract first. Otherwise it looks for a labelled abstract in the local PDF text, including for papers already in your library. **From PDF** marks automatically extracted text. Use **Edit…** beside the abstract to correct it and save it to the paper’s metadata. Viewing the preview never changes the PDF or metadata.

Scans and unusual layouts may give incomplete results. Use **Add…** to paste an abstract, or **Look Up Online** for an empty abstract when a DOI or arXiv ID is available. The lookup changes only the draft until you save.

<img src="screenshots/details.png" width="405" alt="Paper details with paragraph backlinks, abstract, tags and collections">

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

Drag a sidebar tag onto its new parent. A horizontal bar marks the destination. For a distant tag, keep holding the mouse button and scroll with the wheel or trackpad. You can also hold the pointer near the top or bottom of the list to scroll automatically.

To move a subtag back to the top level, release it at the left edge of the sidebar or on **Top level** at the bottom. The **Tags** heading also works. The tag keeps its children and paper assignments. Press ⌘Z to undo a move. You can also right-click a tag and choose **Move Tag…**.

Click a parent to include papers tagged anywhere below it. Subtags inherit their parent’s color unless they have an explicit color. Choose **Tag Color → Use Parent Color** to restore inheritance.

Click a sidebar tag to filter the library. To add a tag, drag it onto a paper row or drag a paper onto the sidebar tag. The highlighted row shows the target. Hold near the top or bottom edge to scroll.

Dragging from or onto a selected row tags the whole selection. An unselected row changes on its own. Drops save immediately and skip duplicates. Press Escape to cancel a drag, ⌘Z to undo a drop, or ⇧⌘Z to redo it. Undo keeps tags the papers already had.

Select one or more papers. Press ⌘T or choose **Manage Tags**. Drag a tag from **All tags** into **Assigned tags**, or click it. The full list scrolls. Use **Find a tag** to narrow it down.

A checkmark means all selected papers have the tag. A fraction such as **1/3** means one of three has it. Dragging that tag adds it to the rest. Click × to remove a tag from the selection. **Save** applies your changes. **Cancel** discards them.

Tags appear alphabetically. Widen the Tags column to reveal more. A +N count shows how many are hidden. Hover over the cell or open Paper Details for the full list.

## Change a tag everywhere

Right-click a tag in the sidebar or the paper inspector and choose **Rename Tag…** or **Delete Tag…**. Check the number of affected papers before confirming. The change includes papers in Trash. Deleting a tag keeps the PDFs, notes, and other tags. Use **Tag Color** to change its color across the library.

A rename keeps the tag’s color. If the name already exists, **Merge Tags** combines the two without duplicates and keeps the destination color. Smart Collection tag filters follow renames. Deleting a tag removes its filter condition, so a collection with no remaining filters shows all active papers. Free-text queries stay unchanged.

When entering several tags in a filter or with ⌘T, put double quotes around a name containing commas, for example `"Design, History", Art`. The rename field always accepts a single name, including commas.

## Manage and migrate your library

Open **Library Settings** at the bottom of the sidebar or choose **File → Library Settings…**. Select **Library**. The folder shown there contains your library. **Show in Finder** opens it. **Choose Library…** switches folders and leaves the current files in place. Import options and the note template are under **Import & Notes**.

**Library Statistics** counts active papers and Trash separately. Library size includes the files in Trash, images and revision history. **Metadata only** means no PDF has been attached. **Missing PDFs** identifies unavailable attachments. **Broken records** flags missing or invalid metadata and unrecognized paper folders. Use **Show in Finder** beside a problem to inspect its folder, then click **Refresh** to check again.

Before a move or backup, save and close PDFs, finish note edits and let any cloud sync finish. Keep the library in its own folder with all files downloaded. Choose a destination outside the library.

* **Backup Library…** creates and verifies a new ZIP. The current library stays active. The archive includes PDFs and embedded highlights, tags, collections, notes, images, Trash and history. It may contain deleted text. Store it somewhere private.
* **To restore or migrate**, unzip the backup on the destination Mac. Use **Choose Library…** to select the extracted folder containing `Papers`. Use the same or a newer PaperTree build. The search index rebuilds automatically. Use **Refresh Citations** to repopulate local citation counts.
* **Move Library…** creates a folder with the current library’s name inside the destination you choose. PaperTree checks the files, opens the new library, then sends the original folder to the Mac’s Trash. Removing a synced original also affects other devices. Point those Macs at the new location after sync completes. If the original cannot be put in Trash, PaperTree keeps it and reports the active path.

## Read on Android

1. [Build the reader](../android/README.md#build-and-sign) and [connect Google Drive](../android/README.md#connect-google-drive). Select the library folder that contains `Papers`.
2. Open **Collections & filters → Favourites** for the papers you starred on your Mac. Choose **Download and read** for one paper or **Download All** for the entire active library.
3. Tap the page counter to browse highlights and comments. On a tablet, open **Notes** beside the PDF. Tap a citation to preview its paper.
4. After editing on the Mac, let Drive finish syncing. Close the PDF on Android and pull down to refresh. Use **⋮ → Full Refresh** to reread the library metadata. Use **⋮ → Check for Updates** to update the app itself.

The reader uses read-only Drive access. Downloads, the search index and reading positions stay on each device. [Offline reading and sync](../android/README.md#refresh-the-library)

## Data, privacy and Google Drive

* Each paper has a stable directory under `Papers/<UUID>/` containing metadata.json, the optional PDF, notes.md when edited, and Images when needed. Library.json stores collections, tag relationships, venue names and library preferences after your first change. Preserve History directories. They contain previous JSON and Markdown revisions, including deleted text, and grow with editing.
* Keep the SQLite search index under Application Support/PaperTree local. A second Mac builds its own index. ⇧⌘R refreshes the library and reprocesses PDF text. Allow time for initial indexing.
* For Google Drive, **mirror** a dedicated folder and use Choose Library on both Macs. To relocate an existing library, back it up and use **Move Library…** to select a mirrored destination. Let Drive finish before choosing the new folder on another Mac. File transfers and sync status are managed by Drive. The app works offline with locally available files.
* Let sync finish before switching Macs. Avoid editing the same files concurrently. PaperTree checks for intervening local changes before writing, preserves metadata and Markdown snapshots under History, and warns about detected conflicts. To recover JSON, quit on both Macs, back up the library, inspect the relevant History folder, copy the desired revision over its corresponding file, and sync before reopening. Cloud conflicts can arrive after either Mac saves. There is no automatic cross-device merge. PaperTree saves previous PDFs during import replacement. Recovering edits made directly in a PDF viewer depends on the viewer or storage provider. Keep independent backups.
* Automatic online lookup sends detected identifiers to Crossref or arXiv. Turn it off in Library Settings to keep imports offline. Manual lookup is available from Edit. Verify extracted fields, especially when identifiers occur in references. PDFs and notes are never uploaded by the metadata lookup. Choosing a synced folder lets that service transfer your library.
* The Mac app is ad-hoc signed for local use and needs no account. The Android reader connects directly to Google Drive using your Google account.

## Development

Use Swift 6 or newer with the macOS SDK. The repository includes the offline renderer and fonts.

```sh
Scripts/swiftpm.sh test
Scripts/build.sh
open dist/PaperTree.app
```

The SwiftPM wrapper sets framework paths for Swift Testing with standalone Command Line Tools. Build the bundle to include the offline WebKit editor. If its resources are unavailable, notes open in the native plain-text editor. Sources/PaperTreeCore contains the storage, indexing, parsing and PDF logic. Sources/PaperTree contains the SwiftUI interface. To regenerate the icon, run `swift Scripts/Icon.swift .build/PaperTree.iconset` followed by `iconutil -c icns .build/PaperTree.iconset -o Resources/PaperTree.icns`.

The offline editor bundles CodeMirror 6, Lezer, markdown-it 14.1.1 and KaTeX 0.16.22 with licenses in Resources/Web. Raw HTML and remote images are disabled. Normal app builds use the checked-in editor bundle. After changing JavaScript in `Editor/`, rebuild the bundle and its license notices before running `Scripts/build.sh`.

```sh
cd Editor
npm ci --ignore-scripts
npm test
npm run build
```


## Releases

Android and macOS have separate versions. For Android, follow the [private signing and update instructions](../android/README.md#check-for-updates-on-android). The `vX.Y.Z` Git tags trigger the Mac release workflow.

Run `Scripts/package.sh` on a Mac to build and verify the Apple Silicon ZIP and SHA-256 file in `dist/`. The workflow runs tests on the host Mac and explicitly builds the release for arm64. To publish a version, update the version and build number in `Resources/Info.plist`, update [the release notes](../RELEASE_NOTES.md), and push a matching `vX.Y.Z` tag after the checks on main pass. GitHub Actions tests the tagged source, verifies the packaged app, and publishes both files on GitHub Releases.
