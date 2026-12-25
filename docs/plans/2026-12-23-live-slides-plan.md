# Live Slides Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On the Mac, mark a Typst deck with one-key shapes and typed notes; the Claude Code session open in its repository makes the changes, and the page updates in place with answers in bubbles.

**Architecture:** Margin and a Claude Code plugin share a folder of small files. The plugin runs `typst watch`, turns new mark files into prompts and writes Claude's replies; Margin draws marks, writes them, and follows `deck.pdf` with edit mode's page mapping.

**Tech Stack:** Swift (Mac Catalyst, UIKit, PDFKit), MarginCore (Swift package, XCTest), a Claude Code hooks module in TypeScript (2.1.357 or later), Typst.

**Spec:** `docs/plans/2026-12-23-live-slides-design.md`

## What the throwaway test showed (2026-12-23, Claude Code 2.1.357, a 3-page toy deck, auto mode)

- A mark reached an idle session at once and a busy one inside its running turn (`$.prompt.submit` with `wait: false`). Without `wait: false` it waited for the turn to end.
- From mark file to finished reply took about 8-10 s for a move, 7.5 s for a rename and 13.5 s for a question that waited its turn. The two edits needed no permission question. Claude read the arrow's tip from the picture.
- `/slides` is a built-in command, and registering it threw, which also skipped the rest of `session.start` (the reply tool was missing). The command is `/live`.
- `$` may be passed only to functions declared at the top of the module. The reply tool needs `isDeferred: false`. `typst watch` ended with the session.
- Not tested: a build error being told to Claude, Escape during a mark, a real deck, a session in another permission mode.

## Global Constraints

- The repository is public: nothing personal in files or commits; `tools/clean-check.sh` must pass before every commit.
- Mac only (`ReaderController.mac`); the iPad, edit mode, ordinary papers and Carrel behave as before. Carrel must still build.
- Live folder: `~/Library/Application Support/Margin/Live/<documentID(main file's absolute path)>/`, mode 0700. One writer per file; every write goes to a temporary name and is renamed.
- A new build goes in only when `ReaderController.busy` is false and no note is being typed.
- Claude does not commit per mark. A mark that only asks never changes the source.
- Commands: `/live <main.typ>` and `/live stop`. Tools: `margin_start`, `margin_reply`.
- Follow the test rules in the `AGENTS.md` lesson log (one simulator, `timeout 500`, class names taken from the files).

## Review Focus

- A half-written or damaged file in the live folder: skipped and read again at the next look, never a crash or a lost mark (Tasks 1, 2).
- The person presses Escape in the session, or it quits, with marks waiting: they stay "waiting" and are sent when it can take them, or on Send Again (Tasks 2, 4).
- Typing `a`, `l`, `d`, `c`, `b` in a note, a reply or a search field: letters, never tools (Task 4).
- A build that adds pages before the current one while a note is open: the note keeps its text and its slide (Tasks 3, 4).
- A note with quotes, new lines or Hebrew: arrives whole in the prompt and the file (Tasks 1, 2).

## Files

| File | Holds |
|---|---|
| `app/Core/Sources/MarginCore/Live.swift` | The files' formats, reading and writing the folder, page positions |
| `app/Margin/LiveDeck.swift` | Follows one live folder: builds, replies, heartbeat |
| `app/Margin/LiveMarks.swift` | Drawing a shape, the note box, the bubble |
| `app/Margin/ReaderController.swift`, `PageMarks.swift`, `LibraryController.swift`, `MarginApp.swift`, `Editor.swift` | Small hooks only |
| `plugin/.claude-plugin/plugin.json`, `plugin/hooks/hooks.json`, `plugin/hooks/register.ts`, `plugin/README.md` | The plugin, named `margin-live` |

### Task 1: The files both sides share

**Files:** Create `app/Core/Sources/MarginCore/Live.swift`, `app/Core/Tests/MarginCoreTests/LiveTests.swift`.

**Interfaces — produces:**

