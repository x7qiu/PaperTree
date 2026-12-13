PaperTree’s first release brings a personal research library to Apple Silicon Macs running macOS 14 or later.

- Import PDFs and BibTeX, then organize papers with nested collections, saved filters, and tags.
- Rename, merge, or delete tags across the library.
- Search PDF text, annotations, and notes. Keep reading and highlighting in your preferred PDF viewer.
- Write Markdown notes in separate windows with offline math preview, images, and links between papers.
- Keep a portable folder of PDFs, Markdown, and JSON. Each Mac builds its own search index.

### Install

Download **PaperTree-1.0.0-macOS-arm64.zip** under Assets. Unzip it and drag **PaperTree.app** to Applications. The accompanying SHA-256 file lets you check the download with the following command in the same folder.

```sh
shasum -a 256 -c PaperTree-1.0.0-macOS-arm64.zip.sha256
```

This build is ad-hoc signed and has not been notarized by Apple. macOS may block it on first launch. You can also [build from source](https://github.com/x7qiu/PaperTree#development).

### Before importing

Online metadata lookup sends detected identifiers to Crossref or arXiv. Turn it off in Library Settings for offline imports. For multi-Mac use, let your sync service finish before editing on a second Mac. PaperTree does not merge concurrent edits automatically.
