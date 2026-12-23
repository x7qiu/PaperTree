import { Compartment, EditorState, Transaction } from "@codemirror/state"
import { EditorView, keymap, placeholder } from "@codemirror/view"
import { defaultKeymap, history, historyKeymap, undo, redo, indentWithTab } from "@codemirror/commands"
import { HighlightStyle, syntaxHighlighting } from "@codemirror/language"
import { tags } from "@lezer/highlight"
import { language, format } from "./markdown.mjs"
import { live } from "./decorations.mjs"
import { listTab } from "./lists.mjs"
import { caretRepair } from "./caret.mjs"
import { spellcheck } from "./spelling.mjs"
import { citations, revealParagraph } from "./citations.mjs"

const send = (body) => window.webkit.messageHandlers.notes.postMessage(body)
const style = HighlightStyle.define([
  { tag: [tags.keyword, tags.modifier, tags.controlKeyword, tags.bool], class: "token-keyword" },
  { tag: [tags.string, tags.regexp], class: "token-string" },
  { tag: [tags.number, tags.typeName, tags.className], class: "token-type" },
  { tag: [tags.comment, tags.processingInstruction], class: "token-comment" },
  { tag: [tags.function(tags.variableName), tags.propertyName], class: "token-function" },
  { tag: [tags.processingInstruction, tags.meta], class: "token-meta" },
])
const mode = new Compartment(),
  spelling = new Compartment(),
  editing = new Compartment()
const presentation = (source) =>
  source
    ? EditorView.editorAttributes.of({ class: "source" })
    : [live, keymap.of([listTab]), EditorView.editorAttributes.of({ class: "live" })]
const permission = (enabled) => [EditorState.readOnly.of(!enabled), EditorView.editable.of(enabled)]

let view, generation
function command(action, text = "") {
  if (!view || view.state.readOnly) return false
  if (action === "undo" || action === "redo") {
    ;(action === "undo" ? undo : redo)(view)
  } else {
    if (action === "block") {
      const { from, to } = view.state.selection.main
      if (from && view.state.doc.lineAt(from).from !== from) text = "\n\n" + text
      if (to < view.state.doc.length && view.state.doc.lineAt(to).to !== to && !text.endsWith("\n"))
        text += "\n"
    }
    const edit =
      action === "insert" || action === "block"
        ? view.state.replaceSelection(text)
        : format(view.state, action)
    view.dispatch({ ...edit, scrollIntoView: true, userEvent: "input" })
  }
  view.focus()
  return true
}

const handlers = EditorView.domEventHandlers({
  mousedown(event) {
    const link = event.target.closest("[data-href]")
    if (!link || !event.metaKey) return false
    event.preventDefault()
    send({ action: "open", url: link.dataset.href })
    return true
  },
  paste(event, editor) {
    if (editor.state.readOnly) return false
    const image = Array.from(event.clipboardData?.files || []).find((file) =>
      file.type.startsWith("image/"),
    )
    if (!image) return false
    event.preventDefault()
    const reader = new FileReader(),
      version = generation
    reader.onload = async () => {
      const text = await send({ action: "paste", data: reader.result.split(",")[1], generation: version })
      if (version === generation && text) command("insert", text)
    }
    reader.readAsDataURL(image)
    return true
  },
  blur() {
    send({ action: "flush" })
  },
})

function load({ text, source, enabled, version, checkSpelling }) {
  generation = version
  const state = EditorState.create({
    doc: text,
    extensions: [
      language,
      history(),
      EditorView.lineWrapping,
      syntaxHighlighting(style),
      EditorView.contentAttributes.of({
        "aria-label": "Paper notes",
        spellcheck: "false",
        autocorrect: "off",
        autocapitalize: "off",
      }),
      mode.of(presentation(source)),
      spelling.of(checkSpelling ? spellcheck : []),
      editing.of(permission(enabled)),
      placeholder("Write a note…"),
      caretRepair,
      handlers,
      citations,
      keymap.of([
        { key: "Mod-b", run: () => command("bold") },
        { key: "Mod-i", run: () => command("italic") },
        { key: "Mod-k", run: () => command("link") },
        ...historyKeymap,
        ...defaultKeymap,
        indentWithTab,
      ]),
      EditorView.updateListener.of((update) => {
        if (update.docChanged)
          send({ action: "edit", text: update.state.doc.toString(), generation: version })
      }),
    ],
  })
  if (view) view.setState(state)
  else view = new EditorView({ state, parent: document.querySelector("main") })
  if (enabled) view.focus()
}

function configure({ source, enabled, checkSpelling }) {
  view.dispatch({
    effects: [
      mode.reconfigure(presentation(source)),
      editing.reconfigure(permission(enabled)),
      spelling.reconfigure(checkSpelling ? spellcheck : []),
    ],
    annotations: Transaction.addToHistory.of(false),
    scrollIntoView: true,
  })
  if (enabled) view.focus()
}
function correct(word, replacement) {
  view?.plugin(spellcheck)?.correct(word, replacement)
}
function setFontSize(size) {
  document.documentElement.style.setProperty("--note-size", size + "px")
  view?.requestMeasure()
}
function reveal(first, last) {
  if (view) revealParagraph(view, first, last)
}
window.paperTree = { load, configure, command, correct, setFontSize, reveal }