```swift
public enum LiveShape: String, Codable { case arrow, line, draw, circle, box, text }   // text: Ask Claude on a selection
public struct LivePoint: Codable, Equatable { public var x, y: Double }   // fractions of the page as shown
public struct LiveMessage: Codable, Equatable { public var id, text: String; public var at: Date }   // the person's; id is new for each
public struct LiveMark: Codable, Identifiable, Equatable {
  public var id: String, page: Int            // from 0
  public var label: String, click: Int        // the slide's number, and which page of it, from 1
  public var shape: LiveShape, strokes: [[LivePoint]]
  public var words: String                    // the shape in words
  public var under, pageText: String          // text under the shape; the page's text
  public var messages: [LiveMessage]          // the note, then what was typed in the bubble
  public var cleared: Bool?
}
public struct LiveReply: Codable, Equatable {
  public var state: String                    // working, done, answer, failed
  public var turns: [Turn]; public struct Turn: Codable, Equatable { public var to, text: String }   // to: the message's id
}
public struct LiveInfo: Codable, Equatable { public var main, root, session: String; public var beat: Date; public var error: String? }
public struct LiveFolder {
  public init(_ url: URL)
  public static func all(in root: URL) -> [(id: String, info: LiveInfo)]
  public func info() -> LiveInfo?;  public var pdf: URL { get }
  public func marks() -> [LiveMark];  public func replies() -> [String: LiveReply]
  public func save(_ m: LiveMark, picture: Data?, marked: Data?) throws   // pictures first, the mark last
}
public func liveWords(_ s: LiveShape, _ strokes: [[LivePoint]]) -> String
public func livePageMap(_ old: [(label: String, text: String)], _ new: [(label: String, text: String)]) -> [Int]
```

- [ ] **Step 1: Write the failing tests** in `LiveTests`:
  - `testRoundTrip`: a mark with the note `"מהיר" \n it's "quoted"` saved and read back is equal; the folder's permissions are `0o700`.
  - `testDamagedFileIsSkipped`: `marks/x.json` holding `{"id":` beside a good mark gives one mark, and the damaged file is still there.
  - `testPicturesComeFirst`: with `marks/` made read-only after the folder exists, `save` throws and `marks()` is empty.
  - `testWords`: arrow `(0.1,0.2) → (0.8,0.7)` gives `arrow from 10%, 20% to 80%, 70% (from the left, from the top)`; a box from `(0.1,0.2)` to `(0.5,0.4)` gives `box from 10%, 20% to 50%, 40% (from the left, from the top)`.
  - `testPageMap`: labels/texts `[1 a, 2 b, 2 bc, 3 d]` → `[1 a, 2 new, 2 b, 2 bc, 3 d]` gives `[0, 2, 3, 4]`; `[1 a, 2 b, 3 c]` → `[1 a, 2 x, 3 B, 4 c]` (a slide put in and its neighbour changed) gives `[0, 2, 3]`; with every label empty the result equals `pageMap` on the texts.
- [ ] **Step 2: Run** `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app/Core --filter LiveTests`. Expected: does not compile, `LiveMark` not found.
- [ ] **Step 3: Implement `Live.swift`.** Dates as ISO 8601. `livePageMap`: pages with equal text are matched first, as `pageMap` does; inside each stretch between matches, pair old and new pages by the most similar text (share of common words), in order, and on a tie by equal label and click.
- [ ] **Step 4: Run the same command.** Expected: all pass. Then the whole package: no test newly failing.
- [ ] **Step 5: Commit** `core: the files live slides share`.

### Task 2: The plugin

**Files:** Create the four files under `plugin/` and `plugin/hooks/register.test.ts`.

**Interfaces — consumes** Task 1's files, by name: `live.json` (`LiveInfo`), `deck.pdf`, `marks/<id>.json`, `marks/<id>.png`, `marks/<id>-marked.png`, `replies/<id>.json` (`LiveReply`). The folder's name is `doc-` and the first 32 hex digits of SHA-256 of the main file's absolute path, as `documentID` makes it.

**Produces:** a command `/live`, and the tools `margin_start({main, root, fonts: string[], inputs: string[]})` and `margin_reply({mark, state: 'done' | 'answer' | 'failed', text})`.

