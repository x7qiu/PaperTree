import { StateField } from "@codemirror/state"
import { Decoration, EditorView, WidgetType } from "@codemirror/view"
import { syntaxTree } from "@codemirror/language"
import { paperID } from "./citations.mjs"

let tableRenderer
function renderTable(text) {
  if (!tableRenderer) {
    tableRenderer = window.markdownit({ html: false, linkify: false })
    tableRenderer.renderer.rules.image = () => ""
    tableRenderer.validateLink = (url) => /^(https?:\/\/|papertree:\/\/paper\/)/i.test(url)
  }
  return tableRenderer.render(text)
}

class PreviewWidget extends WidgetType {
  constructor(type, value, label = "", length = 0) {
    super()
    Object.assign(this, { type, value, label, length })
  }
  eq(other) {
    return (
      this.type === other.type &&
      this.value === other.value &&
      this.label === other.label &&
      this.length === other.length
    )
  }
  toDOM(view) {
    const el = document.createElement("span")
    el.className = "pt-widget pt-" + this.type
    if (this.type === "check") {
      const box = document.createElement("input")
      box.type = "checkbox"
      box.checked = this.value !== "[ ]"
      box.setAttribute("aria-label", "Complete task")
      box.onmousedown = (event) => event.preventDefault()
      box.onchange = () => {
        const from = view.posAtDOM(el) + 1
        if (view.state.readOnly) {
          box.checked = !box.checked
          return
        }
        view.dispatch({
          changes: { from, to: from + 1, insert: box.checked ? "x" : " " },
          userEvent: "input",
        })
        view.focus()
      }
      el.append(box)
      return el
    }
    if (this.type === "image") {
      const img = document.createElement("img")
      img.alt = this.label || "Image"
      el.textContent = img.alt
      window.webkit.messageHandlers.notes
        .postMessage({ action: "image", path: this.value })
        .then((src) => {
          if (!el.isConnected) return
          if (!src) {
            el.textContent = "Image unavailable"
            return
          }
          img.onload = () => {
            if (!el.isConnected) return
            view.requestMeasure()
            const caret = view.state.selection.main
            if (caret.empty && caret.head === view.posAtDOM(el) + this.length) {
              el.scrollIntoView({ block: "nearest" })
            }
          }
          img.src = src
          el.replaceChildren(img)
        })
        .catch(() => {
          el.textContent = "Image unavailable"
        })
    } else if (this.type === "table") {
      el.innerHTML = renderTable(this.value)
    } else {
      const displayMode = this.type === "display"
      const size = this.value.startsWith("$") && !displayMode ? 1 : 2
      try {
        window.katex.render(this.value.slice(size, -size), el, {
          displayMode,
          throwOnError: false,
          trust: false,
          maxExpand: 500,
          maxSize: 12,
        })
      } catch {
        el.textContent = this.value
      }
    }
    el.title = "Click to edit Markdown"
    el.onmousedown = (event) => {
      if (event.button !== 0 || event.target.closest("a")) return
      event.preventDefault()
      view.dispatch({ selection: { anchor: view.posAtDOM(el) + 1 }, scrollIntoView: true })
      view.focus()
    }
    return el
  }
}

const inline = { Emphasis: "italic", StrongEmphasis: "bold", Strikethrough: "strike", InlineCode: "inline" }
// The parser knows which item owns each paragraph, regardless of whether
// the original indentation used tabs or spaces.
function listLayout(marker, task) {
  let depth = 0
  for (let parent = marker.parent?.parent; parent; parent = parent.parent) {
    if (parent.name === "ListItem") depth++
  }
  const length = marker.to - marker.from
  const width = task ? 1.6 : length === 1 ? 1 : Math.max(2, length * 0.65 + 0.3)
  return {
    class: depth ? "pt-list pt-nested" : "pt-list",
    style: `--list-depth: ${depth}; --marker-width: ${width}em`,
  }
}

