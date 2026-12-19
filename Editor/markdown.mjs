import { markdown } from "@codemirror/lang-markdown"
import { StreamLanguage } from "@codemirror/language"
import { GFM } from "@lezer/markdown"
import { javascriptLanguage, typescriptLanguage } from "@codemirror/lang-javascript"
import { pythonLanguage } from "@codemirror/lang-python"
import { cppLanguage } from "@codemirror/lang-cpp"
import { jsonLanguage } from "@codemirror/lang-json"
import { rustLanguage } from "@codemirror/lang-rust"
import { shell } from "@codemirror/legacy-modes/mode/shell"
import { swift } from "@codemirror/legacy-modes/mode/swift"
import { go } from "@codemirror/legacy-modes/mode/go"

const languages = new Map()
function register(language, ...names) {
  for (const name of names) languages.set(name, language)
}
register(javascriptLanguage, "javascript", "js")
register(typescriptLanguage, "typescript", "ts")
register(pythonLanguage, "python", "py")
register(cppLanguage, "c", "cpp", "c++")
register(jsonLanguage, "json")
register(rustLanguage, "rust", "rs")
register(StreamLanguage.define(shell), "bash", "sh", "zsh", "shell")
register(StreamLanguage.define(swift), "swift")
register(StreamLanguage.define(go), "go", "golang")

// Parse math before Markdown escapes/emphasis so LaTeX subscripts, braces
// and escaped delimiters remain part of the equation. Code is opaque.
const math = {
  defineNodes: ["InlineMath", "DisplayMath"],
  parseInline: [
    {
      name: "Math",
      before: "Escape",
      parse(cx, next, pos) {
        if (next !== 36 && next !== 92) return -1
        const pair = cx.slice(pos, pos + 2)
        const close =
          pair === "$$" ? "$$" : pair === "\\[" ? "\\]" : pair === "\\(" ? "\\)" : next === 36 ? "$" : null
        if (!close) return -1
        const display = close === "$$" || close === "\\]"
        const start = pos + close.length
        if (close === "$" && /\s/.test(cx.slice(start, start + 1))) return -1
        for (let i = start; i < cx.end; i++) {
          const c = cx.char(i)
          if (!display && (c === 10 || c === 96)) return -1
          if (c === close.charCodeAt(0) && cx.slice(i, i + close.length) === close) {
            if (
              i === start ||
              (close === "$" && (/\s/.test(cx.slice(i - 1, i)) || /\d/.test(cx.slice(i + 1, i + 2))))
            )
              return -1
            return cx.addElement(cx.elt(display ? "DisplayMath" : "InlineMath", pos, i + close.length))
          }
          if (c === 92) i++
        }
        return -1
      },
    },
  ],
}

// End the paragraph before a lone dash can turn it into a Setext heading.
// Let the normal list parser handle indentation, continuation and tasks.
const pendingBullet = {
  parseBlock: [
    {
      name: "PendingBullet",
      endLeaf(_cx, line) {
        return line.next === 45 && line.skipSpace(line.pos + 1) === line.text.length
      },
    },
  ],
}

export const language = markdown({
  extensions: [GFM, math, pendingBullet],
  completeHTMLTags: false,
  codeLanguages: (name) => languages.get(name.toLowerCase()) || null,
})

// Change only the selected Markdown. Keep selection around the original text
// so pressing the shortcut twice removes the surrounding markers.
export function format(state, kind) {
  const { from, to } = state.selection.main
  const selected = state.sliceDoc(from, to)
  if (kind === "link") {
    const label = selected || "link"
    const insert = "[" + label + "](https://)"
    const anchor = from + label.length + 3
    return { changes: { from, to, insert }, selection: { anchor, head: anchor + 8 } }
  }
  const mark = kind === "bold" ? "**" : "*"
  const n = mark.length
  // Redo and Select All may include the Markdown delimiters.
  if (
    selected.length > 2 * n &&
    selected.startsWith(mark) &&
    selected.endsWith(mark) &&
    (n === 2 || !selected.startsWith("**") || selected.startsWith("***"))
  ) {
    const insert = selected.slice(n, -n)
    return { changes: { from, to, insert }, selection: { anchor: from, head: from + insert.length } }
  }
  const before = state.sliceDoc(Math.max(0, from - 3), from)
  const after = state.sliceDoc(to, to + 3)
  const outside = before.endsWith(mark) && after.startsWith(mark)
  const remove = outside && (n === 2 || !before.endsWith("**") || before.endsWith("***"))
  const shift = remove ? -n : n
  return {
    changes: remove
      ? { from: from - n, to: to + n, insert: selected }
      : { from, to, insert: mark + selected + mark },
    selection: { anchor: from + shift, head: to + shift },
  }
}
