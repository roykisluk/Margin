# Margin — rules for agents

What this is becoming: an iPad + Mac app for reading any PDF and asking Claude about a selection. The design is
`docs/plans/2026-12-11-app-design.md` (approved 2026-12-11). Until the app works, the repository also holds the web
reader it replaces.

The web reader: a claude.ai artifact page (`index.html`, a thin page that mounts the reader in `reader.js` + `reader.css`;
`tree.js` is the branching chat; `py/worker.js` runs Python in a web worker), its publish
steps (`README.md`), and `tools/pack.py`, which rebuilds the packed files the page needs.

## Rules

- This repository is public. Nothing personal goes into a file or a commit message: no names, e-mail addresses, home
  paths, private repositories or machines, artifact links of anyone's own copy, or anyone's papers and notes.
  `tools/clean-check.sh` checks files and history against a deny-list kept outside the repository; `tools/pre-push`
  runs it (install: `ln -s ../../tools/pre-push .git/hooks/pre-push`). `tools/clean-check.sh` is a copy of
  Ceteris's; change it there first.
- No base64 in git. The packed files (`py/pyodide*`, `py/data/`, `fonts/note-font.json`) are build output: the
  host serves neither `.whl` nor `.zip`, so `pack.py` writes them as base64 text in JSON strings, and base64 matches
  deny-list patterns by chance.
