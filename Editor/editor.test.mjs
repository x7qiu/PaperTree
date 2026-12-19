import test from "node:test"
import assert from "node:assert/strict"
import { EditorState, Compartment } from "@codemirror/state"
import { history, undo, redo } from "@codemirror/commands"
import { syntaxTree } from "@codemirror/language"
import { language, format } from "./markdown.mjs"
import { live } from "./decorations.mjs"
import { listTab } from "./lists.mjs"
import { prose } from "./spelling.mjs"
import { recoverSelection, textPosition } from "./caret.mjs"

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

test("starting a bullet after prose never restyles the preceding sentence", () => {
  const intro = "### Service Discovery\nA plain sentence.\n"
  let state = start(intro)
  for (const char of "- First item") {
    const from = state.doc.length
    state = state.update({ changes: { from, insert: char }, selection: { anchor: from + 1 } }).state
    assert.match(syntaxTree(state).toString(), /Paragraph,BulletList/)
    assert.deepEqual(
      decorations(state)
        .filter((d) => d.style?.startsWith("pt-h"))
        .map((d) => d.style),
      ["pt-h3"],
    )
  }
  assert.equal(state.doc.toString(), intro + "- First item")
  for (const dash of ["-", "  - ", "-\t", "-\n- next"]) {
    assert.match(syntaxTree(start(intro + dash)).toString(), /Paragraph,BulletList/)
  }
})

test("longer heading underlines, rules and fenced code keep their Markdown meaning", () => {
  assert.match(syntaxTree(start("Title\n---")).toString(), /SetextHeading2/)
  assert.match(syntaxTree(start("Title\n===")).toString(), /SetextHeading1/)
  assert.match(syntaxTree(start("Text\n\n---")).toString(), /HorizontalRule/)
  assert.doesNotMatch(syntaxTree(start("```\nText\n-\n```")).toString(), /BulletList/)
})

test("spelling excludes technical spans while keeping the prose and link labels", () => {
  const doc = "Check `identifier` and $x_i$ in [this paper](https://example.com).\n\n```js\nlet x\n```"
  const state = start(doc)
  const words = prose(state, 0, state.doc.length)
  assert.equal(words.length, doc.length)
  assert.ok(words.includes("this paper") && words.includes("Check"))
  assert.doesNotMatch(words, /identifier|x_i|example|let x/)
})

test("spelling keeps UTF-16 offsets in a viewport that starts inside a code block", () => {
  const doc = "```js\nconst test = 1\n```\n中文 🌳 See https://example.org for mispeling"
  const state = start(doc)
  const offset = doc.indexOf("const")
  const text = prose(state, offset, doc.length)
  assert.equal(offset + text.indexOf("mispeling"), doc.indexOf("mispeling"))
  assert.doesNotMatch(text, /const|example/)
})

test("a missed text click recovers the insertion point in a sentence", () => {
  const doc = "Text before **the middle** and after."
  const pos = doc.indexOf("middle")
  const event = { button: 0, detail: 1, clientX: 81, clientY: 30 }
  for (const extensions of [[language, live], [language]]) {
    const state = EditorState.create({ doc, extensions })
    const down = { doc: state.doc, selection: state.selection.main, pos, x: 80, y: 30 }
    const selection = recoverSelection(down, event, state)
    const clicked = state.update({ selection, userEvent: "select.pointer" }).state
    assert.equal(clicked.selection.main.head, pos)
    const typed = clicked.update(clicked.replaceSelection("very ")).state
    assert.equal(typed.doc.toString(), "Text before **the very middle** and after.")
    assert.equal(recoverSelection(down, event, clicked), null)
    assert.equal(recoverSelection(down, event, typed), null)
  }
})

