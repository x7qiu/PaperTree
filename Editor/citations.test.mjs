import test from "node:test"
import assert from "node:assert/strict"
import { EditorState } from "@codemirror/state"
import { CompletionContext } from "@codemirror/autocomplete"
import { language } from "./markdown.mjs"
import { live } from "./decorations.mjs"
import { prose } from "./spelling.mjs"
import { linkedPaper, mentionAt, paperCompletions, paragraphFlash, revealParagraph } from "./citations.mjs"

const id = "12345678-abcd-4def-a123-123456789abc"
const citation = `[Sample et al., 2025](papertree://paper/${id})`
function editor(doc, anchor = doc.length) {
  return EditorState.create({ doc, selection: { anchor }, extensions: [language, live, paragraphFlash] })
}

test("only offer paper suggestions in prose, including multiword queries", () => {
  for (const query of ["", "dns", "data path", "赵 2023", "tag:networks"]) {
    const doc = "See @" + query
    assert.deepEqual(mentionAt(editor(doc), doc.length), { from: 4, query })
  }
  for (const doc of ["mail@example.com", "https://site/@page", "x@host", "\\@literal", "@ ", "~~~js\n@code", "    @indented"]) {
    assert.equal(mentionAt(editor(doc), doc.length), null, doc)
  }
  for (const doc of ["`@code`", "$@math$", "[@label](https://example.com)", "[link](https://example.com/@slug)"]) {
    assert.equal(mentionAt(editor(doc), doc.indexOf("@") + 2), null, doc)
  }
})

test("completion uses the native ranking and replaces only the mention", async () => {
  const doc = "See @network stack."
  const pos = doc.length - 1
  const state = editor(doc, pos)
  globalThis.window = { webkit: { messageHandlers: { notes: { postMessage: async (request) => {
    assert.deepEqual(request, { action: "papers", query: "network stack" })
    return [{ title: "Packet processing", detail: "Sample · 2025", markdown: citation }]
  } } } } }
  try {
    const result = await paperCompletions(new CompletionContext(state, pos, false))
    assert.equal(result.filter, false)
    const changed = state.update({ changes: { from: result.from, to: pos, insert: result.options[0].apply } })
    assert.equal(changed.state.doc.toString(), "See " + citation + ".")
  } finally {
    delete globalThis.window
  }
})

test("internal links get a citation pill, external links and code do not", () => {
  const doc = citation + " and [web](https://example.com) and `" + citation + "`"
  const state = editor(doc)
  const labels = []
  state.field(live).between(0, doc.length, (from, to, d) => {
    if (d.spec.class === "pt-citation") labels.push(state.sliceDoc(from, to))
  })
  assert.deepEqual(labels, ["Sample et al., 2025"])
  assert.equal(linkedPaper(state, 4, -1).id, id)
  assert.equal(linkedPaper(state, doc.indexOf("web"), 1), null)
  assert.equal(linkedPaper(state, doc.lastIndexOf("Sample"), 1), null)
  const spellText = prose(state, 0, doc.length)
  assert.equal(spellText.length, doc.length)
  assert.ok(!spellText.includes("Sample") && spellText.includes("web"))
})

test("backlinks reveal only their paragraph and never edit Markdown", () => {
  const doc = "Heading\n\nA 🌲\nsecond line\n\nOther"
  let state = editor(doc)
  const view = { get state() { return state }, dispatch(spec) { state = state.update(spec).state }, focus() {}, requestMeasure() {} }
  revealParagraph(view, 3, 4)
  assert.equal(state.selection.main.head, state.doc.line(3).from)
  const marked = []
  state.field(paragraphFlash).between(0, doc.length, (from) => marked.push(state.doc.lineAt(from).number))
  assert.deepEqual(marked, [3, 4])
  assert.equal(state.doc.toString(), doc)
  state = state.update({ changes: { from: 0, insert: "x" } }).state
  assert.equal(state.field(paragraphFlash).size, 0)
})