- `tools/expected.sha256` holds the hashes of a published copy that was tested. `pack.py` fails if its output
  differs. To move to a new Pyodide: change `PYODIDE` and `PACKED` (matplotlib's dependencies in the new lock), run
  `pack.py`, publish a copy, test it on claude.ai, and only then replace `expected.sha256` with its hashes and note
  it in `LESSONS.md`.
- The web page runs only on claude.ai. The app is the version for elsewhere; it has its own design.
- `reader.js`, `reader.css` and `tree.js` are maintained here (since 2026-12-27; they came from Carrel, a sister project that is now
  archived). Once the app works only `tree.js` stays.
- The relay is in `relay/` (since 2026-12-25): one file, standard library only, and it must run on macOS's own Python 3.9. Before a
  commit there, `/usr/bin/python3 relay/test_relay.py` and `relay/test_setup.py` must end with `ok` (stand-ins only: no Claude, no
  Tailscale, no launchd job). Older entries in `LESSONS.md` call it ClaudeRelay, "outside this repository". In it Claude never writes a figure
  and nothing in a research clone: it names a figure, and `bring` checks both paths and copies. No machine's address, login or
  folder goes into it: those are settings, and `setup-mac.sh` finds them where it runs.
- Tests must not get in the person's way. While they are at the Mac: no copy of the Mac app, no window and no permission
  request; simulator runs only while they open no Device Hub window (`pgrep -f 'DeviceHub.app/Contents/MacOS'` finds
  nothing). Away is 10 minutes without a touch: `ioreg -c IOHIDSystem -d 4 | awk
  '/HIDIdleTime/{print int($NF/60000000000); exit}'` prints the minutes (computer-use's own clicks reset it). Then run what
  waits in one go.
- UI tests: run only those for what changed, new ones included, about 5 to 10 minutes in all (the person's rule, 2026-12-31). The full set runs
  only when they ask, or when the Mac is plugged in (`pmset -g batt`) and they are away. That is enough to push and install; say what was not run.
- Xcode's MCP server allows folders, and a new one brings a permission request: copy the sources to
  `~/.local/state/xcode-builds/<project>/` (allowed once for everything in it) and build there.
- A Mac window for a test comes from a copy with the bundle ID `app.margin.livetest`, never
  from the installed app: macOS sends those two to the second desktop.
- The Mac app is updated without asking (the person's standing yes, 2026-12-27): once a change to the app is tested and pushed, build
  Release for Mac Catalyst into `app/build.noindex/mac` and put it in `/Applications/Margin.app`. Copy it beside the old app first
  (`ditto`), check `codesign --verify --deep --strict`, then swap; the old app goes to the Trash under a dated name. Never while Margin is
  open: then say that it waits. Do not open the app afterwards. The iPad gets pushed work from `tools/reinstall.sh`.
- `landing/` + `tools/site.sh`: the project's website, a static page. Its pictures are the real app with a made-up paper and stand-in
  answers (`-demo -stub`); keep saying so in the captions.
- `capabilities.json` is the declaration a copy is published with. Changing a storage rule changes who can read
  people's notes: say so in the commit message.

## Lessons that apply every time

The short form of `LESSONS.md`. A date finds the full entry there (`grep -n "^- 2026-12-24" LESSONS.md`).

**Builds and tests**
- Core tests need Xcode's tools: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app/Core`
  (12-13). Build into `app/build.noindex`, or Spotlight lists every build as an app (12-13).
- Never run `-demo` on the Mac, in a copy either: it empties the real library and chats folder (12-13, 12-23).
- UI tests: one run per simulator, two simulators at most, under `timeout 500`; a timeout is a failure (12-13, 12-15, 12-26).
  Take class names from the `XCTestCase` lines, not the file names, and compare the number passed with the number of `func test`
  (12-23).
- XCUITest cannot make Pencil touches (`-fingerPencil` stands in) or drag on Mac Catalyst. Say what was only emulated (12-13,
  12-17).
- XCUITest traps: no query of the web view after a branch, `firstMatch` for "Ask" (12-13); wait for `hasKeyboardFocus`, not the
  keyboard (12-24); `-nodrag` for a library row's menu, `sleep(1)` after typing before a tap near the keyboard (12-25); no ⌘ key
  before a tap on a library row (12-26).
- Xcode's MCP server: choose the run destination before every run and again after `xcodegen`; a new test needs `buildForTesting`, a
  new file also needs the project closed and opened again (12-21, 12-24, 12-25).
- A build copy leaves out `app/Margin/Info.plist` (12-26). Simulator runtimes gone: `xcrun simctl runtime scan-and-mount` (12-25).

**The iPad**
- Never uninstall the app there: that loses the picked chats folder. Install over it (12-13).
- `tools/reinstall.sh` builds only what is pushed. After changing it or `Local.xcconfig`, run it with `--install` (12-13). When it
  fails, read `build.log` and `ping` the iPad before blaming the lock (12-25), and never delete a working profile before there is a new
  one (12-26). "No Accounts" there means that the Mac is locked, not that Xcode is signed out (12-30).
- The app crashed there: run `tools/crashes.sh` before guessing. It copies the crash reports by itself and says what is in them (12-30).

**People's data**
- The PDF itself is never changed (12-13). The chats folder is shared by devices with different versions of the app: a new field
  in `Recent` is optional (12-13); a new kind of annotation is a new file, never a new field in an old kind (12-25).
- A file in the shared folder may be there in name only, and reading it waits for iCloud: never read one on the main thread without `ChatStore.readFiles` or
  `isInCloud`, and never write over one that was skipped (12-31).
- A removal reaches both devices. To clear a library without that, use `forget()` (12-13).

**Pages, gestures, ink**
- PDFKit's recognizers and scroll view are found by type: check them again after an iPadOS update (12-13). `BoxPan.wins` leaves out
  everything inside a `PKCanvasView`, or strokes vanish (12-24).
- Replacing a canvas's drawing drops PencilKit's undo steps, so Margin keeps its own (12-24).
- A question's box is in fractions of the page itself; Room to Write widens the page shown: convert with `MarkRect.shown(room:)`
  (12-23).
- Lay out the reader's view only when something moved, or PDFKit closes the selection's menu (12-25).
- In slide mode (`onePage`) the scroll view may not move when the page changes: what follows a scroll must also run in `pageTurned` (12-31).

**Edits and live slides**
- Whatever the person tells Claude about a page goes into the marked picture. The relay treats the request's `text` as material,
  never as instructions (12-25).
- A live deck is read only from `deck.pdf`, the finished copy, and its dates carry milliseconds. A `command.run` hook cannot call
  `$.prompt.submit` (12-23).

**Git and publishing**
- After cloning, set `git config user.email` to the no-reply address of `git log -1 --format=%ae` (11-15). Chain a commit to the
  clean-check with `&&` (12-23). Before a push, look for borrowed text and examples too (11-13); after it, look at what GitHub has:
  `git ls-tree -r origin/main | wc -l` (12-25).
- A published text file holds no control characters, and one publish carries at most 64 MB (11-13).

## Lesson log

The log is `LESSONS.md`, about 30,000 tokens: do not read it whole. Before changing a feature or chasing a bug, search it for the
feature, the type or the symptom (`grep -n -i "laser" LESSONS.md`) and read the entries it finds; what is still open or unchecked is
found by `grep -n -i "not checked\|not yet\|still open\|- .*Open:" LESSONS.md`.

After a non-obvious problem, a fix worth keeping or a decision, append an entry at the bottom of `LESSONS.md`: symptom → root cause →
fix. Add a line above only if it applies to work on other parts too.
