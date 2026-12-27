<p align="center">
  <img src="docs/PaperTree.png" alt="PaperTree logo" width="104" height="104">
</p>
<h1 align="center">PaperTree</h1>
<p align="center">
  Organize papers and write Markdown notes on your Mac. Read offline on Android.<br>
  <a href="https://github.com/x7qiu/PaperTree/releases/latest"><strong>Download for Apple Silicon</strong></a> ·
  <a href="docs/Guide.md">User guide</a> ·
  <a href="#development">Build from source</a> ·
  <a href="#read-on-android">Android reader</a>
</p>

![PaperTree library with nested tags, citation counts, notes, highlights and the selected paper’s abstract](docs/screenshots/library.png)

Drop in PDFs or BibTeX. Drag papers onto [collections](docs/Guide.md#collections) in the sidebar. Each paper can belong to several collections. Double-click to read and highlight it in your PDF viewer.

<table>
<tr>
<td width="34%" valign="top"><img src="docs/screenshots/collections.png" alt="Seminar expanded into two subcollections with paper counts"></td>
<td valign="top">
<h3>Nest collections</h3>
<p>Drag a collection onto another. Drop it on <strong>Collections</strong> to bring it back to the top level.</p>
<p>Parents count each paper once. Smart Collections count matching papers.</p>
</td>
</tr>
</table>

## Read on Android

Open your Mac library from Google Drive. Browse **Favourites** and nested collections. Search notes and downloaded PDFs. Tap **Download All** before a trip.

<img src="android/screenshots/library-light.png" alt="Phone showing paper tags, download status and Download All" width="24%"> <img src="android/screenshots/library-dark.png" alt="Tablet showing the paper list beside details in dark mode" width="73%">

View PDF highlights and comments. Follow a citation back to the paragraph that mentions it. Android keeps your place on each device and leaves the shared library read-only.

[Build the personal Android reader](android/README.md#build-and-sign) · [Connect Google Drive](android/README.md#connect-google-drive) · [Update an existing installation](android/README.md#check-for-updates-on-android)

## Browse by venue and year

Expand **Venues**. Click a conference or journal for all years. Pick a year to narrow the list.

<table>
<tr>
<td width="28%" valign="top"><img src="docs/screenshots/venues.png" alt="IMC and SIGCOMM expanded into publication years with paper counts"></td>
<td width="72%" valign="top">
<img src="docs/screenshots/aliases.png" alt="Manage Venues groups three saved spellings under SIGCOMM">
<p>Open <strong>File → Manage Venues…</strong> to group different spellings. Original metadata and BibTeX stay intact.</p>
</td>
</tr>
</table>

## Clear your untagged papers

Click **Untagged**. Drag a tag onto a paper. It leaves this list as soon as it has a tag.

![Untagged showing two papers awaiting their first tag](docs/screenshots/untagged.png)

Click a sidebar heading to collapse it. PaperTree remembers your sections on this Mac. [Organization guide](docs/Guide.md#organize-your-sidebar)

## Write in live Markdown

Select one or more papers and press **⌘N**. Each note opens in its own tab. Click an equation to edit its LaTeX. Check off tasks as you read.

<table>
<tr>
<td width="50%" valign="top">
<strong>Live Editor</strong><br>
<img src="docs/screenshots/notes.png" alt="Live note with a typeset equation, a reading checklist, a linked paper and highlighted Python code">
</td>
<td width="50%" valign="top">
<strong>Source</strong><br>
<img src="docs/screenshots/source.png" alt="The same note in dark mode showing the underlying Markdown and LaTeX">
</td>
</tr>
</table>

Paste screenshots. Use **Tab** and **Shift+Tab** to move list items. Adjust text size with **⌘+** and **⌘−**.

Notes autosave as <code>notes.md</code>. Press **⌘S** to save immediately. Restore earlier versions from **History**. [Editing shortcuts](docs/Guide.md#write-notes)

## Link papers and notes

Type **@** to search your library. Press **Return** to cite a paper. Hover to preview it. **⌘-click** to open its notes in a tab.

<table>
<tr>
<td width="50%" valign="top"><img src="docs/screenshots/mention.png" alt="Searching for a paper with @canopy"></td>
<td width="50%" valign="top"><img src="docs/screenshots/preview.png" alt="Citation preview with actions to open the PDF or notes"></td>
</tr>
</table>

Select the cited paper. In **Referenced in Notes**, click an excerpt to [jump back to the paragraph](docs/Guide.md#link-papers-in-notes).

<p align="center"><img src="docs/screenshots/backlinks.png" width="430" alt="Backlinks from two notes to the selected paper"></p>

## See why a paper matched

Press **⌘F**. Try `title:"winter canopy"` or `author:Chen year:2026`. Choose a search scope beside the magnifying glass.

![Search for canopy ranked by title, abstract, notes and PDF text, with excerpts and a page number](docs/screenshots/search.png)

Title matches come first. PDF matches show page numbers. Save a filter as a Smart Collection. [Search guide](docs/Guide.md#search-papers-and-notes)

## Build a tag tree

Drag one tag onto another to nest it. Drag left to move it back to the top level. Parent counts include each paper once, even across multiple subtags.

<table>
<tr>
<td width="28%" valign="top"><img src="docs/screenshots/hierarchy.png" alt="Color-coded sidebar tags grouped under Climate, Habitats and Methods"></td>
<td width="72%" valign="top">
<img src="docs/screenshots/tags.png" alt="Manage Tags showing shared and partially assigned tags across two papers">
<p>Drag tags onto papers or papers onto tags. Press <strong>⌘T</strong> to edit a selection. A fraction shows how many papers already have a tag.</p>
</td>
</tr>
</table>

## Follow citations in both directions

**References** shows what a paper cites. **Cited by** shows who cited it. Choose **In Library** to open a local match.

<p align="center"><img src="docs/screenshots/citations.png" width="705" alt="OpenAlex references in dark mode with matching papers in the library"></p>

Click **Refresh Citations** for updated counts. **Most Cited** ranks your papers. A trophy marks the leader.

![Papers ranked by citation count with notes and highlight indicators](docs/screenshots/ranking.png)

OpenAlex lookups are manual. Loaded lists work offline. [Citation data and privacy](docs/Guide.md#explore-citations)

## Keep your library portable

<table>
<tr>
<td width="42%" valign="top">
<p><strong>Review duplicates.</strong> Keep the current copy or replace its PDF. The previous PDF keeps its highlights in History.</p>
<img src="docs/screenshots/duplicate.png" alt="Comparison of an existing paper and an incoming revision">
</td>
<td width="58%" valign="top">
<p><strong>Open Library Settings.</strong> Check for missing files. Move your library or save a ZIP backup.</p>
<img src="docs/screenshots/storage.png" alt="Library controls and statistics for paper counts, disk usage, missing PDFs and broken records">
</td>
</tr>
</table>

Moving to another Mac? Unzip the backup. Choose **File → Choose Library…** and select the extracted folder. [Migration and sync](docs/Guide.md#manage-and-migrate-your-library)

## Choose your appearance

Choose Light, Dark or System in **View → Appearance**. Open **PaperTree → Settings…** for note size and spellcheck.

<p align="center"><img src="docs/screenshots/appearance.png" width="464" alt="PaperTree appearance settings with System, Light and Dark previews"></p>

*Screenshots use sample papers, notes and illustrative citation counts.*

## Install

**Android** · [Build and sign your own APK](android/README.md). The reader uses Google Play services and your own Google OAuth client. GitHub Releases hosts the Mac app only.

**Mac** · Requires macOS 14+ on Apple Silicon. Unzip the [latest release](https://github.com/x7qiu/PaperTree/releases/latest). Move PaperTree to Applications.

[What’s new in Mac 1.5.0](https://github.com/x7qiu/PaperTree/releases/tag/v1.5.0) · Note tabs, paragraph backlinks and nested collections.

The app is ad-hoc signed. Apple has not notarized it. [macOS may block it.](https://support.apple.com/en-us/102445)

Upgrading? Update all Macs sharing a library before saving custom venue names. [Library and backup guide](docs/Guide.md#manage-and-migrate-your-library)

## Development

Use Swift 6+ and the macOS SDK. The offline editor is bundled.

```sh
Scripts/swiftpm.sh test
Scripts/build.sh
open dist/PaperTree.app
```

[Rebuild the editor](docs/Guide.md#development) · [Release instructions](docs/Guide.md#releases) · [MIT license](LICENSE) · [Third-party notices](Resources/Web/)