test("cursor recovery preserves text selections, modifiers, double clicks and widgets", () => {
  const state = start("a sentence with an inline link")
  const down = { doc: state.doc, selection: state.selection.main, pos: 3, x: 8, y: 2 }
  const event = { button: 0, detail: 1, clientX: 8, clientY: 2 }
  for (const change of [
    { detail: 2 },
    { button: 2 },
    { shiftKey: true },
    { ctrlKey: true },
    { altKey: true },
  ]) {
    assert.equal(recoverSelection(down, { ...event, ...change }, state), null)
  }
  const selected = state.update({ selection: { anchor: 3, head: 7 } }).state
  assert.equal(recoverSelection(down, event, selected), null)
  const drag = { ...event, clientX: 70 }
  assert.equal(recoverSelection(down, drag, selected, 12), null)
  const stuck = state.update({ selection: { anchor: 3 } }).state
  const fixed = recoverSelection(down, drag, stuck, 12)
  assert.equal(fixed.main.anchor, 3)
  assert.equal(fixed.main.head, 12)
  assert.equal(textPosition(null, { target: { closest: () => ({}) } }), null)
})

test("clicks between wrapped rows use the nearest rendered text", () => {
  const node = { nodeType: 3, parentElement: { closest: () => null } }
  const line = {
    contains: () => true,
    ownerDocument: {
      caretRangeFromPoint: () => ({
        startContainer: node,
        startOffset: 12,
        getBoundingClientRect: () => ({ left: 98, top: 28, bottom: 47, height: 19 }),
      }),
      createRange: () => ({
        selectNodeContents() {},
        getClientRects: () => [
          { left: 10, right: 330, top: 0, bottom: 18, height: 18, width: 320 },
          { left: 10, right: 98, top: 28, bottom: 47, height: 19, width: 88 },
        ],
      }),
    },
  }
  const target = { closest: (selector) => (selector === ".cm-line" ? line : null) }
  const view = { posAtCoords: ({ y }) => y, posAtDOM: (_, offset) => offset }
  assert.equal(textPosition(view, { clientX: 100, clientY: 20, target }), 9)
  assert.equal(textPosition(view, { clientX: 99, clientY: 33, target }), 12)
})

function listLines(state) {
  const lines = []
  state.field(live).between(0, state.doc.length, (from, to, value) => {
    const attrs = value.spec.attributes
    if (attrs?.class?.includes("pt-list")) {
      lines.push([state.doc.lineAt(from).number, Number(attrs.style.match(/--list-depth: (\d+)/)[1])])
    }
  })
  return lines
}

test("live list indentation follows the Markdown nesting level for spaces and tabs", () => {
  for (const indent of ["  ", "    ", "\t"]) {
    const doc = [
      "- First",
      indent + "- Child",
      indent.repeat(2) + "- Grandchild",
      indent + "- Sibling",
      "- Last",
    ].join("\n")
    const state = start(doc)
    assert.deepEqual(listLines(state), [
      [1, 0],
      [2, 1],
      [3, 2],
      [4, 1],
      [5, 0],
    ])
    const moved = state.update({ selection: { anchor: doc.indexOf("Grandchild") + 3 } }).state
    assert.deepEqual(listLines(moved), listLines(state))
    assert.equal(moved.doc.toString(), doc)
  }
})

test("the hanging prefix ends at the first word for bullets, tasks and numbered items", () => {
  const doc = "- Parent\n  + **Child**\n  + [ ] Unchecked\n  + [x] Checked\n\n12. Numbered\n    * Nested"
  const state = start(doc)
  const prefixes = decorations(state)
    .filter((d) => d.style === "pt-list-prefix")
    .map((d) => state.sliceDoc(d.from, d.to))
  assert.deepEqual(prefixes, ["- ", "  + ", "  + [ ] ", "  + [x] ", "12. ", "    * "])
  assert.equal(decorations(state).filter((d) => d.widget === "check").length, 2)
  assert.deepEqual(listLines(state), [
    [1, 0],
    [2, 1],
    [3, 1],
    [4, 1],
    [6, 0],
    [7, 1],
  ])
})

test("manual continuations use the owning item’s text column and skip code", () => {
  const state = start(
    "- Parent\n  - Child  \n    Continued\n\n    Second paragraph\n\n    ```\n    - code\n    ```\n- Last",
  )
  assert.deepEqual(listLines(state), [
    [1, 0],
    [2, 1],
    [3, 1],
    [5, 1],
    [10, 0],
  ])
})

