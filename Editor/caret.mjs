import { EditorSelection, EditorState } from "@codemirror/state"
import { ViewPlugin } from "@codemirror/view"

// Resolve the text under the pointer before moving the selection. In Live
// Editor, moving it may reveal Markdown and wrap the text onto a new line.
export function textPosition(view, event) {
  const line = event.target.closest(".cm-line")
  if (!line || event.target.closest(".pt-widget, [contenteditable=false]")) return null
  const doc = line.ownerDocument
  const x = event.clientX,
    y = event.clientY
  const range = doc.caretRangeFromPoint?.(x, y)
  if (
    range &&
    range.startContainer.nodeType === 3 &&
    line.contains(range.startContainer) &&
    !range.startContainer.parentElement.closest("[contenteditable=false], .pt-bullet")
  ) {
    // WebKit sometimes returns the end of a line for clicks in the leading
    // between wrapped rows. Only trust a caret actually near the pointer.
    const rect = range.getBoundingClientRect()
    if (rect.height && Math.abs(rect.left - x) <= rect.height && y >= rect.top && y <= rect.bottom) {
      return view.posAtDOM(range.startContainer, range.startOffset)
    }
  }
  // Project the click onto the closest row of rendered text, including the
  // whitespace just above or below letters. Do not cross paragraph boundaries.
  const content = doc.createRange()
  content.selectNodeContents(line)
  let closest,
    distance = Infinity
  for (const rect of content.getClientRects()) {
    if (!rect.width || !rect.height) continue
    const dx = Math.max(rect.left - x, 0, x - rect.right)
    const dy = Math.max(rect.top - y, 0, y - rect.bottom)
    const d = dx * dx + dy * dy
    if (d < distance) {
      closest = rect
      distance = d
    }
  }
  return view.posAtCoords({ x, y: closest ? (closest.top + closest.bottom) / 2 : y })
}

function plainClick(event) {
  return event.button === 0 && event.detail === 1 && !event.shiftKey && !event.altKey && !event.ctrlKey
}

function moved(start, event) {
  return Math.hypot(event.clientX - start.x, event.clientY - start.y) >= 4
}

// Leave any successful CodeMirror selection alone. If WebKit delivered down
// and up but no intervening moves, a drag can also get stuck at its anchor.
export function recoverSelection(start, event, state, end) {
  if (!plainClick(event) || state.doc !== start.doc || state.readOnly) return null
  const current = state.selection.main
  if (moved(start, event)) {
    if (
      !start.selection.empty ||
      !current.empty ||
      current.head !== start.pos ||
      end == null ||
      end === start.pos
    )
      return null
    return EditorSelection.single(start.pos, end)
  }
  if (!current.eq(start.selection) || (current.empty && current.head === start.pos)) return null
  return EditorSelection.single(start.pos)
}

export const caretRepair = ViewPlugin.fromClass(
  class {
    destroy() {
      cancelAnimationFrame(this.frame)
    }
  },
  {
    eventObservers: {
      mousedown(event, view) {
        this.start = null
        cancelAnimationFrame(this.frame)
        if (!plainClick(event) || view.composing || view.state.readOnly) return
        // macOS can deliver a background-window click with Command held.
        // Preserve Command-click on hyperlinks and multi-cursor gestures.
        if (
          event.metaKey &&
          (event.target.closest("[data-href],a") || view.state.facet(EditorState.allowMultipleSelections))
        )
          return
        const pos = textPosition(view, event)
        if (pos != null)
          this.start = {
            x: event.clientX,
            y: event.clientY,
            doc: view.state.doc,
            selection: view.state.selection.main,
            pos,
          }
      },
      mousemove(event) {
        if (this.start && event.buttons & 1 && moved(this.start, event)) this.start = null
      },
      mouseup(event, view) {
        const start = this.start
        this.start = null
        if (!start || view.composing) return
        const end = moved(start, event) ? textPosition(view, event) : null
        this.frame = requestAnimationFrame(() => {
          if (view.composing) return
          const selection = recoverSelection(start, event, view.state, end)
          if (selection) {
            view.dispatch({ selection, userEvent: "select.pointer" })
            view.focus()
          }
        })
      },
    },
  },
)
