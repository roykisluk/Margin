# Margin annotation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Highlight text and handwrite on a PDF's pages with the Pencil, chosen by a tool strip and Pencil gestures, stored beside the PDF and synced like questions.

**Architecture:** A pure `Annotations` store in MarginCore (JSON per highlight, one JSON per inked page, last-change-wins merge between the app's folder and the shared folder, tombstones for removals), modelled on `ChatStore`. In the app, `PageMarks`'s per-page overlay gains highlight layers and a `PKCanvasView`, both in the same "page as shown" space the question marks use. `ReaderController` owns the current `Tool`.

**Tech Stack:** Swift, UIKit, PDFKit, PencilKit, `UIPencilInteraction`; XCTest / XCUITest; MarginCore Swift package.

**Spec:** `docs/plans/2026-12-15-annotation-design.md` (and `2026-12-11-app-design.md`).

## Global Constraints

- The PDF file is never changed; annotations are never written into it.
- Public repository: nothing personal in files or commit messages; no base64 in git (runtime JSON `Data` is fine, a fixture file in git is not).
- A finger scrolls and selects in every tool; the Pencil at launch draws a question box; a Pencil held still still selects text (Ask tool).
- Do not touch `showPages`, `holdY`, `lockAxis`, `keepAxes`.
- Ink is clipped to the page area. Colours: a fixed set (yellow default, green, pink, blue); pen widths: two.
- Test commands (Xcode, not the Command Line Tools):
  - Core: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app/Core`
  - UI: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer timeout 900 xcodebuild -project app/Margin.xcodeproj -scheme Margin -destination "id=<iPad simulator id>" -derivedDataPath app/build.noindex test -only-testing:MarginUITests/<Class>` (after adding a Swift file run `xcodegen -s app/project.yml`; build outside Downloads if actool says "Operation not permitted").
- Commit to `main`, push with `git sync`, after each task whose tests pass. Commit messages end with the Co-Authored-By line given in the session.

## Review Focus

- A turned page (demo page 2): a highlight and ink stay upright and on the right text.
- A selection that spans two pages or two columns: one highlight per page, none lost.
- Erasing all the ink on a page must reach the other device (an empty drawing is saved, not a deleted file).
- A highlight deleted on one device must not come back from the other's older copy.
- A finger drag with Pen or Highlight on scrolls the page and leaves no ink or highlight; the Mac mouse draws only in Pen and Highlight.

---

### Task 0: Start from the landed scroll fix

**Files:** none.

- [ ] **Step 1:** `git pull --rebase --autostash`; `git status --short` must be empty and `git log --oneline -8` must show the scroll-fix commit (message mentions `holdY`/`lockAxis` or "jumps"). If the reader files are still modified and not by you, stop and ask the person.
- [ ] **Step 2:** Run the Core tests once to get a green baseline (command above). Expected: all pass.

### Task 1: Annotation data and store (MarginCore)

**Files:**
- Create: `app/Core/Sources/MarginCore/Annotations.swift`
- Test: `app/Core/Tests/MarginCoreTests/AnnotationsTests.swift`

**Interfaces:**
- Produces:
  - `public struct Highlight: Codable, Identifiable, Equatable { id: String; page: Int; color: String; rects: [MarkRect]; createdAt: Date; updatedAt: Date; deleted: Bool? }` with `public init(id: String = Question.newID(), page:color:rects:createdAt:updatedAt:deleted:)` (defaults as `Question`'s).
  - `public struct PageInk: Codable, Equatable { page: Int; data: Data; updatedAt: Date }` (`data` is a `PKDrawing`'s representation; empty `Data()` means no ink).
  - `public struct PaperAnnotations: Equatable { public var highlights: [Highlight]; public var ink: [Int: PageInk] }` (highlights without tombstones, sorted by `(createdAt, id)`).
  - `public final class AnnotationStore { init(local: URL, shared: URL?); func load(_ pdf: String) -> PaperAnnotations; func save(_ h: Highlight, _ pdf: String) throws; func delete(_ h: Highlight, _ pdf: String) throws; func saveInk(_ ink: PageInk, _ pdf: String) throws }`
- Files: `<root>/Annotations/<pdfID>/h-<id>.json` and `ink-<page>.json`. Reuse `ChatStore.encoder`, `.decoder` and `coordinate` (make `coordinate` and the two coders non-private if they are not reachable from the new file; they are module-internal today).

- [ ] **Step 1: Write failing tests** in `AnnotationsTests.swift` (use two temp folders as `local` and `shared`, as `ChatStoreTests` does):
  - `testHighlightRoundTrip`: save a highlight, `load` returns it with equal fields.
  - `testLastChangeWins`: same id written to `shared` with a later `updatedAt` and a different colour; `load` returns the later one and copies it into `local`.
  - `testDeleteIsKept`: save, `delete`, then `load` is empty; a second store whose `shared` still holds the older copy also loads empty and does not bring it back.
  - `testInkPerPageLaterWins` and `testEmptyInkClears`: `saveInk` with `Data([1,2])` then on the other side a later `PageInk(page: 0, data: Data(), …)`; `load(...).ink[0]?.data` is empty on both sides.
  - `testDamagedFileSkipped`: a garbage `h-x.json` in `local` is skipped and left in place.
  - `testDoesNotDisturbQuestions`: `ChatStore.load` on the same roots ignores the `Annotations` folder (it only reads `<root>/<pdfID>/`).
- [ ] **Step 2:** Run Core tests; expected FAIL (types missing).
- [ ] **Step 3: Implement** the types and `AnnotationStore` as above. Merge exactly as `ChatStore.load`: later `updatedAt` wins per id (per page for ink), and the winner is copied to whichever side is older; a shared folder that is not there is ignored (`sharedReady`). `delete` writes a tombstone (`deleted: true`, `rects: []`, `updatedAt` strictly later).
- [ ] **Step 4:** Run Core tests; expected all PASS.
- [ ] **Step 5:** Commit `core: annotations store (highlights and ink beside the PDF, merged like chats)`.

### Task 2: The current tool, the tool strip, tool history

**Files:**
- Create: `app/Core/Sources/MarginCore/Tool.swift`, `app/Core/Tests/MarginCoreTests/ToolTests.swift`
- Modify: `app/Margin/ReaderController.swift` (properties near `boxMode`, `viewDidLoad`'s `rightBarButtonItems`)
- Test: `app/UITests/AnnotationTests.swift`

**Interfaces:**
- Produces:
  - `public enum Tool: String, CaseIterable { case ask, highlight, pen, eraser }`
  - `public struct ToolHistory { public private(set) var current: Tool; public init(_ t: Tool = .ask); public mutating func pick(_ t: Tool); public mutating func back() }` — `back()` swaps to the previously picked tool (twice returns); with no previous tool it does nothing.
  - `ReaderController.tool: Tool { get set }` (set through `ToolHistory`), `var onToolChange: (Tool) -> Void`, `static let colors: [String]` (`"yellow","green","pink","blue"`), `var color = "yellow"`, `var inkWide = false`.
  - A Debug-only probe label `tool` (same style as `place`/`marks`; read the existing probe code at `ReaderController.swift` near the `place` label) whose text is the current tool's raw value and colour.

- [ ] **Step 1: Failing tests.** `ToolTests`: `testBackSwapsLastTwo` (pick highlight, pick pen, back → highlight, back → pen), `testBackWithNoHistoryStays`. `AnnotationTests.testToolStripSwitches`: launch `-demo`; tool probe reads `ask`; tap the strip button "Tools", tap menu item "Pen"; probe reads `pen`; same for Highlight and Eraser.
- [ ] **Step 2:** Run both; expected FAIL.
- [ ] **Step 3:** Implement `Tool`/`ToolHistory`. In `ReaderController` add a bar item "Tools" (SF Symbol `pencil.tip.crop.circle`) with a `UIMenu` of the four tools (checkmark on the current one) and below them the colour set and a width toggle, left of `boxItem`. Tool `.ask` is the launch default and keeps `boxMode`, `pencilPan` and `fingerPan` exactly as they are; other tools disable `pencilPan` and `fingerPan` (re-enabled on return to `.ask`) and turn `boxMode` off, except the Box button still works (it switches the tool to `.ask` first). On the Mac `.ask` still starts with `boxMode = true`.
- [ ] **Step 4:** Run Core and `AnnotationTests`; expected PASS. Run `ReadingTests` and `MarksTests` once to confirm the touch model is unchanged.
- [ ] **Step 5:** Commit.

### Task 3: Highlights from a selection, drawn, stored, tappable

**Files:**
- Modify: `app/Margin/PageMarks.swift` (a `highlights: [Highlight]` property like `questions`; layers inside `Overlay.canvas`, under the marks), `app/Margin/ReaderController.swift` (`buildMenu`, `canPerformAction`, a `lazy var annotations = AnnotationStore(...)` rebuilt wherever `store` is rebuilt in `share(_:)` and in `MarginApp.swift`'s `-shared` line; load on `load(...)`), `app/Margin/MarginApp.swift` (demo text + `-highlight` seed flag)
- Test: `app/UITests/AnnotationTests.swift`

**Interfaces:**
- Consumes: `AnnotationStore`, `Highlight`, `MarkRect`, `ReaderController.color`.
- Produces:
  - `func highlight(_ sel: PDFSelection, color: String)` on `ReaderController`: for each page in `sel.pages`, for each `sel.selectionsByLine()` part on that page, convert `bounds(for: page)` to a `MarkRect` in fractions of the page as shown (the same conversion `ask(_:_:text:)` uses), one `Highlight` per page; saves via `annotations.save`, updates `marks.highlights`, clears the selection.
  - `PageMarks.highlights` (didSet refreshes), `PageMarks.onHighlightTap: (String) -> Void`, `PageMarks.shownHighlights: [(frame: CGRect, color: String)]`.
  - Selection menu item "Highlight" (SF Symbol `highlighter`), inserted beside "Ask Claude" in `buildMenu`, enabled with a non-empty selection.
  - Tapping a highlight shows a small action sheet: the four colours (recolour) and Delete (`annotations.delete`).
  - Debug probe label `highlights`: one line per highlight on screen, `"x y w h color"`, like `marks`.
  - Demo PDF page 1 gets one line of real text near the top ("Highlight me, margin test.") — check `ReadingTests`/`MarksTests` still pass, since they rely on the red square.

- [ ] **Step 1: Failing tests.** `testHighlightFromSelection` (`-demo`: press the demo text to select it, tap "Highlight" in the menu; the `highlights` probe lists one yellow rect over the text; relaunch with `-demo` is not used — instead quit and relaunch without `-demo`'s reset by launching with `-keep`… if no such flag exists, read `MarginApp.demo()` and add `-keep` that skips the reset), `testHighlightSurvivesZoomAndTurn` (`-zoom`, `-turned`: highlight rect scales with the page; on page 2 the rect's aspect matches the text line's, not rotated), `testTapHighlightDeletes` (tap it, tap Delete; probe empty, and still empty after relaunch), `testHighlightSpanningPages` (a selection across pages 1–2 gives one highlight per page; build the selection in a Debug launch flag `-spanning` that calls `highlight` with a selection made by `document.selection(from:at:to:at:)`).
- [ ] **Step 2:** Run; expected FAIL.
- [ ] **Step 3:** Implement the pieces listed under Produces. Draw each highlight as a `CALayer` with `compositingFilter = "multiplyBlendMode"`, 0.4 alpha colour, laid out in `Overlay.layoutSubviews` from its `MarkRect`s inside `canvas` (so turned pages and zoom are handled as for marks). Highlights must not take touches (`hitTest` stays nil for them) except the tap, which is a tap recogniser on a small transparent view per highlight rect, like `Mark`.
- [ ] **Step 4:** Run `AnnotationTests`, `MarksTests`, `ReadingTests`; expected PASS.
- [ ] **Step 5:** Commit.

### Task 4: Highlight by Pencil (and Mac mouse) drag

**Files:**
- Modify: `app/Margin/ReaderController.swift` (a `highlightPan` next to `pencilPan`)
- Test: `app/UITests/AnnotationTests.swift`

**Interfaces:**
- Consumes: `ReaderController.highlight(_:color:)`, `tool`.
- Produces: `highlightPan: BoxPan` limited to `.pencil` and `.indirectPointer` touch types, enabled only when `tool == .highlight`; while it moves it sets `pdfView.setCurrentSelection(…, animate: false)` from `page.selection(from: startPoint, to: currentPoint)` (points in page space, start from `BoxPan.start`); on end it calls `highlight(sel, color:)`; a drag under 8 points is a slip. `wins = true` on the Mac (as the box pan, so PDFKit's text selection waits).

- [ ] **Step 1: Failing test** `testFingerDragWithHighlightToolScrolls`: tool Highlight, a finger drag down (as `MarksTests.testSlantedDragScrollsOnlyVertically` does) scrolls the page and the `highlights` probe stays empty. (The Pencil itself cannot be driven by XCUITest.)
- [ ] **Step 2:** Run; expected FAIL only if the tool is not wired yet; otherwise it passes and pins the behaviour.
- [ ] **Step 3:** Implement `highlightPan`; add `.pencil`/`.indirectPointer` `allowedTouchTypes`; enable/disable it in the tool setter from Task 2.
- [ ] **Step 4:** Run `AnnotationTests`; expected PASS. Commit.
- [ ] **Step 5 (the person, on the iPad):** Pencil drag over text highlights those lines; a finger scrolls.

### Task 5: Handwriting (PencilKit canvas per page) and the eraser

**Files:**
- Modify: `app/Margin/PageMarks.swift` (a `PKCanvasView` in `Overlay.canvas`, above highlights, below marks), `app/Margin/ReaderController.swift`
- Test: `app/UITests/AnnotationTests.swift`

**Interfaces:**
- Consumes: `PageInk`, `AnnotationStore.saveInk`, `tool`, `color`, `inkWide`.
- Produces:
  - `PageMarks.ink: [Int: Data]` (didSet reloads each canvas's `drawing` from `PKDrawing(data:)`), `PageMarks.onInk: (Int, Data) -> Void`, `PageMarks.tool: Tool` (didSet sets each canvas's `isUserInteractionEnabled = (tool == .pen || tool == .eraser)` and its `tool` property: `PKInkingTool(.pen, color:, width: inkWide ? 6 : 2.5)` or `PKEraserTool(.vector)`).
  - Each canvas: `isScrollEnabled = false`, `backgroundColor = .clear`, `isOpaque = false`, `drawingPolicy = Self.mac ? .anyInput : .pencilOnly`, delegate `canvasViewDrawingDidChange` → debounced 1 s → `onInk(page, drawing.dataRepresentation())`, also flushed when the app goes to the background and when leaving the reader.
  - Ink is kept in page points as shown; the canvas `bounds` = `Overlay.canvas.bounds` (set in `layoutSubviews`).
  - Debug probe label `ink`: one line per page with strokes, `"page strokeCount"`; Debug launch flag `-ink` that seeds page 1 with a known stroke (a `PKDrawing` made in code) via `annotations.saveInk`.

- [ ] **Step 1: Failing tests.** `testSeededInkShows` (`-demo -ink`: probe `ink` lists page 1 with 1 stroke; survives `-zoom` and `-turned` — page 2 seeded too, stroke count equal); `testFingerScrollsInPenTool` (tool Pen, finger drag down scrolls the page, stroke count unchanged); `testToolsOffLeavesCanvasInactive` (tool Ask: the same finger drag still scrolls and a tap still toggles the bars); `testEraseAllClearsAndPersists` (tool Eraser, Debug flag `-clearink` calls the eraser path on the seeded page; relaunch shows 0 strokes and a saved empty `PageInk`).
- [ ] **Step 2:** Run; expected FAIL.
- [ ] **Step 3:** Implement. Load `annotations.load(pdf)` once per PDF in `load(...)`, feed `marks.highlights` and `marks.ink`. Save ink with `PageInk(page:, data:, updatedAt: Date())`; an emptied drawing saves `Data()`.
- [ ] **Step 4:** Run `AnnotationTests`, `MarksTests`, `ReadingTests`, `PanelTests`; expected PASS (the scroll tests must still pass with canvases present).
- [ ] **Step 5:** Commit.
- [ ] **Step 6 (the person, on the iPad):** Pencil writes with pressure, palm resting does not mark, two fingers pinch, eraser removes a stroke, ink stays crisp when zoomed in (if blurry: set each canvas's `contentScaleFactor` from the PDF view's scale in `PageMarks.scale`'s `didSet` and record it in AGENTS.md).

### Task 6: Pencil gestures pick the tool (Pencil Pro)

**Files:**
- Modify: `app/Margin/ReaderController.swift`
- Test: none by XCUITest (it cannot send Pencil gestures); the logic is already covered by `ToolTests`.

**Interfaces:**
- Consumes: `ToolHistory.back()`, `tool`.
- Produces: a `UIPencilInteraction` added to `view` (not on the Mac; `Self.mac` guards it); `pencilInteractionDidTap(_:)` calls `back()`; `pencilInteraction(_:didReceiveSqueeze:)` (when `squeeze.phase == .ended`) presents a `UIAlertController(style: .actionSheet)` of the four tools, anchored at `squeeze.hoverPose?.location` when present, else at the strip button.

- [ ] **Step 1:** Implement as above, setting the delegate to the reader.
- [ ] **Step 2:** Build for the iPad simulator and the Mac (`-destination 'platform=macOS,variant=Mac Catalyst'`); expected: both build.
- [ ] **Step 3 (the person, on the iPad):** double-tap swaps between the last two tools; squeeze shows the tool sheet; neither fires while reading with the finger.
- [ ] **Step 4:** Commit.

### Task 7: Sync check, Carrel build, notes

**Files:**
- Modify: `AGENTS.md` (lesson log entry), `docs/plans/2026-12-15-annotation-design.md` (status: built; the ink space is "page points as shown")
- Test: `app/UITests/SharedTests.swift`

- [ ] **Step 1: Failing test** `SharedTests.testAnnotationsFromSharedFolder`: `-shared` seeds one highlight and one inked page "from the other device" in the shared folder; the app shows both, and still shows both after a relaunch with no shared folder (copied into the app's own folder, as the questions are).
- [ ] **Step 2:** Make it pass by seeding in `MarginApp.swift`'s `-shared` branch (next to the existing question seed) and confirming `annotations` is rebuilt with `shared` there and in `share(_:)`.
- [ ] **Step 3:** Run the whole UI suite under `timeout 900`, in two halves if it stalls (a stall inside XCUITest is a failure, see AGENTS.md); expected all PASS.
- [ ] **Step 4:** Build Carrel with the command in Carrel's `AGENTS.md`; expected success.
- [ ] **Step 5:** Append a dated lesson-log entry to `AGENTS.md` (what was built, how to read the probes, what the canvas does to zoom, what only the iPad confirmed); update the design doc's status.
- [ ] **Step 6:** Commit, show the staged diff in the reply, `git sync`.
- [ ] **Step 7:** Report to the person exactly what only the iPad can confirm (the "on the iPad" steps of Tasks 4–6, and that held-still-to-select and the scroll fixes still behave with the canvas on), then install over the cable with `devicectl device install` (never uninstall: that loses the chats-folder bookmark).