test("indentation responds to edits and disappears in Source without changing text", () => {
  const mode = new Compartment()
  let state = EditorState.create({ doc: "- One\n- Two", extensions: [language, mode.of(live)] })
  state = state.update({ changes: { from: 6, insert: "  " } }).state
  assert.deepEqual(listLines(state), [
    [1, 0],
    [2, 1],
  ])
  state = state.update({ effects: mode.reconfigure([]) }).state
  assert.equal(state.field(live, false), undefined)
  assert.equal(state.doc.toString(), "- One\n  - Two")
})

function listEditor(doc, anchor, head = anchor) {
  return {
    state: EditorState.create({
      doc,
      selection: { anchor, head },
      extensions: [language, live, history()],
    }),
    dispatch(tr) {
      this.state = tr.state
    },
    key(command) {
      return command({ state: this.state, dispatch: (tr) => this.dispatch(tr) })
    },
  }
}

test("Tab on a newly created bullet nests it and keeps the caret ready for typing", () => {
  const doc = "- Parent\n- "
  const editor = listEditor(doc, doc.length)
  assert.ok(editor.key(listTab.run))
  assert.equal(editor.state.doc.toString(), "- Parent\n  - ")
  assert.equal(editor.state.selection.main.head, editor.state.doc.length)
  editor.key(listTab.shift)
  assert.equal(editor.state.doc.toString(), doc)
  assert.equal(editor.state.selection.main.head, doc.length)
})

test("Tab inside a list item moves the entire branch in one undoable edit", () => {
  const doc = "- One\n- Two\n  continued line\n  - [x] Child\n- Next"
  const editor = listEditor(doc, doc.indexOf("Two") + 1)
  editor.key(listTab.run)
  assert.equal(editor.state.doc.toString(), "- One\n  - Two\n    continued line\n    - [x] Child\n- Next")
  assert.equal(editor.state.selection.main.head, doc.indexOf("Two") + 3)
  assert.ok(editor.key(undo))
  assert.equal(editor.state.doc.toString(), doc)
  assert.ok(editor.key(redo))
  editor.key(listTab.shift)
  assert.equal(editor.state.doc.toString(), doc)
})

test("a selected group moves once and stops at the next line boundary", () => {
  const doc = "- One\n- Two\n  - Child\n- Three\n- Four"
  for (const backwards of [true, false]) {
    const first = doc.indexOf("- Two"),
      next = doc.indexOf("- Four")
    const editor = listEditor(doc, backwards ? next : first, backwards ? first : next)
    editor.key(listTab.run)
    assert.equal(editor.state.doc.toString(), "- One\n  - Two\n    - Child\n  - Three\n- Four")
    assert.equal(editor.state.selection.main.head < editor.state.selection.main.anchor, backwards)
    editor.key(listTab.shift)
    assert.equal(editor.state.doc.toString(), doc)
  }
})

test("list shortcuts handle numbered parents, existing child indentation, and checklists", () => {
  for (const [parent, child, indent] of [
    ["12. Parent", "13. Child", "    "],
    ["- [x] Parent", "- [ ] Child", "  "],
    ["- Parent\n\t- First", "- Child", "\t"],
    ["- Parent\n    - First", "- Child", "    "],
    ["- Parent", "+ Child", "  "],
  ]) {
    const doc = parent + "\n" + child
    const editor = listEditor(doc, doc.length)
    editor.key(listTab.run)
    assert.equal(editor.state.doc.toString(), parent + "\n" + indent + child)
    editor.key(listTab.shift)
    assert.equal(editor.state.doc.toString(), doc)
  }
})

test("list boundaries stay put and plain text and fenced code use normal indentation", () => {
  const doc = "- First\n- Second"
  const editor = listEditor(doc, 2)
  assert.ok(editor.key(listTab.run))
  assert.ok(editor.key(listTab.shift))
  assert.equal(editor.state.doc.toString(), doc)
  for (const sample of ["normal text", "- List\n\n  ```\n  - code\n  ```"]) {
    const plain = listEditor(sample, sample.indexOf("e"))
    assert.equal(plain.key(listTab.run), false)
    assert.equal(plain.key(listTab.shift), false)
    assert.equal(plain.state.doc.toString(), sample)
  }
})