- [ ] **Step 1: Write the failing tests** (run by `claude plugin test plugin`; the example `pane.test.tsx` of the plugin-authoring skill shows the form):
  - `/live deck.typ` submits a prompt that asks Claude to find the root, fonts and inputs of the deck's own build command and call `margin_start`, and says that nothing is to be edited.
  - a new mark file gives one prompt with its label, click, words, under text, note and both picture paths; the same file seen again gives none; a second message in it gives one more.
  - a damaged mark file gives no prompt, and one once it is whole.
  - a refused submit is tried again at the next look and the reply file does not say `failed`.
  - `margin_reply` writes the reply with `to` set to the newest message sent for that mark; an unknown mark is answered with an error.
  - a turn that ends with a sent mark unanswered sets it to `failed`, "Claude ended its turn without answering this mark."
  - marks already in the folder when `/live` starts are not sent. Send Again adds a message, and that is sent.
- [ ] **Step 2: Run** `claude plugin test plugin`. Expected: FAIL, no module.
- [ ] **Step 3: Implement.** Register the tools before the command, both in `session.start`, the command in a `try` that reports a refused name with `$.ui.toast`. Look at `marks/` every 500 ms, one look at a time; write `beat` every 2 s. Several new marks go in one prompt, in order of their messages' times. Submit with `asUser: true, wait: false`. Spawn `typst watch --no-serve --root <root> [--font-path …] [--input …] <main> <folder>/deck.pdf` with the main file's folder as `cwd`; on `compiled with errors` put the error in `live.json` and, if a mark is being worked on, submit it once per distinct error; on success clear it. `/live stop` ends the watch, sets `beat` to 1970 and asks Claude to commit as the repository's rules say.
- [ ] **Step 4: Run** `claude plugin test plugin` and `claude plugin validate plugin`. Expected: tests pass, no error under "Validating hooks".
- [ ] **Step 5: Try it in a real session** on a toy deck, in tmux with `claude --plugin-dir`: a mark while idle, two while busy, an edit that breaks the build (Claude is told and repairs it), Escape in the middle of a mark. Expected: each ends as `done`, `answer`, or `waiting` then sent; none is lost.
- [ ] **Step 6: Commit** `plugin: marks on a live deck reach the open Claude session`.

### Task 3: Open a live deck and follow its builds

