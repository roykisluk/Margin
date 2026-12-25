# Margin as an iPad + Mac app: design

Status: approved 2026-12-11. Nothing is built yet.

## Why

The web reader is slow to open on an iPad, forgets which PDF was open, and has to be put in full screen every time.
Wanted: Preview, plus a way to ask Claude about a selection. If it opens slower than Preview or feels worse to
scroll, it has failed, whatever else it does.

## What it does

    +--------------------------------------+---------------------+
    |  the PDF, full screen                | "where does rho     |
    |                                      |  come from?"        |
    |   ... the discount rate [rho] ...  1 |                     |
    |                 ( Ask Claude )       | rho = 1/beta - 1 .. |
    |                                      | [ask a follow-up  ] |
    +--------------------------------------+---------------------+
      the panel opens when you ask, and closes to give the page back

- **Open.** Starts on the library: every PDF opened, last opened first or by name, in folders, renamed as wanted
  (changed 2026-12-13; the file itself is never renamed or moved). Each PDF reopens at the same place. Other PDFs:
  "Open with Margin" in Files, Mail or the share sheet, or the system file picker.
- **Read.** Apple's PDF viewer (PDFKit): scroll, zoom, text selection, search, page thumbnails. Works offline.
- **Ask.** Select text, then tap the Ask Claude button that appears by it. For an equation or a figure, tap Box and
  draw around it.
- **Answer.** Streams into a side panel, with math. Any answer can be followed up or branched from, as in the web
  reader. Concise by default.
- **Come back.** A small number on the page marks each question; tap it to reopen the chat.

The PDF file itself is never changed.

## How

- **App.** One Swift app; the Mac version is built from the iPad code (Mac Catalyst). It supports only the system
  versions the two devices run, not older ones.
- **Chat panel.** A web view running the existing `tree.js` (the branching chat), with the Markdown and math
  libraries shipped inside the app, so nothing loads from the network.
- **Claude.** The app calls the Claude API directly with Opus 5.5. It sends what the web reader sends: the paper's
  text (up to 150,000 characters), the marked text, and a picture of the marked area, drawn from
  the PDF page itself at high resolution, so equations are read right.
  The paper's text is cached for an hour after each question, since questions while reading are minutes apart.
  Estimate: up to $0.35 for the first question on a long paper, about $0.03 for each one within the hour. The API key
  is typed once per device and kept in the Keychain.
- **Chats.** One small file per question, in a folder picked once on each device. Pick the same iCloud Drive folder on
  both and the chats are on both. A copy also stays inside the app, so a missing folder loses nothing. A PDF is recognised by its built-in ID (else by its contents), so renaming or moving
  it keeps its chats. A new version of a draft may count as a new PDF.
- **Library mirror** (added 2026-12-13, asked for by the person). The same folder also holds `library.json` (every
  paper's name, folder, pin and place, and the papers removed) and `PDFs/<pdfID>.pdf`, a copy of every PDF in the
  library. Each device merges the file into its own library paper by paper, the later change winning; a removal
  reaches the other device; a paper whose file is not on this device opens from the copy.
- **Failures.** No connection, no credit or a cut-off answer: the question and any partial answer stay, with Retry.
- **Public repository.** The Apple team ID, the app's bundle ID, device names and the reinstall job's paths stay in
  git-ignored files or outside the repository.
- **Weekly reinstall.** A daily job on the Mac rebuilds and reinstalls the app over Wi-Fi, and sends a notification
  when two days are left and it has not succeeded.

## Not in the first version

Highlighting and pen; margin notes and the PDF export with them; Python plots; importing old
chats; iPhone; the App Store.

## Approaches considered

| Approach | Why, or why not |
|---|---|
| **iPad + Mac app** (picked 2026-12-11) | The only one that opens PDFs from Files and scrolls like Preview |
| The web reader as a home-screen app | Reuses the most code, but cannot receive a PDF from Files or the share sheet |
| Fix the page on claude.ai | Cheapest, but stays slow and inside claude.ai |

## Margin and Carrel

Two projects (decided 2026-12-11). Margin is this app, for any PDF. Carrel stays the course companion on claude.ai and keeps its
built-in reader for slides. That reader gets fixes, not new features. The cost: two readers, so a change to the
prompt or to `tree.js` has to be copied by hand. The web reader stays here, up to date with Carrel's, until the app
works; then it goes and stays in this repository's history.

## Check first, on a real iPad, before building the rest

1. The picked folder is still readable after the app restarts and after a reinstall. If not: chats are kept inside the
   app, separately on each device.
2. The Ask Claude button follows a selection well. Apple's own pop-up menu may not accept an extra item in PDFs, so the
   design does not count on it. If not: a fixed button in the toolbar.
3. The unattended reinstall works with a free Apple account, with the iPad locked, and really renews the seven days. If not: by hand, or the
   paid account.

Automatic tests: saving and reloading chats, what is sent to Claude, reading the streamed answer.

## Needs

A Mac with Xcode, signed in to an Apple account; the iPad paired with it once by cable, with Developer Mode on; an API
key.
