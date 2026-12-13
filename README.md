<p align="center">
  <img src="docs/PaperTree.png" alt="PaperTree logo" width="104" height="104">
</p>
<h1 align="center">PaperTree</h1>
<p align="center">
  A personal paper library for macOS.<br>
  <a href="https://github.com/x7qiu/PaperTree/releases/latest"><strong>Download for Apple Silicon</strong></a> ·
  <a href="docs/Guide.md">User guide</a> ·
  <a href="#development">Build from source</a>
</p>

![PaperTree showing collections, tagged papers and the selected paper’s abstract](docs/screenshots/library.png)

Drop in PDFs or BibTeX. Group papers by project. Keep one PDF per paper.

## Read the abstract. Keep your notes close.

<table>
<tr>
<td width="47%" valign="top">
<p><strong>Select a paper.</strong> Copy its abstract or citation.</p>
<img src="docs/screenshots/details.png" alt="Paper Details with an abstract extracted from the PDF, notes preview and Copy BibTeX">
</td>
<td width="53%" valign="top">
<p><strong>Open My Notes.</strong> Write in Markdown.</p>
<img src="docs/screenshots/notes.png" alt="Separate Markdown notes window with a key finding and follow-up questions">
<p><strong>Save a search.</strong> Smart Collections update automatically.</p>
<img src="docs/screenshots/filters.png" alt="Filtering papers by tag, venue and publication year">
</td>
</tr>
</table>

## Spot notes and highlights

Green means notes. Orange means PDF highlights. Hover for a count.

![The Marks column showing both icons, notes alone, highlights alone and neither](docs/screenshots/marks.png)

Double-click to open your PDF reader. Save highlights in the PDF.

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
