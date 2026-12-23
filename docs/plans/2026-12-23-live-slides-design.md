# Margin: live slides (mark a deck, Claude edits it in your open session)

Status: draft, 2026-12-23. The approach is approved; this document waits for approval. Builds on edit mode (lesson log, 2026-12-21).

## Why

The person reads their own Typst deck on the Mac and wants to mark changes as fast as they notice them, and go on reading
while Claude makes them. A question or a request for advice gets its answer at the spot where it was asked.

## What exists already

Edit mode sends pages with pen marks to the relay. Claude edits a clone there, the relay builds and pushes, and Margin puts
the new PDF in place, moving ink, questions and the place along (`Editor.settle`, `pageMap`, `ReaderController.replace`).
Missing for this use: shapes with typed text, one-key tools, answers at the mark, and work in the person's own working copy
by the session they are already talking to.

## Goals

- `a` arrow, `l` line, `d` draw, `c` circle, `b` box: press, drag, type, Enter. The page never waits for Claude.
- Each mark goes out on Enter to a Claude Code session already open in the deck's repository.
- The PDF is rebuilt as the source changes, and the view stays on the same slide, click, height and zoom.
- A bubble at the mark: waiting, working, done, failed, or Claude's answer; the person can reply there.

## Non-goals (this version)

- Typing directly on the slide without Claude. Finding the source line under a point (step 5 decides if it is worth it).
- The iPad and LaTeX: both keep edit mode through the relay.
- Drawing shapes into the deck itself: a mark is an instruction, never part of the slide.

## Anti-goals

- Losing a mark or typed text because Claude, Typst or the session failed.
- Swapping the PDF under a hand that is drawing, typing or scrolling.
- Any change to edit mode, to ordinary papers, or to Carrel's reader.

## Approaches

| Approach | Why, or why not |
|---|---|
| **A. Slides mode in Margin, sent to the open session (picked by the person)** | Claude knows the conversation, and the person can step in. Needs a Claude Code plugin; marks wait while the session is busy. |
| B. Margin with its own hidden Claude | Edit mode through the relay is most of this. No plugin, but it does not know the conversation, and it edits a clone and pushes every edit. |
| C. Drawing and bubbles added to Tylina | Typing on the page exists there. A second large codebase, away from the iPad and Margin's notes. |

## How it works

    Margin (Mac)  -- mark files, pictures -->  live folder  -- polled -->  plugin in the session --> Claude edits .typ
          ^------- PDF, replies, states ------     |      <-- typst watch, run by the plugin ------------------'

**Live folder.** `~/Library/Application Support/Margin/Live/<document id>/`, readable by the owner only, since what is put
there reaches Claude. The Mac app has no sandbox, so it can read it. `live.json`: the main file, the project root, the
session's name, a heartbeat and the last build error. `deck.pdf`: the newest good build. `marks/<id>.json`, written only by
Margin; `marks/<id>.png`; `replies/<id>.json`, written only by the plugin. One writer per file; every write is atomic.

**Plugin** (`plugin/` in this repository). `/slides <main.typ>` starts live mode, `/slides stop` ends it. It
- has Claude find how the deck is built (a comment at its top, the repository's notes) and start the watch with a second
  tool, `margin_start(main, root, fonts, inputs)`. Plain Typst only; a wrong guess shows as a build error at once;
- runs `typst watch` with those, writing outside the repository;
- looks for new marks twice a second and submits them as prompts: slide number, click, the page's text, the text under the
  shape, the shape in words ("arrow from ... to ..."), the note, and the paths of two pictures (page, page with marks);
- gives Claude one tool, `margin_reply(mark, state, text)`, which writes the reply file. Claude calls it for each mark;
- sends marks that arrived while Claude was busy together, in order;
- tells Claude when its edit broke the build. A mark still open when its turn ends is shown as failed, with Send Again.

**Margin.** The library's Edit a Document menu lists live decks first. A live deck has a key made from its path, as edit
mode's documents do, so its marks survive rebuilds. A new `deck.pdf` goes in through the same steps as edit mode's builds,
and only when `ReaderController.busy` is false and no note is being typed. If the heartbeat stops, the bar says that Claude
is not listening and marks wait in the folder.

**A mark:** id, page, shape, points as fractions of the page as shown, note, the thread, times, state. On a rebuild it moves
with `pageMap`. Each click is a page of its own in the PDF; the slide's number is the page's label where the deck sets one
(Touying does), and the click is the page's place among those with the same label. If the changed page and an added one
are neighbours, the label and click settle which is which; without labels `pageMap` alone does.

**A mark's life.** Its shape goes when it is done; a dot stays, and a click on it shows the shape and thread again until the
person clears it or live mode stops. Marks still waiting when a session ends are kept, but never sent to a later session by
themselves: Margin shows them and the person taps Send. With no session live, the deck opens as its last build, read-only
for marks.

**One Claude on the page.** In a live deck `b` takes Ask Box's place and `d` the Pen's, and Ask Claude in the selection menu
makes a mark for the session too. Highlight, the laser and the line guide stay. The relay is not used there.

**On screen**

     wage = ...      [figure]          note box: under the shape, focused at once
          <------------'               Enter sends, Shift-Enter is a new line, Esc cancels
     "move this here"  (o) working     bubble: click opens the thread; reply there
     "is this clear?"  (1)             a finished mark fades to a dot after 10 s; an answer stays until closed

Letters pick tools only in a live deck and only while nothing is being typed. A tool stays on until another is picked or Esc.
`d` takes several strokes; the note box opens 1 s after the last one. Enter on an empty note sends any shape as it is, and if
its meaning is not clear Claude asks in the bubble instead of guessing.
After a rebuild, the parts of the visible page that changed are lit for 2 s, found by comparing the old and new page
pictures. Shapes are drawn by Margin (not PencilKit), so each is one object that can be deleted.

## Calls made here (correct any)

- Claude does not commit per mark. The session follows its repository's own rules, and commits when the person says or at
  `/slides stop`.
- Undo is a button in a done bubble: it asks the session to take that change back, since later edits may sit on top of it.
- A mark that only asks something never changes the source.
- One session per deck. Edits go one at a time, as two at once in one file would collide.

## Order of work

1. **Throwaway test of the plugin**, before anything else: a prompt reaches an idle and a busy session, Claude reads the
   picture and calls the reply tool, edits are not held up by permission questions, `typst watch` lives as long as the
   session. If this fails, stop and go back to the person: approach B is the fallback.
2. The plugin, tested with mark files made by hand.
3. Margin: open a live deck and follow its builds.
4. Shapes, note box, bubbles, lit changes.
5. Time real marks from Enter to the new page. Only if finding the source is a real part of it, add source lines to the
   prompt (Typst's own point-to-source lookup; Tylina, MIT, shows how).

## Checks

- `swift test`: the mark's file format, its words for the prompt, the moves on a rebuild.
- UI tests on a stand-in live folder: each key, Enter and Esc, letters typed in a note, a rebuild during typing, a page added
  before the current one, a stopped heartbeat. Mouse drags on the Mac need real mouse events (lesson log, 2026-12-13).
- The plugin's own tests, then one real round on a real deck. Carrel's build.

## Left to the builder

Colours, sizes, wording, the exact prompt, file field names, how pictures are compared.