**Files:** Create `app/Margin/LiveDeck.swift`, `app/UITests/LiveTests.swift`. Modify `Editor.swift` (`settle`), `ReaderController.swift` (beside `editor` and `openDocument`, `busy`), `LibraryController.swift` (`documentList`), `MarginApp.swift` (`demo`), `Recents.swift` (`Recent.live: String?`, the folder's id; not synced to the other device).

**Interfaces — consumes** `LiveFolder`, `livePageMap`. **Produces:**

```swift
@MainActor final class LiveDeck {
  init(_ id: String, folder: LiveFolder, reader: ReaderController)
  private(set) var marks: [LiveMark]; private(set) var replies: [String: LiveReply]
  var listening: Bool { get }                 // beat less than 6 s old
  var onChange: () -> Void
  func send(_ m: LiveMark, picture: Data, marked: Data)   // a failure to save keeps it and says so on the bar
}
extension ReaderController { func openLive(_ id: String); var live: LiveDeck? { get set }; var typing: Bool { get } }
```

- [ ] **Step 1: Take the page-moving part out of `Editor.settle`** into `ReaderController.movePages(id:map:)` (ink, highlights, questions, place), used by both. Run `EditTests` and `EditsTests`: still pass.
- [ ] **Step 2: Write the failing UI tests** with a Debug flag `-live` that makes a live folder in a temporary place from the demo PDF, and hidden Debug buttons that act as the plugin (`build`: a build with a page added in front; `quiet`: stop the beat). `testBuildKeepsPlace`: on page 2 at a zoom, `build` gives the same page's text, height and zoom under the `place` probe's new page 3. `testQuietSession`: after `quiet`, the bar says `Claude is not listening. Marks wait here.` `testListed`: the deck is first in Edit a Document.
- [ ] **Step 3: Run them.** Expected: FAIL, `-live` unknown.
- [ ] **Step 4: Implement.** A 300 ms timer compares modification times; a new PDF that does not open is left for the next look. The swap waits for `!busy && !typing`, then maps with `livePageMap` and `PDFPage.label`, moves marks not yet done, and calls `replace`. An open deck with no session shows its last build, and new marks wait.
- [ ] **Step 5: Run** the new tests, `EditTests` and `ReadingTests` on one simulator. Expected: pass (`testRelaunchKeepsPlace` may fail as noted on 2026-12-13).
- [ ] **Step 6: Commit** `app: a live deck opens and follows its builds`.

### Task 4: Shapes, notes and bubbles

**Files:** Create `app/Margin/LiveMarks.swift`. Modify `ReaderController.swift` (`keyCommands`, `toolChanged`, `askSelection`, the pans), `PageMarks.swift` (`Overlay.reload`). Test: `app/UITests/LiveTests.swift`.

**Interfaces — consumes** `LiveDeck`. **Produces** `ReaderController.liveShape: LiveShape?`, `PageMarks.live: [LiveMark]`, Debug probes `liveTool` and `liveMarks` (`page shape state` per line).

- [ ] **Step 1: Write the failing tests** (finger drags in the simulator; the keys are allowed there under `-live`):
  - `testKeysPickShapes`: `a l d c b` give `arrow line draw circle box` in `liveTool`; Esc gives none; in an ordinary PDF they do nothing.
  - `testLettersInANote`: after a box, typing `a bad call` leaves `liveTool` at `box`, and the mark file holds that note.
  - `testEnterAndEscape`: Enter saves one mark (`waiting`); Shift-Enter makes a new line; Esc leaves no mark. Enter on an empty note sends it.
  - `testDrawTakesSeveralStrokes`: two strokes within 1 s give one mark with two strokes.
  - `testBuildWhileTyping`: a build during a note changes nothing until Enter; the text is intact and the mark is on the moved page.
  - `testBubble`: a reply `answer` shows its text at the mark; a reply typed there adds a second message to the file; `done` removes the shape and leaves a dot that shows it again.
- [ ] **Step 2: Run them.** Expected: FAIL, probes missing.
- [ ] **Step 3: Implement.** `UIKeyCommand`s with no modifier, returned only for a live deck when nothing is being typed (`typing`, or a first responder that is a text input or the web view). One `BoxPan` with `wins` draws every shape in a `CAShapeLayer`, 2 points wide on screen at any zoom. The bubble: a spinner for waiting and working, a tick for done, a speech mark for an answer, a warning with Send Again for failed; its popover has the thread, a reply field, Undo (sends the message `Undo this change.`) and Clear. Ask Claude on a selection makes a `text` mark with the selection as `under`. Pictures come from `crop` for the clean page and the same with the shape drawn on it, at most 1800 pixels.
- [ ] **Step 4: Run** the live tests, `ToolSwitchTests`, `MarksTests` and `BoxTests`. Expected: pass.
- [ ] **Step 5: On the Mac, with real mouse events** (lesson log, 2026-12-13): each shape by key and drag, Enter, two-finger scrolling between marks, selecting text with no shape picked.
- [ ] **Step 6: Commit** `app: shapes, notes and bubbles on a live deck`.

### Task 5: Show what changed, then a real round

**Files:** Modify `LiveMarks.swift`, `LiveDeck.swift`, `AGENTS.md`, `README.md`; create `app/Core/Tests/MarginCoreTests/ChangedTests.swift`.

**Interfaces — produces** `public func changedRects(_ a: CGImage, _ b: CGImage, cells: Int = 48) -> [MarkRect]` in `Live.swift`.

- [ ] **Step 1: Write the failing test** `ChangedTests`: equal pictures give `[]`; a square moved from the top left to the bottom right gives two rects, one holding each place; pictures of different sizes give `[]`.
- [ ] **Step 2: Run it** with `swift test … --filter ChangedTests`. Expected: does not compile.
- [ ] **Step 3: Implement** by comparing a grid of cells and joining touching ones; `LiveDeck` lights the rects of the visible page for 2 s after a swap.
- [ ] **Step 4: Run** the whole package, every UI test, the Mac Catalyst Release build and Carrel's build (command in Carrel's `AGENTS.md`). Expected: pass.
- [ ] **Step 5: One real round on a copy of a real deck**, at least six marks: times from Enter to the new page, split into waiting, Claude and Typst. Write them in the lesson log and say whether finding the source is worth a source-line lookup.
- [ ] **Step 6: Install** the Mac app over `/Applications/Margin.app` and write in `README.md` how to add the plugin and use `/live`. Commit `live slides: changed parts light up; how to use it`.
