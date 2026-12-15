# Margin — annotation: highlight and handwrite

Status: approved and built, 2026-12-15 (see the lesson log in `AGENTS.md`); ink is kept in page points as shown.
Follows `2026-12-11-app-design.md`, where "Highlighting and pen" was listed under "Not in the first version".

## Why

The reader wants to mark up a paper the way they would on paper: highlight a passage, scribble in a margin, with the
Pencil or a finger, on the iPad and the Mac. Today the app only asks Claude about a selection.

## Goals

- Highlight text (snapped to the text, in a few colours).
- Handwrite and draw anywhere on a page, margins included, with real ink feel (pressure, palm rejection, erase, undo).
- Switch between Ask box, Highlight, Pen and Eraser by a tool strip and by Pencil gestures.
- The PDF file is never changed. Annotations live beside it, in the chats folder, and sync like questions do.

## Non-goals

- Writing annotations into the PDF, or exporting a PDF with them (still the later item in the first design).
- Extra blank space beside pages (a Cornell-style strip). Ink is clipped to the page area (decided with the reader).
- Typed notes, shapes, text recognition of handwriting, lasso select. Not asked for.

## Anti-goals

- Changing what a finger does today (scroll, select as in Preview), or what the Pencil does at launch (draws a
  question box, held-still selects text).
- Any new scroll jumps: the scroll fixes of 2026-12-15 (`holdY`, `lockAxis`, `keepAxes`) stay as they are.

## Decisions (the reader's)

- Tools: Ask box (default at launch), Highlight, Pen, Eraser. A small tool strip sets the Pencil's tool. The finger
  keeps scrolling and selecting in every tool.
- Pencil gestures also pick the tool. The reader has an Apple Pencil Pro.
- Approach A below.

## My calls (to check)

- Squeeze opens the tool picker; double-tap switches to the previous tool (Apple's own convention). Via
  `UIPencilInteraction` (iPad only; on the Mac the strip and the keyboard are the only ways).
- Highlight with a Pencil: a drag over text highlights what it covers, snapped to lines. Highlight with a finger:
  select text, then "Highlight" next to "Ask Claude" in the selection menu.
- Colours: yellow default plus a small fixed set; pen has the same set and two widths. No custom colours.
- Tapping a highlight opens a small menu (colour, delete). Eraser removes a whole pen stroke or a whole highlight.
- On the Mac, the mouse draws in Pen and Highlight (as it does for Box today).
- Two devices editing one paper: last change per page wins (as the library mirror does). A removed highlight is kept as
  a removal so it does not come back.

## Approaches considered

| Approach | Why, or why not |
|---|---|
| **A. PencilKit pen, own highlights (chosen)** | Pen: a `PKCanvasView` in each page's overlay, interactive only in Pen mode. Highlights: line rects from the text selection, stored as fractions of the page like `MarkRect` and drawn in `PageMarks`. Real ink for free, Apple's own pattern; highlights snap and survive zoom and turned pages. Risk: the canvas against PDFKit's scroll view and `BoxPan`. |
| B. All own strokes | One system, fits the touch code, mouse works; but pressure, smoothing, erasing, undo all hand-written and worse. |
| C. `PDFAnnotation` in memory | Native drawing, but annotations belong to page objects and could reach the file; we still need our own ink input. |

## How

- **Data.** `Annotations/<pdfID>.json` in the chats folder (and a local copy in Application Support, as chats are):
  per page `changedAt`, `ink` (a `PKDrawing`'s `dataRepresentation()` in page points as the page is unturned), and
  `highlights` (id, colour, line rects as `MarkRect` fractions as shown, changedAt). Removals kept as id + time.
- **Drawing.** `PageMarks` already makes one overlay per page and handles turn and zoom: the canvas goes in the same
  overlay, under the marks and question tabs; highlights are multiply-blended layers beneath the ink.
- **Tools.** A tool strip in the reader bar; the state lives in `ReaderController`. In Ask box the canvas is off and
  nothing changes. In Pen the canvas takes the Pencil (`drawingPolicy = .pencilOnly` on iPad, any input on Mac) and a
  finger passes through to scroll. Highlight and Eraser use the Pencil's touches through a recogniser like `BoxPan`.
- **Carrel.** Carrel compiles `app/Margin/*.swift`: build it after the change.

## Left to the builder

Tool strip look, exact colour set, file naming inside `Annotations/`, undo/redo buttons (PencilKit's own undo manager
via the three-finger gesture is enough at first).

## What only the iPad can confirm

XCUITest cannot make Pencil touches or squeezes. In the simulator we can check: tool switching, the canvas existing and
being off/on per tool, highlights from a text selection through the menu, saving and loading (including a relaunch),
zoom and turned pages, finger scrolling unaffected, sync between two folders. Only the iPad confirms: Pencil ink and
pressure, a Pencil drag highlighting, palm rejection, squeeze and double-tap, held-still-to-select still working,
and no scroll jumps with the canvas on.
