import test from "node:test"
import assert from "node:assert/strict"
import { EditorState, Compartment } from "@codemirror/state"
import { history, undo, redo } from "@codemirror/commands"
import { syntaxTree } from "@codemirror/language"
import { language, format } from "./markdown.mjs"
import { live } from "./decorations.mjs"

function decorations(state) {
  const result = []
  state.field(live).between(0, state.doc.length, (from, to, value) => {
    result.push({ from, to, widget: value.spec.widget?.type, style: value.spec.class })
  })
  return result
}
const start = (doc) => EditorState.create({ doc, extensions: [language, live] })

test("equations use the same delimiters as older PaperTree notes", () => {
  const md = String.raw`$x_i$ $$y$$ \(z\) \[w\]

$$
\sum_i a_i
$$`
  const state = start(md)
  assert.deepEqual(
    decorations(state).map((x) => x.widget),
    ["math", "display", "math", "display", "display"],
  )
  assert.equal(state.doc.toString(), md)
})

test("code, escaped dollars and prices do not produce math", () => {
  const state = start("Spend $5 and $10. `$plain$` \\$cash\\$\n\n```python\nprint('$x$')\n```")
  assert.ok(!decorations(state).some((x) => x.widget))
  assert.match(syntaxTree(state).toString(), /FencedCode/)
})

test("moving inside an equation reveals only its own source", () => {
  let state = start("first $x$ and $y$")
  assert.equal(decorations(state).filter((d) => d.widget === "math").length, 2)
  state = state.update({ selection: { anchor: 7 } }).state
  assert.equal(decorations(state).filter((d) => d.widget === "math").length, 1)
  assert.equal(state.doc.toString(), "first $x$ and $y$")
})

test("headings, links, tasks, lists and emphasis preserve the document", () => {
  const doc =
    "# Example\n\n- [ ] test **bold** *italics* ~~done~~\n\n> [related](papertree://paper/uuid)\n\n![image](Images/screen.png)\n\n![remote](https://example.com/pic.png)"
  const state = start(doc)
  const ranges = decorations(state)
  for (const name of ["h1", "bold", "italic", "strike", "quote", "link"])
    assert.ok(ranges.some((d) => d.style === "pt-" + name))
  assert.deepEqual(
    ranges.filter((d) => d.widget).map((d) => d.widget),
    ["check", "image"],
  )
  assert.equal(state.doc.toString(), doc)
})

test("formatting toggles on a Unicode selection and survives mode changes and undo", () => {
  const mode = new Compartment()
  const original = "观察 🌳"
  let state = EditorState.create({
    doc: original,
    selection: { anchor: 0, head: original.length },
    extensions: [language, history(), mode.of(live)],
  })
  const dispatch = (tr) => {
    state = tr.state
  }
  state = state.update(format(state, "bold")).state
  assert.equal(state.doc.toString(), "**观察 🌳**")
  state = state.update({ effects: mode.reconfigure([]) }).state
  assert.ok(undo({ state, dispatch }))
  assert.equal(state.doc.toString(), original)
  assert.ok(redo({ state, dispatch }))
  state = state.update({ effects: mode.reconfigure(live) }).state
  state = state.update(format(state, "bold")).state
  assert.equal(state.doc.toString(), original)
})

test("link shortcut selects the URL and does not swallow surrounding text", () => {
  let state = EditorState.create({ doc: "a link here", selection: { anchor: 2, head: 6 } })
  state = state.update(format(state, "link")).state
  assert.equal(state.doc.toString(), "a [link](https://) here")
  assert.equal(state.sliceDoc(state.selection.main.from, state.selection.main.to), "https://")
})
