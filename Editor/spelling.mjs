import { ViewPlugin, Decoration } from "@codemirror/view"
import { syntaxTree } from "@codemirror/language"
import { paperID } from "./citations.mjs"

const technical = new Set([
  "InlineCode",
  "FencedCode",
  "CodeBlock",
  "InlineMath",
  "DisplayMath",
  "URL",
  "Image",
])

// CodeMirror and NSSpellChecker both count UTF-16 units. Blank out technical
// spans without shifting the positions of words that follow them.
export function prose(state, from, to) {
  const text = state.sliceDoc(from, to)
  const result = []
  let offset = from
  syntaxTree(state).iterate({
    from,
    to,
    enter(node) {
      if (node.name === "Link") {
        const url = node.node.getChild("URL")
        if (!url || !paperID(state.sliceDoc(url.from, url.to))) return
      } else if (!technical.has(node.name)) return
      const start = Math.max(node.from, from)
      const end = Math.min(node.to, to)
      result.push(text.slice(offset - from, start - from), " ".repeat(end - start))
      offset = end
      return false
    },
  })
  result.push(text.slice(offset - from))
  return result.join("").replace(/https?:\/\/\S+/gi, (url) => " ".repeat(url.length))
}

const typo = Decoration.mark({ class: "pt-misspelling" })
const send = (body) => window.webkit.messageHandlers.notes.postMessage(body)

class Spelling {
  decorations = Decoration.none
  revision = 0
  constructor(view) {
    this.view = view
    this.schedule()
  }
  update(update) {
    if (update.docChanged) this.decorations = this.decorations.map(update.changes)
    if (
      update.docChanged ||
      update.viewportChanged ||
      syntaxTree(update.startState) !== syntaxTree(update.state)
    )
      this.schedule()
  }
  destroy() {
    clearTimeout(this.timer)
    this.revision++
  }
  schedule() {
    clearTimeout(this.timer)
    const revision = ++this.revision
    this.timer = setTimeout(async () => {
      const { state, viewport } = this.view
      if (this.view.composing) {
        this.schedule()
        return
      }
      const from = state.doc.lineAt(viewport.from).from
      const to = state.doc.lineAt(viewport.to).to
      const text = prose(state, from, to)
      const ranges = text.trim() ? await send({ action: "spell", text }).catch(() => []) : []
      if (revision !== this.revision || state.doc !== this.view.state.doc) return
      this.decorations = Decoration.set(
        ranges.map(([start, end]) => typo.range(from + start, from + end)),
        true,
      )
      this.view.dispatch({})
    }, 350)
  }
  // Send the word before WebKit opens its context menu. Keep the normal
  // copy/paste actions available alongside suggestions.
  context(event) {
    this.target = null
    const { view } = this
    if (view.state.readOnly || !event.target.closest(".pt-misspelling")) return
    const pos = view.posAtDOM(event.target.closest(".pt-misspelling"))
    this.decorations.between(pos, pos, (from, to) => {
      const { doc } = view.state
      const word = doc.sliceString(from, to)
      this.target = { from, to, doc, word }
      send({ action: "suggest", word })
    })
  }
  correct(word, replacement) {
    const { view, target } = this
    if (!target || view.state.doc !== target.doc || view.state.readOnly || word !== target.word) return
    if (replacement) {
      view.dispatch({
        changes: { from: target.from, to: target.to, insert: replacement },
        userEvent: "input.spelling",
      })
    } else {
      this.schedule()
    }
    view.focus()
  }
}

export const spellcheck = ViewPlugin.fromClass(Spelling, {
  decorations: (plugin) => plugin.decorations,
  eventHandlers: {
    contextmenu(event) {
      this.context(event)
      return false
    },
  },
})
