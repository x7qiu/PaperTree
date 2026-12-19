import { countColumn } from "@codemirror/state"
import { ensureSyntaxTree } from "@codemirror/language"
import { isolateHistory } from "@codemirror/commands"

function itemAt(tree, line) {
  const pos = line.from + line.text.search(/\S/)
  if (pos < line.from) return null
  for (let node = tree.resolve(pos, 1); node; node = node.parent) {
    if (node.name === "FencedCode" || node.name === "CodeBlock") return null
    if (node.name === "ListItem") return node
  }
  return null
}

function markerIndent(doc, item) {
  const marker = item.getChild("ListMark")
  if (!marker) return null
  const prefix = doc.sliceString(doc.lineAt(marker.from).from, marker.from)
  return /^[ \t]*$/.test(prefix) ? prefix : null
}

// Match an existing child list, or indent to the parent's content column.
// Thus "12. " needs four columns and "- [ ] " only needs two.
function childIndent(doc, parent) {
  const indent = markerIndent(doc, parent)
  if (indent == null) return null
  const child = parent.lastChild?.getChild("ListItem")
  if (child) return markerIndent(doc, child)
  const marker = parent.getChild("ListMark")
  const space = /^[ \t]{1,4}/.exec(doc.sliceString(marker.to, doc.lineAt(marker.to).to))
  return indent + " ".repeat(marker.to - marker.from) + (space?.[0] || " ")
}

function shiftItems({ state, dispatch }, outdent) {
  const { doc, selection } = state
  if (state.readOnly || selection.ranges.length !== 1) return false
  const { from, to, empty } = selection.main
  const last = doc.lineAt(empty ? to : to - 1)
  const tree = ensureSyntaxTree(state, last.to, 30)
  if (!tree) return false
  const first = itemAt(tree, doc.lineAt(from))
  if (!first || markerIndent(doc, first) == null) return false

  // Extend through each selected item's children and continuation lines once.
  let end = first
  while (end.nextSibling?.name === "ListItem" && end.nextSibling.from <= last.to) {
    end = end.nextSibling
  }
  if (doc.lineAt(end.to).number < last.number) return false

  const parent = first.parent.parent
  const previous = first.prevSibling ?? first.parent.prevSibling?.lastChild
  if (outdent ? parent.name !== "ListItem" : previous?.name !== "ListItem") return true
  const target = outdent ? markerIndent(doc, parent) : childIndent(doc, previous)
  if (target == null) return true

  const changes = []
  for (let item = first; item; item = item.nextSibling) {
    const indent = markerIndent(doc, item)
    if (indent == null) return true
    const delta = countColumn(target, state.tabSize) - countColumn(indent, state.tabSize)
    const lastLine = doc.lineAt(item.to).number
    for (let n = doc.lineAt(item.from).number; n <= lastLine; n++) {
      const line = doc.line(n)
      if (!line.text.trim()) continue
      const before = /^[ \t]*/.exec(line.text)[0]
      const width = Math.max(0, countColumn(before, state.tabSize) + delta)
      const shifted = target + before.slice(indent.length)
      const insert = countColumn(shifted, state.tabSize) === width ? shifted : " ".repeat(width)
      changes.push({ from: line.from, to: line.from + before.length, insert })
    }
    if (item.from === end.from) break
  }
  const edit = state.changes(changes)
  dispatch(
    state.update({
      changes: edit,
      selection: selection.map(edit, 1),
      scrollIntoView: true,
      annotations: isolateHistory.of("full"),
      userEvent: outdent ? "delete.dedent" : "input.indent",
    }),
  )
  return true
}

export const listTab = {
  key: "Tab",
  run: (view) => shiftItems(view, false),
  shift: (view) => shiftItems(view, true),
}
