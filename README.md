<p align="center">
  <img src="docs/PaperTree.png" alt="PaperTree logo" width="104" height="104">
</p>
<h1 align="center">PaperTree</h1>
<p align="center">
  Organize research papers on your Mac. Follow citations. Keep notes beside each PDF.<br>
  <a href="https://github.com/x7qiu/PaperTree/releases/latest"><strong>Download for Apple Silicon</strong></a> ·
  <a href="docs/Guide.md">User guide</a> ·
  <a href="#development">Build from source</a>
</p>

![PaperTree’s sage sidebar, ivory paper list, citation counts and selected paper details](docs/screenshots/library.png)

Drop in PDFs or BibTeX. Add a paper to several collections. Keep one PDF.

## Follow citations in both directions

**References** shows what a paper cites. **Cited by** shows who cited it. Click **In Library** to open a local match.

![OpenAlex references in dark mode with local matches and citation counts](docs/screenshots/citations.png)

Click **Refresh Citations** to update library counts. **Most Cited** ranks matched papers. A dash means unknown.

![Papers ranked by citation count, with a trophy for the leader and icons beside the titles](docs/screenshots/ranking.png)

Lookups are manual. Loaded lists work offline. [How matching and refresh work](docs/Guide.md#explore-citations)

## Drag a tag or a paper

Drag a sidebar tag onto a paper. Or drag papers onto a tag. Click the tag to filter. Press ⌘Z to undo a drop.

![Manage Tags showing all available tags and partial assignments across two papers](docs/screenshots/tags.png)

Press **⌘T** to manage tags in bulk. A fraction shows partial assignments. Widen the Tags column to see more.

## Read and annotate

Double-click a paper to open your PDF reader. Green notes and amber highlights appear beside the title.

<table>
<tr>
<td width="47%" valign="top">
<p><strong>Select a paper.</strong> Read its abstract. Copy BibTeX.</p>
<img src="docs/screenshots/details.png" alt="The paper inspector with references, an extracted abstract and citation tools">
</td>
<td width="53%" valign="top">
<p><strong>Open My Notes.</strong> Write in Markdown.</p>
<img src="docs/screenshots/notes.png" alt="A separate Markdown notes window with a follow-up checklist">
<p><strong>Save a search.</strong> Smart Collections update automatically.</p>
<img src="docs/screenshots/filters.png" alt="Filtering papers by tag, venue and year">
</td>
</tr>
</table>

*Screenshots use sample papers and illustrative citation counts.*

## Install

Requires macOS 14+ on Apple Silicon. Unzip the [latest release](https://github.com/x7qiu/PaperTree/releases/latest). Move PaperTree to Applications.

The app is ad-hoc signed. Apple has not notarized it. [macOS may block it.](https://support.apple.com/en-us/102445)

[Upgrading from 1.0](docs/Guide.md#notes-and-highlights-at-a-glance) · [Privacy and sync](docs/Guide.md#data-privacy-and-google-drive)

## Development

Use Swift 6+ and the macOS SDK.

```sh
Scripts/swiftpm.sh test
Scripts/build.sh
open dist/PaperTree.app
```

[Release instructions](docs/Guide.md#releases) · [MIT license](LICENSE) · [Third-party notices](Resources/Web/)
