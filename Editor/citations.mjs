import { StateEffect, StateField } from "@codemirror/state"
import { Decoration, EditorView, hoverTooltip } from "@codemirror/view"
import { autocompletion } from "@codemirror/autocomplete"
import { syntaxTree } from "@codemirror/language"

const send = (body) => window.webkit.messageHandlers.notes.postMessage(body)
const paperURL = /^papertree:\/\/paper\/([\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12})$/i
export const paperID = (url) => paperURL.exec(url)?.[1]
const blocked = new Set([
  "InlineCode", "FencedCode", "CodeBlock", "InlineMath", "DisplayMath",
  "URL", "Link", "Image", "Autolink", "HTMLBlock", "HTMLTag",
])

export function mentionAt(state, pos) {
  if (state.readOnly || !state.selection.main.empty) return null
  const line = state.doc.lineAt(pos)
  const prefix = line.text.slice(0, pos - line.from)
  // Only start a mention at a word boundary. Never hijack email addresses.
  const match = /(?:^|[\s([{“‘"'])@([^@\n\[\]`]{0,160})$/u.exec(prefix)
  if (!match || /^\s/u.test(match[1])) return null
  const from = pos - match[1].length - 1
  for (let node = syntaxTree(state).resolveInner(from, 1); node; node = node.parent) {
    if (blocked.has(node.name)) return null
  }
  return { from, query: match[1] }
}

export async function paperCompletions(context) {
  const mention = mentionAt(context.state, context.pos)
  if (!mention) return null
  const papers = await send({ action: "papers", query: mention.query }).catch(() => [])
  if (context.aborted || !papers.length) return null
  return {
    from: mention.from,
    filter: false, // Keep PaperTree's ranking, including author and keyword matches.
    options: papers.map(({ title, detail, markdown }) => ({
      label: title || "Untitled", detail, apply: markdown,
    })),
  }
}

const completion = autocompletion({
  override: [paperCompletions],
  icons: false,
  activateOnTypingDelay: 85,
  interactionDelay: 0,
  tooltipClass: () => "pt-suggestions",
})

export function linkedPaper(state, pos, side) {
  let node = syntaxTree(state).resolveInner(pos, side)
  while (node && node.name !== "Link") node = node.parent
  const url = node?.getChild("URL")
  if (!url) return null
  const href = state.sliceDoc(url.from, url.to)
  const id = paperID(href)
  return id ? { id, href, from: node.from, to: node.to } : null
}

function previewCard(link, paper) {
  const dom = document.createElement("div")
  dom.className = "pt-paper-preview"
  const append = (tag, text, className) => {
    const el = document.createElement(tag)
    el.textContent = text
    if (className) el.className = className
    dom.append(el)
    return el
  }
  if (!paper) {
    append("span", "This paper is unavailable in the current library.")
    return { dom }
  }
  const publication = [paper.venue, paper.year].filter(Boolean).join(" · ")
  if (publication) append("div", publication, "pt-publication")
  append("strong", paper.title || "Untitled")
  if (paper.authors) append("div", paper.authors, "pt-authors")
  if (paper.abstract) append("p", paper.abstract)
  if (paper.tags.length) append("div", paper.tags.join("  ·  "), "pt-preview-tags")
  const buttons = append("div", "", "pt-preview-actions")
  const button = (label, message) => {
    const el = document.createElement("button")
    el.textContent = label
    el.onmousedown = (e) => e.preventDefault()
    el.onclick = () => send(message)
    buttons.append(el)
  }
  if (paper.pdf) button("Open PDF", { action: "paperPDF", id: link.id })
  button("Open Notes", { action: "open", url: link.href })
  return { dom }
}

const preview = hoverTooltip(async (view, pos, side) => {
  const link = linkedPaper(view.state, pos, side)
  if (!link) return null
  const paper = await send({ action: "paperPreview", id: link.id }).catch(() => null)
  return { pos: link.from, end: link.to, create: () => previewCard(link, paper) }
}, { hoverTime: 300, hideOnChange: true })

const flash = StateEffect.define()
export const paragraphFlash = StateField.define({
  create: () => Decoration.none,
  update(value, tr) {
    if (tr.docChanged) return Decoration.none
    for (const effect of tr.effects) {
      if (!effect.is(flash)) continue
      if (!effect.value) return Decoration.none
      const { first, last } = effect.value
      const ranges = []
      for (let n = first; n <= last; n++) {
        ranges.push(Decoration.line({ class: "pt-backlink" }).range(tr.state.doc.line(n).from))
      }
      return Decoration.set(ranges)
    }
    return value
  },
  provide: (field) => EditorView.decorations.from(field),
})

let clearFlash
export function revealParagraph(view, first, last) {
  const doc = view.state.doc
  if (first < 1 || first > last || last > doc.lines) return
  const anchor = doc.line(first).from
  view.focus()
  view.dispatch({
    selection: { anchor },
    effects: [flash.of({ first, last }), EditorView.scrollIntoView(anchor, { y: "center" })],
  })
  // A tab can regain focus before WebKit finishes restoring its scroll
  // position. Verify the actual visible bounds after the tab has laid out.
  const highlighted = view.state.field(paragraphFlash)
  setTimeout(() => {
    if (view.state.field(paragraphFlash) !== highlighted || view.state.selection.main.head !== anchor)
      return
    view.requestMeasure({
      read() {
        const scroller = view.scrollDOM
        const top = view.documentTop + view.lineBlockAt(anchor).top - scroller.getBoundingClientRect().top
        if (top >= 0 && top < scroller.clientHeight - view.defaultLineHeight) return null
        return scroller.scrollTop + top - scroller.clientHeight / 3
      },
      write(offset) {
        if (offset !== null) view.scrollDOM.scrollTop = offset
      },
    })
  }, 180)
  clearTimeout(clearFlash)
  clearFlash = setTimeout(() => view.dispatch({ effects: flash.of(null) }), 2200)
}

export const citations = [completion, preview, paragraphFlash]
