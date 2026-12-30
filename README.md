# Margin

**Website: [margin.roykisluk.com](https://margin.roykisluk.com)**, with a page to try it on.

A PDF reader for the iPad and the Mac, with Claude beside the page. Draw a box around an equation, a figure or a sentence and ask
about it. The answer stays beside the page, and the box stays on it: tap it next month and the conversation is there.

![Margin on an iPad: a paper with an equation boxed on the left, the question about it and its answer on the right](landing/ask.webp)

*The paper and the answer were written for this picture.*

- **Ask further.** Follow up on an answer, or go back to an earlier one and take the conversation another way. An answer can hold a diagram
  (Mermaid) or a plot (Vega-Lite), drawn on the device.
- **Mark your own draft.** Open a document whose Typst or LaTeX source is on your Mac, strike a line out or write beside it, and Claude
  edits the source, builds it again and shows the new page. On the Mac you can also mark a Typst deck live, with Claude Code (below).
- **Speak.** Dictate a question or a note, or call Claude and talk about the page while you mark it. Both are new, from December 2026,
  and have had little use so far.
- **Read.** Pen, shapes, highlighter, strikethrough, typed notes, wider margins to write in, page bookmarks, a line guide and a laser pointer. When
  you only read a PDF, its file is never changed.
- **Reading lists.** Write down what to read, in which order, which pages and why; a tap opens the paper at the first of them. An item
  can also be a title you have no PDF of yet.
- **One library** on the iPad and the Mac, through a folder you choose, such as one in iCloud Drive.

It is not in the App Store: you build it on your Mac. Reading and marking need nothing else. Asking uses your own Claude plan through
your Mac, so it works while the Mac is awake; what you mark goes to Claude as a picture, with text from the paper.

## Build it yourself (the iPad app)

You need a Mac, an iPad with iPadOS 18 or later, a cable, and an Apple Account (a free one will do). To ask Claude from the iPad you
also need your own Claude plan and a free Tailscale account; without them, skip steps 3, 4 and 6, and you can still read and mark.

1. Install Xcode from the App Store. Open it once, accept its licence, and choose iOS when it asks which platforms to install.
2. Install [Homebrew](https://brew.sh), then run `brew install xcodegen typst`.
3. Install [Claude Code](https://code.claude.com/docs) and run `claude auth login`.
4. Install [Tailscale](https://tailscale.com/download) on the Mac and on the iPad, sign in to the same account on both, and
   switch it on.
5. Get the code. Every command below runs in this folder:
   ```
   git clone <this repository's URL> Margin
   cd Margin
   ```
6. Run `relay/setup-mac.sh`. It starts the relay, the program on your Mac that passes the iPad's questions to your Claude Code, and
   ends with a line that begins with `MARGIN_RELAY`. If something is missing, it says what. More in `relay/README.md`.
7. Run `cp app/Local.example.xcconfig app/Local.xcconfig` and open the copy in a text editor. Put the line from step 6 in place of the
   empty `MARGIN_RELAY`, and after `PRODUCT_BUNDLE_IDENTIFIER =` a name nobody else uses, such as `com.example.margin-4821`. Leave
   `DEVELOPMENT_TEAM` empty for now.
8. Run `xcodegen -s app/project.yml`, then `open app/Margin.xcodeproj`.
9. In Xcode, add your Apple Account under Settings > Accounts. Then click the Margin project at the top left, the target Margin,
   Signing & Capabilities, and choose your team.
10. Run `grep -m1 "DEVELOPMENT_TEAM = " app/Margin.xcodeproj/project.pbxproj` and copy the ten characters it shows into
    `app/Local.xcconfig`. Otherwise the next `xcodegen` forgets your team.
11. Connect the iPad with the cable and tap Trust. On the iPad, switch on Settings > Privacy & Security > Developer Mode; it restarts.
12. In Xcode, choose the iPad at the top and press Run. The first time the iPad refuses to open the app: allow yourself under
    Settings > General > VPN & Device Management, and press Run again.
13. Try it. Open a PDF, select a paragraph and choose Ask Claude. Then, in the library, open Edit a Document > `Example/talk.typ`,
    strike out a line with the Pencil and tap Send Marks: the page comes back without it.

**With a free Apple Account the app stops opening after 7 days.** Connect the iPad and press Run again; your papers and notes stay.
`tools/reinstall.sh` can do it on a schedule (its first lines say how), but it installs whatever is newest in the repository you
cloned, unseen. With a paid developer account an install lasts a year.

For the Mac app, choose My Mac (Mac Catalyst) in step 12. To update: `git pull`, then steps 6, 8 and 12.

## Live slides (the Mac app)

Mark a Typst deck while you read it, and the Claude Code session open in its repository changes it as you go. You need the Mac
app, `typst`, and Claude Code 2.1.357 or later with the plugin in `plugin/`:

1. In the deck's repository, start `claude --plugin-dir <path to this repository>/plugin` or, for every
   session, set `CLAUDE_CODE_PLUGIN_DIRS` to that folder in the `env` block of `~/.claude/settings.json`.
2. Type `/live talk/main.typ`. Claude finds how the deck is built and starts rebuilding it on every change.
3. In Margin's library, open Edit a Document: the deck is first in the list.
4. Press a letter, drag, type, Enter: `a` arrow, `l` line, `d` draw, `c` circle, `b` box. Shift-Enter is a new line, Esc cancels,
   and Enter on an empty note sends the shape alone. With no shape picked, select text and choose Ask Claude.
5. A bubble at the mark turns while Claude works, then shows a tick, an answer or a warning. Click it to read, reply, undo the
   change, send it again or clear it. The page stays where it is, and what changed lights up for two seconds.
6. `/live stop` ends it, once Claude has answered the marks it has, and asks Claude to commit. After Escape in the session, marks wait until you write something there.

The marked pages' text and pictures go to Claude with each mark.

## The older web reader

Before the app, Margin was a page on claude.ai, and its code is still here (`index.html`, `reader.js`). You run your own copy of it on
your own account. It does some things the app does not: an answer can draw a plot with Python, and you can export the PDF with your
notes written into its margins. The rest of this file, up to the licence, is about that page only.

### Why it needs Claude

The page is a claude.ai artifact and runs only there. Asking the model, saving papers and notes, and storing the
PDFs are services that claude.ai gives the page; there is no server of its own and no version that runs elsewhere.

### What you need

- A claude.ai account, and Claude Code with artifact publishing (the `Artifact` tool).
- Python 3, to rebuild the packed files. Standard library only.

### Publish your own copy

1. Clone this repository and rebuild the packed files:
   ```
   git clone <this repository's URL> Margin
   cd Margin
   python3 tools/pack.py
   ```
   It downloads Pyodide 0.26.4 (about 60 MB) and writes `py/` and `fonts/note-font.json`. It ends with one `ok` line
   per file and exits with an error if any file differs from the copy that was tested (`tools/expected.sha256`).
2. In Claude Code, from this folder, ask:

   > Publish Margin as a new artifact. The page is `index.html`; its capabilities are in
   > `capabilities.json`. Its supporting files, each at the same path: `reader.js`, `reader.css`, `tree.js`,
   > `py/worker.js`, `py/pyodide.js`,
   > `py/pyodide.asm.js`, `py/pyodide.asm.wasm`, `py/pyodide-lock.json`, every file in `py/data/`,
   > `fonts/note-font.json` and `fonts/LICENSE-DejaVu.txt`; and `NOTICE` published as
   > `NOTICE.txt`. One publish carries at most 64 MB and this is about 65 MB, so leave out the four files in
   > `py/data/` whose names start with `numpy-` or `matplotlib-3` and send them in a second publish to the same URL.

3. Open the link it gives you. Your copy starts empty.

Your papers, notes and margin answers are stored in your copy only. Its storage rules let only you, and anyone you
make an editor, read or write them. Sharing the link with a viewer shows them an empty page that cannot save.

### Updating

`git pull`, run `python3 tools/pack.py` again, and republish `index.html`, `reader.js`, `reader.css`, `tree.js` (and any changed file) to the same URL.

### Edit mode

For a document you are writing (slides, a draft), not one you are reading. Switch on **Edit mode** in the header, draw
a box over what should change and type the change ("cut this to one line"). The box is saved in orange and nothing is
asked: the page calls no model. Then ask Claude Code, in the folder that holds the document's source, to apply your
Margin edits on that PDF. A box you add to later opens again.

What Claude Code reads and writes, with the `ArtifactData` tool on your copy's URL:

1. In `papers`, the paper whose `name` is the PDF's file name; keep its `id`.
2. In `notes`, the documents with that `paperId`, `kind` `"edit"` and `done` not `true`. Each has `page` (from 1),
   `rect` (`x`, `y`, `w`, `h` as fractions of the page, from its top left) and `messages`, where every `user` message
   is part of the request.
3. It finds the text under each box in the PDF, finds the matching place in the source and makes the change.
4. It writes back to each note it applied: appends `{"role": "assistant", "content": "<what changed>", "model":
   "Claude Code"}` to `messages` and sets `done` to `true`, pinned to the version it read. The page shows the box dimmed
   and the reply in its card after a reload.

Rebuilding the document changes the PDF, so open the new build as a new paper for the next round of edits.

### Inside another artifact

The page can be the PDF reader of another claude.ai artifact of yours. Publish `index.html` there under another name
(say `reader.html`) with the files from step 2 above (`reader.js`, `reader.css` and `tree.js` included), add this page's capabilities to that artifact's own, and send the
viewer to it from the main page:

```
location.assign("reader.html#" + new URLSearchParams({ file: "papers/smith-2020.pdf", name: "Smith (2020)", page: 12, back: "index.html" }))
```

- `file`: a PDF published beside the page. It must be a relative path of letters, digits, `.`, `_`, `-` and `/`.
- `name` (optional): the title shown for it. `page` (optional): open at this page instead of where you stopped.
- `back` (optional): a page of the same artifact; a Back button leads to it.

The PDF is saved in the paper list like an uploaded one, so its notes and margin answers come back the next time.
They are stored in the artifact that holds the page.

### The reader as one unit

`reader.js` (with `reader.css`) is the whole reader. `index.html` only mounts it on the full page:

```
const reader = MarginReader.mount(document.getElementById("app"));   // options: picker, notesList, back, title
reader.start();                                                      // the PDF named in #file=…, else the last one
```

Another page of the same artifact can mount it into any element of its own and open a published PDF with
`reader.openFile(MarginReader.parseOpenHash("#file=papers/smith-2020.pdf"))`. Every style is scoped under the
`.mr` class the element gets. `tree.js` holds the chat tree that answers can branch from.

### Limits

- Every test ran on one account, the author's. Nothing yet shows that it works on another account.
- The builder of this repository could not click through a copy on claude.ai: no browser it had was signed in. What
  was checked: a copy published by the steps above holds the right files, capabilities and empty storage, and the
  page's libraries load in a browser outside claude.ai. Not clicked through by the builder: opening a PDF, asking
  about a boxed passage, an answer that draws a plot, saving and reopening, and exporting the PDF with notes. The
  page's code is the author's own copy, which is in daily use, except that it loads pdf-lib and fontkit from
  jsDelivr instead of from bundled files.

## Licence

MIT for the apps, the page and the scripts (`LICENSE`). The bundled and rebuilt parts keep their own licences: see `NOTICE`.