function build(state) {
  const doc = state.doc,
    cursor = state.selection.main
  const ranges = []
  const inside = (a, b) =>
    cursor.empty ? cursor.head > a && cursor.head < b : cursor.from < b && cursor.to > a
  const onLine = (line) => cursor.from <= line.to && cursor.to >= line.from
  const mark = (from, to, name, attributes) => {
    if (to > from) ranges.push(Decoration.mark({ class: "pt-" + name, attributes }).range(from, to))
  }
  const replace = (from, to, widget) => {
    if (to > from) ranges.push(Decoration.replace({ widget }).range(from, to))
  }
  const styleLine = (line, name) => ranges.push(Decoration.line({ class: "pt-" + name }).range(line.from))
  const value = (n) => doc.sliceString(n.from, n.to)
  syntaxTree(state).iterate({
    enter(ref) {
      const { name, from, to } = ref
      const editing = inside(from, to)
      if (name.startsWith("ATXHeading") || name.startsWith("SetextHeading")) {
        const line = doc.lineAt(from)
        styleLine(line, "h" + name.at(-1))
        const header = ref.node.firstChild
        if (
          header?.name === "HeaderMark" &&
          (!onLine(line) || (cursor.empty && cursor.head === from)) &&
          header.from === from
        ) {
          replace(from, Math.min(header.to + 1, line.to))
        }
      } else if (Object.hasOwn(inline, name)) {
        mark(from, to, inline[name])
        if (!editing) {
          const { firstChild: a, lastChild: b } = ref.node
          if (a && b && a !== b) {
            replace(a.from, a.to)
            replace(b.from, b.to)
          }
        }
        if (name === "InlineCode") return false
      } else if (name === "QuoteMark") {
        const line = doc.lineAt(from)
        styleLine(line, "quote")
        if (!onLine(line)) replace(from, to)
      } else if (name === "ListMark") {
        const line = doc.lineAt(from)
        const marker = ref.node
        const checkbox = marker.nextSibling?.getChild("TaskMarker")
        const task = checkbox && checkbox.to <= line.to ? checkbox : null
        // Reserve the same space for the marker on every visual row. The
        // first row uses its left margin to display the editable prefix.
        if (/^[ \t]*$/.test(doc.sliceString(line.from, from))) {
          const attributes = listLayout(marker, task)
          const markerEnd = task?.to ?? to
          const gap = /^[ \t]*/.exec(doc.sliceString(markerEnd, line.to))[0]
          ranges.push(Decoration.line({ attributes }).range(line.from))
          mark(line.from, markerEnd + gap.length, "list-prefix")

          // Explicit line breaks and subsequent paragraphs have a separate
          // CodeMirror line. Only indent prose owned by this item, never its
          // nested lists or code blocks.
          for (let part = marker.nextSibling; part; part = part.nextSibling) {
            if (part.name !== "Paragraph" && part.name !== "Task") continue
            const first = Math.max(line.number + 1, doc.lineAt(part.from).number)
            const last = doc.lineAt(part.to).number
            for (let i = first; i <= last; i++) {
              const next = doc.line(i)
              ranges.push(Decoration.line({ attributes }).range(next.from))
              mark(next.from, next.from + /^[ \t]*/.exec(next.text)[0].length, "list-prefix")
            }
          }
        }
        if (!inside(from, to + 1) && task) replace(from, to)
        else if (!inside(from, to + 1) && to - from === 1) mark(from, to, "bullet")
        else mark(from, to, "marker")
      } else if (name === "TaskMarker" && !editing) {
        replace(from, to, new PreviewWidget("check", value(ref)))
        if (value(ref) !== "[ ]") mark(to, doc.lineAt(to).to, "done")
      } else if (name === "Link" || name === "Image") {
        const url = ref.node.getChild("URL")
        if (!url) return false
        const destination = value(url)
        const start = from + (name === "Image" ? 2 : 1)
        const labelEnd = doc.sliceString(start, url.from).lastIndexOf("]") + start
        if (labelEnd < start) return false
        if (name === "Image" && !editing && /^Images\/[^/\\]+\.png$/i.test(destination)) {
          replace(
            from,
            to,
            new PreviewWidget("image", destination, doc.sliceString(start, labelEnd), to - from),
          )
        } else if (name === "Link" && /^(https?:\/\/|papertree:\/\/paper\/)/i.test(destination)) {
          if (paperID(destination) && !editing) {
            mark(start, labelEnd, "citation", { "data-href": destination })
          } else {
            mark(start, labelEnd, "link", { "data-href": destination, title: "⌘-click to open" })
          }
          if (!editing) {
            replace(from, start)
            replace(labelEnd, to)
          }
        }
        return false
      } else if (name === "InlineMath" || name === "DisplayMath" || name === "Table") {
        if (editing) mark(from, to, "formula-source")
        else {
          const type = name === "Table" ? "table" : name === "DisplayMath" ? "display" : "math"
          replace(from, to, new PreviewWidget(type, value(ref)))
        }
        return false
      } else if (name === "FencedCode" || name === "CodeBlock") {
        const first = doc.lineAt(from),
          last = doc.lineAt(to)
        for (let i = first.number; i <= last.number; i++) styleLine(doc.line(i), "code")
        if (name === "FencedCode" && !editing) {
          for (const fence of ref.node.getChildren("CodeMark")) {
            if (!onLine(doc.lineAt(fence.from))) replace(fence.from, fence.to)
          }
        }
        return false
      } else if (name === "HorizontalRule" && !onLine(doc.lineAt(from))) {
        styleLine(doc.lineAt(from), "rule")
        replace(from, to)
      }
    },
  })
  return Decoration.set(ranges, true)
}

// Direct decorations can replace multi-line equations and tables. Switching
// modes removes this field without replacing the document or the undo stack.
export const live = StateField.define({
  create: build,
  update(previous, tr) {
    if (!tr.docChanged && !tr.selection && syntaxTree(tr.state) === syntaxTree(tr.startState))
      return previous
    return build(tr.state)
  },
  provide: (field) => EditorView.decorations.from(field),
})
