# Margin — lesson log

The rules, and the lessons that apply every time, are in `AGENTS.md`.

Newest at the bottom. Each entry: symptom → root cause → fix.

- 2026-11-13. Symptom: the clean-check failed on the vendored `lib/pdf-lib.min.js` and `lib/fontkit.umd.min.js`.
  Root cause: a deny-list line matches part of "horizontal". Fix: an allow-list line for `[Hh]orizontal` beside the
  deny-list (outside the repository); no deny-list line was removed. Superseded by the next entry.
- 2026-11-13. Symptom: publishing a copy failed: "supporting file lib/fontkit.umd.min.js carries an ESC byte". Root
  cause: claude.ai refuses text files with raw control bytes; fontkit has 114 inside JS strings, pdf-lib one. The
  author's own copy was published before that check existed. Fix: the page loads both from jsDelivr at exact
  versions (pdf-lib 1.17.1, @pdf-lib/fontkit 1.1.1, byte-identical to the files it used), and `lib/` left the
  repository. Before publishing any other text file, check it for bytes 0x00-0x1F other than tab and newlines.
- 2026-11-13. Symptom: a full copy is 66.7 MB, over the 64 MB a single publish carries. Root cause: the host's
  per-publish limit. Fix: the README publishes in two steps to one URL, the numpy and matplotlib parts second.
- 2026-11-13. Every packed file is byte-identical to an upstream file: Pyodide 0.26.4 from jsDelivr, encoded as
  `json.dumps` of one-line standard base64, cut every 14,680,064 characters into `<name>.<i>.json`; the manifest is
  `json.dumps(..., indent=0, sort_keys=True)`; the font is `DejaVuSansCondensed.ttf` from DejaVu 2.37.
- 2026-11-13. Symptom: the history check flagged the `CLAUDE.md` import line as an e-mail address. Root cause: in a
  diff the line starts with a plus sign, which is a valid local part right before `@AGENTS.md`. Fix: `CLAUDE.md` puts
  a word before the import (`See @AGENTS.md`); never write the plus sign and the import side by side.
- 2026-11-13. Symptom: the clean-check passed, but a fresh read before the first push found the prompt's sample margin
  note was an equation copied from the author's own paper. Root cause: the deny-list catches names, paths and ids,
  not borrowed content. Fix: a textbook example (`ρ = 1/β − 1`), folded into the unpushed commit so history has no
  copy. Before a push, have a fresh reader look for borrowed text and examples too.
- 2026-11-15. Symptom: a fresh clone was about to commit under the machine's global e-mail, which is personal. Root
  cause: the history uses the GitHub no-reply address, set nowhere in the repository, and the built-in clean-check
  patterns let the commit author through (they read files, messages and diffs, not author fields). Fix: after cloning,
  `git config user.email` to the no-reply address the history uses (`git log -1 --format=%ae`). On a machine without
  the deny-list the clean-check warns and checks only its built-in patterns.
- 2026-11-24. The page can now run as a second page inside another artifact and open a PDF published beside it
  (`#file=…&name=…&page=…&back=…`, parsed by `parseOpenHash`; test: `node --test tools/open-hash.test.mjs`, which loads
  the function from between the `open-hash` marker comments, so keep them). Checked on claude.ai first with a
  two-page test artifact: a second HTML page gets `window.claude` and every declared capability, a `key=value` hash
  arrives when the main page navigates with `location.assign`, and a link back to `index.html` works. An `<iframe>` of
  the second page got `window.claude` but saved nothing to the database in the 8 seconds watched; not looked into.
  Such a paper has `file` instead of `assetId` in its `papers` document, and its id is made from the path, so opening
  it again finds the same notes.
- 2026-12-03. Carrel became one page that shows PDFs in place, so the reader had to mount inside another page. The
  script moved from `index.html` into `reader.js` (`MarginReader.mount(element, options)`), its DOM looked up inside
  the element (`data-r` names, not page-wide ids: Carrel also has an `#app`), its styles scoped under `.mr` (colours set
  on `.mr`, not `:root`), its page-wide listeners limited to clicks inside it, and its narrow layout switched by the
  element's width, not the window's. `index.html` is now a thin page; `parseOpenHash` and its markers live in
  `reader.js`. Behaviour unchanged, checked in a local preview: open by address, box + ask, margin note and its
  editor, export, edit mode. Python plots were not run locally (the packed files are not in git).
- 2026-12-03 — Concise is the default. Symptom: answers came long unless the box was ticked. Cause: `mq.concise`
  defaulted to off, and a stored "off" would keep it off even after a default change. Fix: the setting moved to a
  new key, `mq.concise2`, which defaults to on. A page that embeds the reader can hide the reader's name with
  `.brand { display: none }` (Carrel does); the reader itself is unchanged there.
- 2026-12-11. Symptom: on an iPad two fingers on a page drew boxes and never scrolled. Root cause: `.overlay` has
  `touch-action: none` (one finger draws), so the browser never scrolls there, and the first finger of any gesture
  started a box, closed the open cards and dropped a half-typed question. Fix: `reader.js` scrolls and pinches by hand
  from touch events on the viewer; a second finger cancels the box; for touch, cards and the composer close when the
  finger lifts, not when it lands. Also, a page zoomed wider than the view had its left side out of reach (a centred
  flex child overflows both ways): `.pages` is now `max-content` wide. Checked with synthetic touches in headless
  Chrome at iPad size, not on a real iPad. No momentum after the fingers lift.
- 2026-12-11. Decision: Margin and Carrel are two projects again, eight days after the fold. Why: the app is written in
  Swift, runs outside claude.ai and keeps its chats in files, so it shares only `tree.js` and the prompt with Carrel.
  Carrel keeps its own copy of the reader for course slides, with fixes but no new features.
- 2026-12-13. Symptom: `swift test` for `app/Core` failed with only the Command Line Tools ("unable to resolve module
  dependency: 'XCTest'"; Swift Testing's macros missing too). Root cause: the tools ship no test frameworks. Fix: run it
  with Xcode, `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app/Core` (no sudo
  needed to switch). Tasks 2-4 of the plan pass (19 tests; the real-API one skips without `MARGIN_KEY`). The request
  shape (API version 2026-10-21, `output_config.effort`, `fallbacks: "default"` with the server-side-fallback beta,
  1-hour cache) was checked against the API docs that day, not yet against the live API.
- 2026-12-13. First install on the iPad (free Apple account, iPadOS 27.2.1). The team can only be picked in Xcode's
  Signing & Capabilities (no team exists until then); its ID then goes into the git-ignored `app/Local.xcconfig`, which
  also holds a bundle ID with a random suffix (free accounts need one nobody else has used). `xcodebuild
  -allowProvisioningUpdates` then signs; the profile it made expires 7 days later. The first launch is refused
  ("profile has not been explicitly trusted") until the person trusts the developer on the iPad: Settings > General >
  VPN & Device Management.
- 2026-12-13. Symptom: on the iPad the Ask Claude button sat under Apple's selection menu (Copy, Look Up...). Root
  cause: the button went above the selection, where iPadOS puts that menu. Fix: no floating button; `ReaderController`
  overrides `buildMenu(with:)` and, for `builder.system == .context`, puts Ask Claude first in Apple's own menu. PDFKit's
  selection menu takes the item on iPadOS 27.2 (the design feared it might not); Copy and Look Up stay. Checked in the
  simulator by a UI test, not yet on the iPad.
- 2026-12-13. Decision, touch model: a finger works as in Preview (scroll, select); the Pencil always draws a box (its
  type is removed from PDFKit's scroll view's pan); the Box button lets one finger draw the next box while two fingers
  scroll and pinch (the scroll view's pan then needs 2 touches), and turns itself off after a box. Under 8 points wide
  or high is a slip: nothing happens and Box stays on. A box and the menu item both make a `Question` (MarkRect in
  fractions of the page as shown), shown for now with its cropped picture. PDFKit's scroll view is found by type
  (`ponytail:` comment): recheck after iPadOS updates. The Pencil part is untested: XCUITest cannot make stylus touches.
- 2026-12-13. Symptom: boxes came out about 14 points short at the corner where the drag began. Root cause: a pan
  begins only after some movement, and its location and translation then count from there. Fix: `BoxPan` keeps the
  point where the touch landed (`touchesBegan`).
- 2026-12-13. UI tests: target `MarginUITests` (`app/UITests`), run with `xcodebuild ... -destination "id=<iPad
  simulator>" test` and Xcode's `DEVELOPER_DIR`; screenshots come out with `xcrun xcresulttool export attachments`.
  The app's `-demo` launch argument (Debug only) opens a generated PDF with a red square in the middle of each page,
  page 2 turned 90 degrees; `-turned` scrolls to it, after a delay (`go(to:)` before the first layout is ignored). The
  first run asks the Mac to let SimulatorTrampoline read the Downloads folder: allow it, or the app cannot launch.
- 2026-12-13. The app icon is drawn by `tools/icon.swift` (a page, one passage boxed, its mark in the margin) into
  `app/Margin/Assets.xcassets/AppIcon.appiconset/icon.png`, one 1024-point universal image; edit the script, not the PNG.
  A freshly booted simulator draws every home-screen icon blank for a while: check the build with `xcrun assetutil
  --info Assets.car` instead.
- 2026-12-13. Folder check, automated: each launch writes to the picked folder silently and appends the result to
  `Documents/folder-check.log`, read with `xcrun devicectl device copy from --domain-type appDataContainer
  --domain-identifier <bundle ID> --source Documents/folder-check.log`. Reinstall over the app with `devicectl device
  install` (never uninstall: that loses the bookmark). `devicectl device process launch` is refused while the iPad is
  locked ("could not be unlocked"), so someone has to open the app once after a reinstall.
- 2026-12-13. Checked on the iPad (iPadOS 27.2.1): Ask Claude shows first in the selection menu, uncovered; a Pencil
  drag draws a box and does not scroll; a finger scrolls and selects; with Box on, one finger draws and two scroll and
  pinch; the icon shows. A Pencil held still before dragging selects text (PDFKit's long press still takes the
  Pencil). Kept on purpose: the person likes having both with the Pencil.
- 2026-12-13. Folder check, reinstall half: passed. After `devicectl device install` over the app, the first launch
  wrote into the picked iCloud Drive folder with no question to the person. The restart half is still open: "swipe
  it closed and open it again" gave no second launch in the log (the app was resumed, not started), and
  `devicectl device process launch --terminate-existing` is refused while the iPad is locked (`RequestDenied`).
- 2026-12-13. Folder check, restart half: passed. After the app was closed in the app switcher and opened again, it
  wrote into the folder again (3 check files, no question). So Task 1 check 1 holds: a picked iCloud Drive folder,
  kept as `bookmarkData()` in UserDefaults, survives restarts and reinstalls over the app. The check code, its button
  and its log are gone; the iPad still holds the bookmark under `chatsFolderBookmark`, which Settings (Task 7) can
  reuse. Check 3 (the unattended weekly reinstall) is still to do, in Task 9.
- 2026-12-13. Task 5 steps 0-3 (reading). `Recent` got an `id` field the plan did not have: the PDF's `pdfID`, so a
  Mail copy and the same file in Files are one entry with one place, and a second copy of a PDF replaces the first in
  Documents. Every way in goes through `open(_:inPlace:)`; an in-place file keeps its security-scoped access while it
  is shown (PDFKit reads pages lazily) and is read through `NSFileCoordinator` off the main thread.
- 2026-12-13. Symptom: the place came back wrong after a relaunch (a page or two off, or clamped at the end). Root
  cause: `currentDestination` gave a point near the bottom of the view, while `go(to: PDFDestination)` puts its point at
  the top, so the two don't round-trip. Fix: `place()` measures the page under the top of the safe area from the
  page's frame (`convert(page.bounds, from: page)`), in page points as shown; `restore` goes to the page, then moves
  PDFKit's scroll view by the difference. A new PDF goes through the same path with y 0, which also keeps page 1 from
  starting under the bar (the document is now set after the first layout, since it loads off the main thread).
- 2026-12-13. Symptom: in Box mode, a slip (a 30 x 4 point drag) hid the bars and the Box button with them. Root
  cause: the bars' tap recognizer took it as a tap. Fix: no bar toggling in Box mode.
- 2026-12-13. UI tests for reading (`ReadingTests`): relaunch keeps page, height and zoom; tap hides and shows the
  bars, the tap that clears a selection doesn't; a password PDF asks and opens; a deleted file says so. Launch flags
  (Debug): `-demo` empties Recents and Documents, then opens the generated PDF as a copy handed over (the Mail path);
  `-zoom` zooms in (XCUITest's `pinch` did not zoom PDFKit in the simulator); `-locked` needs the password "margin"
  (made with `UIGraphicsPDFRendererFormat.documentInfo`; written as the renderer made it, since
  `dataRepresentation()` of a locked document is no use); `-gone` deletes the last PDF's own copy first. The place is
  read from a nearly transparent label, `place` ("page y scale"), in Debug builds only.
- 2026-12-13. Symptom: a double tap (PDFKit's zoom) also hid the bars. Root cause: the bars' single tap fired on the
  first tap. Fix: it waits for PDFKit's double-tap recognizers to fail, found by type in PDFView's views
  (`ponytail:`; `testDoubleTapKeepsBars` catches a change). A PDF with no ID of its own is now hashed off the main
  thread. For timings on the iPad, install a Release build (`-configuration Release`; free-account signing takes it):
  Debug also updates the test label on every scroll frame.
- 2026-12-13. Decision: a password-protected PDF asks for its password again after every restart. The password is
  not saved (that would mean the Keychain, more code for a rare case). Agreed by the person.
- 2026-12-13. Decision: the app starts on a library, not on the last PDF (asked for by the person). `Recents` is the
  library: no 20-entry cap, every PDF opened, with a `folder` label; sorted by last opened (default) or name, saved
  under `libraryByName`. Rename and folders are labels inside the app, never the file: in-place files live in the
  person's own Files folders, and the design promises the PDF is never changed. A folder exists while it holds a
  paper (made from Move to > New Folder…), one level deep. `opened()` keeps the name and folder, so the same PDF coming
  again from Mail keeps them. Removing a Mail copy deletes Margin's copy, after asking. UI test: `LibraryTests`.
- 2026-12-13. Asking now works end to end through a relay: a Messages API endpoint that runs `claude -p` on a Claude
  subscription (a separate tool, ClaudeRelay, kept outside this repository). The app reads its address from
  `MARGIN_RELAY` in the git-ignored `Local.xcconfig` (write `https:/$()/host`: `//` starts a comment there) and sends
  it the same request as the API; `ask(body:key:base:)` takes the base URL. For now the Ask sheet takes a question and
  shows the answer as plain text (no chat panel yet). Checked: `testRealFollowUpUsesCache` with `MARGIN_KEY=relay
  MARGIN_URL=<relay>` passes (the follow-up reads the cache), and `MarkingTests.testAskThroughRelay` asks from the
  simulator and gets an answer. The direct API is still untested (no key). The app may not sign in with a claude.ai
  account itself: Anthropic does not allow third-party apps to offer claude.ai login.
- 2026-12-13. Questions are saved (plan step "save questions"): `ChatStore` in `Application Support/Chats` (not
  Documents: `-demo` empties Documents, and the library's copies live there; `-demo` now empties Chats too). The
  question with its user turn is saved when Ask is tapped, the answer about once a second while it streams with
  `incomplete: true`, then finished. Turn ids are `Question.newID()`; the PDF key is taken when asking, never read
  again while streaming (leaving the reader clears `current`). The stand-in sheet asks once: a second ask would have
  rewritten the same question's turns. Checked: after `testAskThroughRelay` the file holds both turns, linked; killing
  the app with `simctl terminate` mid-answer left the partial answer marked incomplete.
- 2026-12-13. Marks (Task 6 Step 3): `PageMarks`, a `PDFPageOverlayViewProvider`. Each overlay is in page points of
  the page *unturned*, and PDFKit turns the overlay itself for a turned page (a 90-degree transform on page 2 of the
  demo); a `canvas` subview turns it back, so marks are laid out in `MarkRect` fractions as shown and numbers stay
  upright. The overlay is also scaled with the page, so outline and tab are drawn at 1 / `scaleFactor` (updated on
  `PDFViewScaleChanged`) to stay 2 and 20 points on screen. PDFKit hides the overlay's views from accessibility (a mark
  marked as a button never showed up in XCUITest), so the tests read a Debug probe, `marks`, whose label is computed
  when asked: one "x y w h [open]" line per mark. `-mark` seeds two questions (page 1's red square; page 2's top left).
  `MarksTests` checks: a tap reopens the question and the mark is "open" until the sheet goes; zoom doubles it;
  landscape keeps its shape and place; the turned page; selection and the bars' tap beside a mark. The PDF's
  modification time stayed at its launch time while chats were written. Not yet checked on the iPad.
- 2026-12-13. Sidebar (Task 7 Step 0b): `Sidebar`, a plain table on the left (300 points, hidden at first, the list
  button beside Back shows it; the page keeps its place). Rows as in the web reader's list: by page, then down the
  page; the mark's number (SF Symbol `N.square.fill`, so up to 50 on a page), the page, the question's first line.
  Tapping a row goes to the page and opens the question. The Debug `place` label can lag after `go(to:)` (it updates
  from the scroll view's offset), so `SidebarTests` checks where page 2's mark is instead.
- 2026-12-13. Symptom: a slow drag that started on a mark did not scroll (`testTouchesOnMark`). Root cause: `Mark` was a
  `UIControl`, and a scroll view does not take over a touch that began on a control and rested before moving. Fix:
  `Mark` is a plain view with a tap recognizer. Also: when a UI test assertion fails, XCTest sometimes hangs for good
  while symbolicating the failure (the runner sat idle 20 minutes, sampled in
  `XCTInProcessSymbolicationService`); run UI tests under `timeout 500` and treat a timeout as a failure.
  `testAskThroughRelay` had failed that way: the answer said "rate of time preference", not "discount"; it now checks
  for "rho".
- 2026-12-13. Chat panel (Task 7 Steps 0-2). `ChatPanel` is a WKWebView loaded once with `panel.html` (tree.js from the
  repository root, `panel.js`, marked, DOMPurify, MathJax `tex-svg-full`, all flat in the app bundle), kept as a child
  column or moved into a sheet in compact width. Swift calls `panel.show/stream/error` with `callAsyncJavaScript` and
  JSON text; the page posts ask/retry/stop/delete/close. A content rule list blocks every load but `file:`; links open
  in the browser (neither checked by a test). While an answer is written its reply is left out of `show`'s turns, or
  tree.js would draw it as finished with no Stop. Stop cancels the Task, which ends the stream's loop without
  throwing, so `incomplete` is cleared only if `!Task.isCancelled`. Retry reuses the partial answer's id, so follow-ups
  asked from it keep their parent. The old Ask sheet and its `textViews["answer"]` are gone; tests read the Debug
  probes `question` (in the panel) and `answer` ("writing", or the newest saved answer).
- 2026-12-13. Symptom: the clean-check flagged MathJax's `tex-svg-full.js` (font path data matched a deny-list line).
  Fix: the three web libraries are not in git; `tools/web-libs.sh` fetches them at pinned versions into the ignored
  `app/Margin/Web/lib/` and checks `tools/web-libs.sha256`; `project.yml` runs it as `preGenCommand`. `tex-svg-full`
  rather than `tex-svg`, so TeX extensions (`\boldsymbol`…) never try to autoload from the network.
- 2026-12-13. tree.js's Ask button is `type="button"` with no handler, so only Enter sends a question (in Carrel too).
  `panel.js` works around it (a capture-phase click calls `requestSubmit`) and fills an empty first question with
  "Explain this in plain words"; tree.js is unchanged. Fix it in Carrel when convenient, then drop the workaround.
- 2026-12-13. Symptom: a UI test hung for good on any query of the web view once it held tree.js's `<details>` branch
  rows (iOS 27.2 simulator). Fix: `PanelTests` reads nothing from the web view after branching; the screenshot shows
  it. Also: with two ask boxes open, `buttons["Ask"]` matches twice and XCTest hangs on the failure; use `firstMatch`.
  `PanelTests` answers through the Debug `-stub` launch flag (`StubAnswers`, a URLProtocol; `-offline` fails the
  first ask), so Stop, Retry and offline run without the relay. "In full" asks "Answer in full this time: the whole
  argument, step by step." (wording chosen here; the plan named only the button).
- 2026-12-13. Symptom (found in review, before use): a Retry that failed lost the partial answer it was to replace, and
  follow-ups asked from it lost their parent. Root cause: `retry` removed the old turn before the new one had text.
  Fix: `Run.previous` is saved in its place until the new reply has text. Test: `testFailedRetryKeepsPartial`
  (`-offline2` fails the second ask). The branch test reads the saved turns through the Debug probe `branches`.
- 2026-12-13. Settings (Task 7 Step 3), the chats folder only: the library's gear menu has "Chats Folder…" (subtitle:
  the folder's name, "on this device only" or "not found"), a folder picker. `ReaderController.share` keeps the folder
  as `bookmarkData()` under `chatsFolderBookmark` (the key the iPad already holds from the folder check) and rebuilds
  `store` with it as `shared`; at launch `shared` resolves the bookmark and holds the security-scoped access while the
  app runs (`ChatStore` itself never asks for access). No API key setting: asking goes through the relay. `-demo` never
  uses a picked folder; `-shared` gives a fresh one where "another device" saved a question (`SharedTests`: its mark
  shows, and still shows after a relaunch with no shared folder, so it was copied into the app's own folder; the test
  fails when the folder is not passed). Open, for the iPad and Mac: (a) `store.load` runs on the main thread and
  coordinated reads of iCloud may stall while files download: time it on a Release build; (b) iCloud may list the
  other device's files as `.<id>.json.icloud` placeholders, which `read` skips (`pathExtension == "json"`), and `load`
  would then write this device's older copy beside the placeholder: look at the raw listing on the two-device check
  and, if they appear, `startDownloadingUbiquitousItem` them and skip those ids; (c) a question reaches the shared
  folder when its PDF is next opened (the copy happens in `load`); (d) the picked iPad folder still holds the folder
  check's `margin-check-*.txt` files.
- 2026-12-13. Task 8 Step 1, the Mac: `xcodebuild ... -destination 'platform=macOS,variant=Mac Catalyst' -configuration
  Release -allowProvisioningUpdates -derivedDataPath app/build build` succeeds, signed with the team from
  `Local.xcconfig`, and the app starts (opened in the background, then quit). The Keychain question of the plan no
  longer arises (no API key). Not yet copied to Applications, and Step 2's checks need the person.
- 2026-12-13. Decision (approved by the person): "In full" keeps its wording, and the sidebar and the panel take turns
  where both would leave under 420 points of PDF (the one opened last stays; nothing floats over the page).
- 2026-12-13. Wireless install, first try: failed. With the iPad paired (`manualPairing`, transport wired) and then
  unplugged, same Wi-Fi, `devicectl list devices` showed it `unavailable` for the 2 minutes watched, so no install was
  tried. Nothing was changed in Xcode before unplugging (its Devices window was not opened). Cause not known.
- 2026-12-13. Wireless install, second try: failed again. Xcode 27.2 has no Devices window and no "Connect via network"
  setting (devices are in a separate app, Device Hub, whose only network item is File > Pair Nearby Device…). With the
  cable out, the iPad unlocked and both on the same Wi-Fi, `devicectl list devices` showed it `unavailable` for 5
  minutes. On that network a Bonjour browse (`dns-sd -B _remotepairing._tcp`, `_apple-mobdev2._tcp`,
  `_companion-link._tcp`) found no other device, only the Mac itself, so the Mac could not see the iPad there at all.
  Not yet tried: a home network, and Pair Nearby Device…. Installing with the cable works (about 1 s).
- 2026-12-13. Why the iPad was not seen on that network: Tailscale reached it directly (`tailscale ping`), and the
  address it came from was on a different subnet of the same network than the Mac, so Bonjour (link-local) never
  crosses between them. Tailscale itself cannot carry the install: `devicectl` finds devices only through Bonjour, and
  `devicectl manage pair` takes only a device "discovered by CoreDevice", with no connect-by-address option. A
  third-party route (pymobiledevice3's network tunnel) was not tried.
- 2026-12-13. Task 9, the weekly reinstall: `tools/reinstall.sh`, run daily at 11:00 by a launchd agent. Symptom: the
  job, run from the repository, failed with "Operation not permitted" (exit 126). Root cause: launchd's processes may
  not read the Downloads folder (macOS privacy), where the repository lives. Fix: `reinstall.sh --install` copies the
  script, `app/Local.xcconfig` and a clone of the repository (from GitHub, so only pushed work is built) to
  `~/.local/state/margin/`, and the job runs that copy; run `--install` again after changing either file. Checked
  through launchd: iPad away, it fails quietly (6 days left); iPad on the cable, it built main and installed (exit
  0). With the expiry set to tomorrow and the iPad away, the notification showed on screen (confirmed by the person). Not
  yet exercised: the branch that deletes a profile with under 6 days left and builds again.
- 2026-12-13. The sidebar closes when swiped to the left, or on a tap (finger) or click (pointer) on the page; that
  tap then leaves the bars alone. Asked for by the person. Test: `SidebarTests.testSidebarCloses`. A trackpad's
  two-finger swipe does not close it (a swipe recognizer sees only touches).
- 2026-12-13. Symptom: Alfred (and Spotlight) listed seven "Margin" apps: every build product in `app/build`. Fix: the
  build folder is `app/build.noindex` (Spotlight skips a folder whose name ends in `.noindex`); use
  `-derivedDataPath app/build.noindex` everywhere. The installed copy is `/Applications/Margin.app`.
- 2026-12-13. Decision (asked for by the person): one column on the right holds this PDF's questions, and a question's
  chat slides in over the list ("‹ Questions" goes back). It opens with a swipe in from the right edge and follows the
  finger; a swipe to the right, a tap or click on the page, or the list button (now rightmost in the bar) closes it.
  The left edge stays iOS's swipe back to the library. One width, 38% of the window; it sits beside the page, which
  narrows once when the column is in (during a drag the column lies over the page: reflowing PDFKit on every frame
  would stutter); in compact width it covers the page. This replaces the left sidebar, the right chat column, the
  compact-width sheet and the 420-point rule. The column's pans make the page's and the list's own pans wait for them
  to fail (`shouldBeRequiredToFailBy`), and begin only for a horizontal drag. Test: `testColumnSwipesAndCloses` (an
  XCUITest drag from x 0.999 counts as an edge swipe). One full run stalled 250 s inside XCUITest before a drag and then
  failed on a screenshot timeout; the same tests alone and a second full run passed (27 of 27).
- 2026-12-13. Wireless install works: on a network where the two see each other (here a phone's hotspot), Bonjour
  showed the iPad, `devicectl list devices` said `available`, and the first `devicectl` call to it connected it
  (`Transport Type: localNetwork`). The launchd job then built main and installed it over Wi-Fi (exit 0). The job now
  accepts `available` as well as `connected`. So the weekly reinstall needs the iPad on the cable or on such a
  network once a week; the earlier failures were the other network's subnets, not the setup.
- 2026-12-13. The iPad checklist passed, as reported by the person (Task 6 Step 4 and Task 7 Step 4): the chats
  folder in the gear menu; select and ask, an equation drawn as maths, a branch, "Ask about this" in an answer, a link
  opening in the browser; flight mode then Retry; closing the app mid-answer keeps the partial answer with Retry;
  marks through zoom and rotation, selecting beside a mark, a slow drag starting on a mark; the column; a narrow
  window; the shared folder's files, with nothing reported as slow. Xcode itself need not be open: every build and
  install runs from the command line.
- 2026-12-13. Symptom: on the Mac, Box seemed to do nothing: a click and drag selected text. Root cause: on Mac
  Catalyst PDFKit's text selection (UITextInteraction's recognizers on `PDFDocumentView`) took the mouse drag before
  the box pan. Fix: `BoxPan.wins` (the finger pan only) makes every recognizer inside the PDF view except the scroll
  view's own wait for the box pan to fail (`shouldBeRequiredToFail(by:)`). On the Mac, Box is on at launch and stays
  on after a box (asked for by the person): click and drag draws, the trackpad or wheel scrolls; Box off gives back
  click and drag to select. A click on the page still closes the column in Box mode. Box now has an icon
  (`square.dashed`). Checked with real mouse events (cmux-cua): drag draws and opens the chat, a second drag draws
  again, the wheel scrolls in Box mode, Box off selects text. XCUITest on Mac Catalyst cannot check this: its
  `press(forDuration:thenDragTo:)` reached the app as no touch at all; `tap()` on the old title-only Box did nothing,
  `click()` on the icon one worked (not sorted out which change mattered). cmux-cua clicks on the toolbar were
  unreliable too, while its drags on the page always landed. Logging from the app: `Logger().notice("\(s, privacy: .public)")` read with `/usr/bin/log show`
  (zsh has its own `log` builtin); `NSLog` from a Catalyst app launched by `open` did not show up.
- 2026-12-13. Library pins (asked for by the person): Pin / Unpin in a paper's menu; pinned papers come first, above
  the folders, in either sort, with a pin at the right of the row. `Recent.pinned` is a `Bool?` so data saved before
  it still decodes; `opened()` keeps it. Papers only: a folder is a label on its papers and has nowhere to keep a pin.
  Test: `LibraryTests.testPin`. In the same run `ReadingTests.testRelaunchKeepsPlace` failed ("0 -0 0.00", a y just
  under 0, where "0 0 0.00" is expected) on the iPad Pro 13-inch (M5) simulator, and fails the same way without these
  changes: open, not looked into.
- 2026-12-13. Library mirror (asked for by the person, who chose: every PDF copied, place synced, removals on both).
  The chats folder also holds `library.json` and `PDFs/<pdfID>.pdf`. `Recents.sync()` reads the file through a
  coordinator, merges (`Recents.merge`: per paper the later `changedAt` wins, this device keeps its own `bookmark` and
  `ownFile`, which the file leaves out; a removal is kept as id and time in `removed`, and drops a paper changed
  before it) and writes both. It runs on every library reload, when the app goes to the background, and after a
  folder is picked; not while reading, so a place reaches the other device once this one goes back to the library or
  to the background. `ReaderController.mirror` writes a PDF's copy once, after it opens; `mirrorAll` copies the rest
  at launch and when a folder is picked. `open(_ r:)` falls back to the copy (or iCloud's `.<name>.icloud`
  placeholder; a coordinated read downloads it); a failure there removes nothing, and a paper with no file here and
  no copy yet says so instead of being removed (a removal would reach both devices). Tests: `RecentsTests` (two
  `Recents` on one temporary folder), `SharedTests.testPaperFromSharedFolder` (`-shared` now also writes "From the
  iPad", another device's paper, with its copy). Danger found on the way: the Mac's Debug UI tests share the real
  Mac app's settings (same bundle ID, no sandbox), so `-demo` empties the real library there. It now does so with
  `forget()`, which notes no removals; `remove` in a loop would have removed every paper on both devices at the next
  normal launch. The mirror is set only after `demo()` returns false. Not yet tried on the two devices: whether a
  coordinated read of the other device's `library.json` or a placeholder PDF downloads it from a picked iCloud Drive
  folder, and how long `sync()` holds the main thread there.
- 2026-12-14. Three hooks for Carrel's app, which compiles this app's Swift files around its own first screen.
  `SceneDelegate` is no longer `final` and builds `nav` on `home()` (Carrel overrides it). `ReaderController.adjust`
  changes the entry of the next PDF opened before it is shown (Carrel opens a lecture at a slide's page); `load` takes
  it and clears it at its start, so a failed open (missing file, cancelled password) does not carry it over to the
  next PDF. The library's Remove alert names the app from `CFBundleDisplayName`. Behaviour of Margin itself unchanged.
- 2026-12-15. Symptom (on the iPad): "jumps when scrolling a PDF", and a finger drag down also moved the page sideways.
  Found with a Debug logger of the scroll view's offset (removed after) and XCUITest drags, iPadOS 27.2 simulators. (1)
  Root cause of the big jumps: the hidden Pages strip (`PDFThumbnailView`) was tied to the PDF view from the start, and
  its layout called `PDFIconsView _updateScrubberForPageIndex:goToPage:`, which sent the PDF a page at a time, 4 to 6
  pages in 0.3 s, just after opening and in the middle of a drag (every such jump's stack went through it, with 40
  wide pages; not with the 3-page demo, nor 40 tall pages on an iPad Air 11). Fix: `showPages` ties the strip to the
  PDF only while it shows, and `show` closes it, so a strip left open does not move the next PDF. Test:
  `ReadingTests.testLongPDFStaysPut` (`-long`: 40 wide pages; it opened at "1 15" before the fix). Still open: opening
  the strip itself moves the PDF a page or more (`keepingPlace` around it did not help: the moves come in later
  layout passes). (2) A tap that hid or showed the bars moved the page by
  the bars' height (86 points): the PDF view lies under the bars, and the scroll view's offset followed its top
  inset. Fix: `holdY` keeps the offset for 0.5 s after the tap (clamped at the document's ends; at the very top it
  still moves). Also, a tap that stops a gliding scroll no longer toggles the bars (`shouldReceive`); untested, since
  XCUITest's tap comes too late to land in the glide. (3) PDFKit already sets `isDirectionalLockEnabled`; UIKit's lock
  held drags 20 degrees off vertical but not 30, on a page zoomed 5% past the width. At fit width the content is
  exactly as wide as the view in every simulator tried, and the iPad's saved places were at fit, so where the iPad's
  sideways room comes from is not known. Fix: `lockAxis` decides when a drag begins (more down than across, by its
  velocity; the translation is still zero then) and `keepAxes` holds x while tracking and gliding; a pinch drops the
  lock. The price: on a zoomed page, a drag that starts under 45 degrees from vertical stays vertical to its end, so
  a slanted pan has to start more across than down. Not tried on the Mac (trackpad scrolling goes through the same
  pan). Tests: `MarksTests.testBarsLeaveThePageStill`, `testSlantedDragScrollsOnlyVertically` (both fail without the
  fix).
- 2026-12-15. Annotation (plan `docs/plans/2026-12-15-annotation-plan.md`, Tasks 2-7). A Tools menu in the bar (Ask
  Box, Highlight, Pen, Eraser; four colours; a wide pen) sets what the Pencil and the Mac's mouse do; a finger scrolls
  and selects in every tool. `ToolHistory` (MarginCore) keeps the tool before, for the Pencil's double tap; a squeeze
  shows the four tools where the Pencil hovers. Highlights: "Highlight" beside "Ask Claude" in the selection menu, or a
  Pencil (Mac: mouse) drag over text; one `Highlight` per page, one `MarkRect` per line, drawn as `Shade` views
  (multiply blend) under the marks; a tap offers the other colours and Delete; the Eraser's drag deletes those it
  passes. Ink: a `PKCanvasView` per page inside the overlay's `canvas` (page points as shown, so zoom and turned pages
  work as for marks), interactive only in Pen and Eraser (`.pencilOnly` on the iPad, `.anyInput` on the Mac), saved per
  page 1 s after the last stroke (`PageMarks.flush()` also on leaving the reader, on another PDF and in the
  background); an erased page is saved as empty data. Stored by `AnnotationStore` under `Annotations/<pdfID>/` beside
  the chats and merged with the shared folder the same way. Debug probes `tool`, `highlights` ("x y w h colour
  page"), `ink` ("page strokes"); launch flags `-spanning` (a highlight from page 1 into page 2), `-ink` (a stroke on
  pages 1 and 2), `-clearink`; `-shared` now also seeds a highlight and ink. Tests: `AnnotationTests.swift` (tools,
  highlights, ink), `SharedTests.testAnnotationsFromSharedFolder`. Symptom on the way: the double tap hid the bars.
  Root cause: the bars' tap was found as the first PDF-view recognizer whose delegate is the reader, and `inkPan`
  (delegate set, so it runs alongside the canvas) came first. Fix: `barsTap` is kept as a property. Also: Carrel's own
  UI tests were running on the booted iPad Pro 11 simulator at the same time and broke this repository's taps
  ("Activation point invalid", the app put in the background); run on a simulator nobody else uses (here the iPad Air
  11). Ink sharpness when zoomed: setting the canvas's `contentScaleFactor` from the zoom made no measurable
  difference in a simulator screenshot (edge ramp unchanged), so it was left out. Only the iPad can confirm: Pencil ink
  and pressure, palm rejection, a Pencil drag highlighting, the Eraser on strokes and highlights, double tap and
  squeeze, a Pencil held still still selecting text in Ask Box, no scroll jumps with the canvases present, and whether
  ink is crisp enough zoomed in. Only the Mac can confirm: the mouse drawing in Pen, erasing in Eraser and highlighting
  in Highlight (XCUITest cannot drag there).
- 2026-12-15. Review fixes for annotation. (1) In Pen and Eraser a question's box takes no touches (`Mark` user
  interaction off while `PageMarks.pen` is set), so the Pencil writes over it; questions open from the column then
  (`AnnotationTests.testMarksIgnoreTouchesInPen`). (2) On the Mac the scroll pan needs two touches in every tool but
  Ask, as in Box mode, so a mouse drag annotates without also scrolling (untested: XCUITest cannot drag on Mac
  Catalyst). (3) Back from the background the open PDF's questions and annotations are read again
  (`reloadAnnotations`), so a stroke here does not save a stale page over ink the other device added meanwhile
  (untested). Trap met while testing: at the very top of a document hiding and showing the bars still moves the page by
  their height (known since `holdY`), so a test that taps a mark after toggling the bars must read its place again.
  Also: never start a second `xcodebuild test` on a simulator while another is running there, this session's own
  included; the two runs broke each other.
- 2026-12-17. Line guide (asked for by the person: "track the line I read, like a finger on a page"). `LineGuide`, a
  view over the PDF set from Tools > Line Guide: a look (Off, Ruler: a band on the line with a rule under it, Dim Around
  Line: the rest of the page dimmed) and a way to move (Drag It: drag the band; Follow the Pencil / the Mouse: it
  follows the hover, and stays put when the Pencil lifts). Both are the person's choice, kept in UserDefaults
  (`lineGuide`, `lineGuideFollow`). It snaps to the text line under the point (`PDFPage.selectionForLine(at:)`; a
  12-point band where there is no text or the "line" is over 40 points tall), keeps its line in page points, so it
  moves with scrolling and zoom. Only the band takes touches, and the PDF view's own recognizers wait for its drag.
  `-demo` turns it off. Test: `LineGuideTests` (drag moves it and not the page; a scroll carries it; Off hides it).
  Not yet seen on the iPad: Pencil hover, and how the two looks read on a real paper.
- 2026-12-17. Symptom: the annotation work never reached the iPad: the daily 11:00 run found it unreachable two days in
  a row, and nothing tried again. Fix (asked for by the person: "auto try next time"): launchd runs `reinstall.sh` every
  15 minutes; it fetches main and exits at once when the iPad already has it (`~/.local/state/margin/installed`) and
  the profile has 6 days or more, so a new push reaches the iPad the first time the Mac can see it. A failure is logged,
  and notified (2 days or less left), once a day per message (`failed`); the other tries are quiet.
- 2026-12-17. Pencil double tap and squeeze. Symptom (person): the squeeze showed a bare list of four tool names, and a
  picked tool seemed not to work. Root cause found: both gestures ignored Settings > Apple Pencil; with the default
  ("Switch between current tool and eraser") a double tap went to the tool before instead, so the Pencil then did
  something other than what the person expected. Fix: `pencil(_:at:)` follows `preferredTapAction` /
  `preferredSqueezeAction` (eraser and back, the tool before, or the palette; ignore and system shortcut do nothing), and
  the palette is `ToolPalette`, a popover where the Pencil hovers: the four tools (current one filled; a pick closes it),
  the colours, Wide, the line guide. A second squeeze closes it. Emulation for the UI tests (Debug): `-fingerPencil`
  makes a finger act as the Pencil (two fingers scroll); the buttons `squeeze`, `eraserTap`, `previousTap` do what each
  gesture would do with that setting. `ToolSwitchTests` drives every tool after a switch from another (Highlight after
  Ask and after Eraser, Pen after Highlight, Eraser after Pen, Ask after Pen) and found no tool that failed in
  emulation; real Pencil touches can still differ (PDFKit's text selection takes a Pencil differently from a finger).
  A box with Ask opens the chat; the question (and its mark) is saved only when it is asked, so test the `question`
  probe, not `marks`.
- 2026-12-17. Laser pointer (asked for by the person): `Tool.laser`, in the Tools menu and the palette. The Pencil (Mac:
  the mouse) shows a red glowing dot with a trail that fades in 0.5 s (`Laser`, a view over the reader that takes no
  touches); nothing is saved. Its pan `wins` on the iPad too, so a Pencil held still points instead of selecting text.
  Test: `ToolSwitchTests.testLaser` (Debug probe `laser`: how many times it moved). The palette is 480 points wide, so
  "Highlight" is not hyphenated with five tools in a row.
- 2026-12-19. The person's handwritten list of fixes, done in one session **with no Mac: nothing was compiled or run in
  a simulator**; only the panel's JavaScript was run (headless Chromium, with tree.js and with Carrel's older copy). The
  UI tests were updated for the new behaviour but have not run. Decisions and causes: (1) The chat has one ask box,
  docked at the bottom (`tree.js` `dock` option, off for Carrel's web page): it asks a follow-up to the newest answer;
  "Branch here" under another answer (or "New question" at the top) points it there, and a line over the box says so.
  The old layout put an ask box under the answer in focus, so asking about the box itself sat above the whole chat.
  Carrel's app bundles this panel with its own `reader/tree.js`, so `panel.js` keeps the old ask boxes and their
  workaround while `MarginTree.dock` is missing: copy `tree.js` to Carrel to give Carrel the new box. (2) Question
  numbers count through the whole document in reading order (page, down, across); the column's list is in the same
  order and draws its own badge (SF Symbols' numbered squares stop at 50). (3) Boxes and highlights take no touches; one
  tap recognizer on the PDF view (`pageTap`) finds what is under the tap. Before, a box took no touches in Pen and
  Eraser (by design) and a highlight under the ink canvas none either, which read as "tapping a box does nothing" and
  "a highlight can't be deleted". In Pen, a Pencil tap is ink, so only a finger opens a box there. PDFKit's own single
  taps wait for `pageTap` to fail (a box over a link). (4) Undo: the reader owns an `UndoManager` and each page's
  overlay returns it as its `undoManager`, so PencilKit's strokes and the highlights (`changeHighlights`) share one list
  (bar button; Redo on a long press). The Eraser deletes every highlight its path crosses (sampled between touches).
  (5) The column's width is the person's (grip on its left edge, 25-75%, kept); past 85% or a double tap on the grip
  or ⤢ in the chat, it covers the window. Chosen over a floating panel: a floating chat covers the page being asked
  about. (6) "Room to Write Beside Pages" (Tools) widens each page in memory (crop and media boxes, 30% each side), so
  the canvas, the boxes and the highlights grow with it; fractions and ink stay in the page's own terms, shifted only
  in `PageMarks.Overlay`. Writing outside the page is otherwise impossible: the overlay is the page's size and PDFKit's
  page view stops touches at its edge. (7) Ink was blurred because the canvas drew at page points and PDFKit magnified
  it; it is now drawn at the page's scale (`zoomScale`, as PencilKit's own zoom), capped at 2 for memory. (8) The app
  starts on the PDF opened last (`SceneDelegate.reopen`; Carrel's first screen is left alone; a launch-time failure
  goes back to the library and removes nothing). UI tests that need the library pass `-library`.
- 2026-12-20. The 2026-12-19 branch compiled at once on a Mac (iPad simulator, Carrel, Mac Catalyst Release) and passed
  `swift test` (39) and `tree.test.mjs` (11). UI tests found two things. (1) Symptom: `testTouchesOnMark` failed: a
  finger resting on a box, then dragging, no longer scrolled. Root cause: boxes took no touches (point 3 above), so the
  finger landed on PDFKit's page and its text selection took the resting touch (on bare page too, a rest then drag
  selects a word, as in Preview). Fix: a box takes touches again outside Pen and Eraser, still with no recognizer of
  its own; `pageTap` is let through on it (`shouldReceive`), so a tap opens it in every tool as before. A `markHold`
  that PDFKit's presses waited on did not help: the scroll pan never began either way. (2) Symptom: typing into the
  docked ask box failed in XCUITest ("no keyboard focus"). `box.tap()` brought up no keyboard, twice in a row, while a
  tap at the box's point did, and so did a real tap in the simulator. Fix in the tests (`PanelTests.type`,
  `testAskThroughRelay`): tap the point, wait for the keyboard. Seen, not fixed: while the keyboard is up the chat
  above the docked box goes blank (the web view scrolls its content out of sight). `LibraryTests.testRenameAndFolder
  SurviveRelaunch` passed, then failed three times in a row after the simulator's keyboard had been used by hand: the
  alert's Save tap did nothing; the same rename by hand works. Run UI tests throttled on a shared Mac: `taskpolicy -b
  nice -n 15`, `-jobs 2`, `-parallel-testing-enabled NO`, one simulator, one run at a time.
- 2026-12-21. Asking with a repository (asked for by the person: a page made in a repository needs its code to be
  explained). A paper's menu in the library has Repository: the names come from the relay (`GET /v1/repositories`,
  asked when the menu opens), the choice is `Recent.repository` (synced in `library.json`, shown in the row as "reads
  <name>") and goes with each question as the header `X-Relay-Repository`. The relay does the rest: it runs Claude
  inside its own clone with read-only tools, adds what Claude must know to the prompt and sends only the final answer, so
  `Request.swift` and the stream parser are unchanged, and the answer arrives at once instead of word by word (17-22 s
  when it searched). Names never go into this repository: they live on the relay's machine. Decision: Margin still
  opens only PDFs; an HTML page is printed to PDF by whatever builds it (headless Chrome, `<details>` opened first), as
  marks, ink and place all hang on PDF pages. Tests: `PanelTests.testRepository` (the stub knows "Model code"),
  `ClaudeStreamTests.testRepository`.
  Also: with Margin's and Carrel's projects both open in Xcode's MCP server, Carrel's build failed with "Missing package
  product 'MarginCore'"; closing Margin's and opening Carrel's again fixed it (a local package belongs to one at a time).
- 2026-12-21. Edit mode (asked for by the person: mark a document with the pen, and Claude changes its source), done **with no
  Mac: nothing was compiled**; only the syntax was parsed (tree-sitter), and the relay's half was run. Before relying on it:
  `swift test`, the UI tests (`EditTests` is new), Carrel's build (`Editor.swift` is a new file in `app/Margin`). How it
  works: the library's Edit a Document menu lists the Typst and LaTeX documents the relay may edit (its `RELAY_EDIT`
  folder; its README has the calls); the relay builds the PDF, so what is shown always matches the source. Such an entry has
  `Recent.document` and a `documentID` as its key, since a `pdfID` changes with every build; it is not mirrored to the
  shared folder (each device gets it from the relay). Decisions: (1) On a document all pen ink is marks for Claude, and the
  marks an edit acted on are erased with it. Strokes written meanwhile stay (`Editor.key`: a stroke's date and point count).
  (2) A page is sent 1 s after the middle of the view has moved on from the page it was on at the last stroke
  (`PendingMarks`), or on Send, or on going back to the library. Marks that led to nothing (unreadable, failed, no
  connection) stay and wait for a new stroke or Send, or they would go again at every page turn. (3) The new build is put in
  only when the Pencil has rested 1.5 s and nothing scrolls. An edit can add or remove a page, so ink, highlights,
  questions and the place move by `pageMap`. (4) Claude gets the whole page twice, without and with the marks, the room
  beside it included. (5) Edits are asked about, not streamed: they run on while the iPad sleeps. Undo of an edit is on the bar
  for 10 s and under a long press of Send; the ink's own Undo steps end when a new build comes in. Only the iPad can
  confirm: how well handwriting is read, whether the swap flickers, whether `creationDate` survives saving a drawing.
  Seen, not fixed: with Room to Write Beside Pages on, `start` crops the picture for a question from the widened page while
  the box is in fractions of the page itself, so Claude gets a picture of the wrong part.
- 2026-12-23. First Mac build of edit mode (the 2026-12-21 entry): nothing had to be fixed. It built without errors for the
  iPad simulator, iOS Release (unsigned) and Mac Catalyst (Debug and Release), and Carrel built against it. Passed:
  `swift test` (47, the real-API one skipped), the node tests (15), and every UI test (53, iPad Air 11-inch simulator, iOS
  27.2), two of them new: turning the page sends its marks without Send, and so does going back to the library, where the
  edit is finished (`testTurningThePageSends`, `testLeavingSends`). Checked by running `Editor.pictures` on the demo PDF:
  marks land where they were drawn, also on the turned page and in the room beside it; `Editor.key` (`creationDate` and
  point count) is unchanged after a drawing is saved and read three times. The relay answers `GET /v1/documents`; no real
  edit was sent. Left for the iPad: real handwriting being read, the wait and the flicker of the swap on a real document,
  the swap holding off under a real Pencil. The wrong crop with Room to Write Beside Pages on is still there (seen in the
  code, not reproduced).
- 2026-12-23. Symptom: a run of the UI tests "by class" (`-only-testing:MarginUITests/<file name>`) was all green with 14
  tests never run. Root cause: some files hold more than one class (`BoxTests` in `MarkingTests.swift`, `HighlightTests` and
  `InkTests` in `AnnotationTests.swift`, `SidebarTests` in `MarksTests.swift`). Fix: take the class names from the
  `XCTestCase` lines, and compare the number of passed tests with the number of `func test`. In parts, one after another,
  with `build-for-testing` once and then `test-without-building`, the whole set takes about 17 minutes.
- 2026-12-23. The Xcode MCP server's `RunCodeSnippet` fails with `Editor.swift` as its context ("missing return in instance
  method expected to return 'T'"): its instrumentation breaks `insist`'s endless loop, which compiles normally. Give it
  another file of the target (`PageMarks.swift` worked).
- 2026-12-23. Symptom: with Room to Write Beside Pages on, a question about a box sent Claude a picture of the wrong part of
  the page (noted on 12-21). Root cause: a question's box is in fractions of the page itself, while `crop` measures the page
  as shown, which the room widens. Fix: `MarkRect.shown(room:)` converts the box in `start`; saved boxes are unchanged. Test:
  `PaperTests.testCropWithRoom`, also on a turned page. `Editor.pictures` sends the whole shown page, so it was right already.
  With `main` merged in, everything passed again: `swift test` (47, one skipped), the simulator and Mac Catalyst builds,
  Carrel's build, and all 53 UI tests.
- 2026-12-23. Live slides (plan `docs/plans/2026-12-23-live-slides-plan.md`): on the Mac, a Typst deck is marked with one-key
  shapes and typed notes, and the Claude Code session open in its repository changes it. The two sides share a folder,
  `~/Library/Application Support/Margin/Live/<documentID of the main file's path>/` (formats: `Live.swift` in MarginCore; the
  other half: `plugin/`, tests `claude plugin test plugin`). Decisions: (1) typst writes `build.pdf` and the plugin renames a
  finished copy to `deck.pdf`, so Margin never reads half a build. (2) Dates carry milliseconds, as JavaScript writes them;
  Foundation's `.iso8601` strategy refuses those, so `LiveFolder` has its own. (3) A mark fails only when the turn it entered ends without an answer;
  one the session refused (after Escape a Stop stands until the person writes) stays waiting and is tried again. (4) Note and
  bubble are one card over the reader's view, not in the PDF view (its recognizers would take the touches) and not a popover
  (a build replaces the views it hangs on). (5) Every mark moves with its page, done ones too, for their dots.
- 2026-12-23. One real round on a copy of a real deck (153 pages, several files): six marks, seven messages with an Undo, all
  right, none lost, one with a new slide put in before the page in view. From Enter to the new PDF 3.5 to 7.8 s, median 6.1 s: the prompt reaches
  Claude after 0.3 to 1.8 s, Claude has changed the source 3 to 6 s after that, Typst takes 0.1 to 0.5 s, and Margin looks every
  0.3 s and reads 153 pages in 0.1 s. A question took 15 s to answer. Finding the source is a small part of Claude's few seconds, so a source-line lookup is not worth building.
- 2026-12-23. Symptom: the plugin's `/live` prompt never arrived. Root cause: a `command.run` hook may not call
  `$.prompt.submit` (its own turn would wait on it; the refusal shows only where the promise is caught). Fix: submit from
  `$.clock.after(100)`.
- 2026-12-23. XCUITest in the iPad simulator: `typeKey` with a letter reaches the app's key commands, and so does "\n" (with Shift
  too), but its `.return`, `.enter` and `.escape` keys reach nothing. `LiveTests` uses "\n" and a hidden button that runs the
  Esc command of whatever has the keys. Not checked by a tool: the real Esc key on the Mac.
- 2026-12-23. Checking the Mac app with real events without touching the real library: copy the Debug Catalyst build, give the
  copy another `CFBundleIdentifier`, sign it ad hoc (`codesign -f --deep -s -`), and seed its `recents` with `defaults write`.
  Never run `-demo` on the Mac, in a copy either: the chats folder is found by its path, so it would be emptied for real. A Debug
  build has hidden test buttons on the left edge (x under 120): start a drag right of them. Symptom found this way: on the
  Mac the bubble cut off the last line of an answer. Root cause: a text view's own height was taken before it had its width.
  Fix: `LiveCard` sets the height itself.
- 2026-12-23. Fixes after the review of live slides. (1) A build made while the deck was closed left marks, ink and place on the old
  page numbers: Margin keeps the pages it last showed in `shown.json` and moves everything over on opening (`catchUp`). (2) An
  answer could be filed under a message still on its way to Claude (`sending` beside `newest` in the plugin). (3) A reply typed
  and not sent comes back when its bubble opens again; a written note is sent on leaving the deck. (4) `livePageMap` compared the
  words of every pair of pages again and again; a footer with the slide number makes every later page a changed one, which took
  seconds on 150 pages. It also let "pair every page" beat matching text, so one slide in and another out left all pages in
  their old places. (5) Follow-ups carry the whole mark, since after `/clear` or a compaction the session has lost it. (6) On a
  Hebrew keyboard the shape letters type Hebrew: then the key's place counts (`liveShape(typed:key:)`), read in `pressesBegan`,
  since a `UIKeyCommand` knows only the letter. Checked on the Mac with the Hebrew layout on.
- 2026-12-23. The clean-check prints what it finds and exits 1: chain the commit to it with `&&`. A made-up home path in a test
  counts as one.
- 2026-12-24. Live slides, three gaps closed. (1) `/live stop` with marks at Claude ends live mode only when the turn that has them
  ends, so the last change is still built and shown; new marks are not taken meanwhile, and a second `/live stop` ends it at
  once. In the terminal the command, typed during a turn, runs only after it anyway. (2) A live deck with no build yet shows its
  error from `live.json` and opens by itself at its first build. (3) A mark that cannot be saved is kept for the whole app
  (`LiveDeck.unsaved`), tried again twice a second also with its deck closed; quitting Margin while the disk still refuses it
  loses it. Test trap: a stand-in folder left locked by a failed test makes the next launch's cleanup fail, so it is unlocked first.
- 2026-12-24. Symptom: `PanelTests.testAskFollowUpAndBranch` failed twice in a row ("keyboard" not there) after its simulator had been
  shut down and booted again, on the code that passed the day before too. Root cause: the simulator took the Mac's keyboard for a
  hardware one and showed only the small bar; the box had the cursor all along. Fix: the tests wait for `hasKeyboardFocus`.
- 2026-12-24. Symptom (person): "pen's marks disappear immediately". On the Mac, in an edit document, a stroke was drawn and gone a
  moment later, and it was not saved. Root cause: `inkPan`, which on the Mac keeps PDFKit's text selection from taking the mouse, makes
  other recognizers wait (`BoxPan.wins`); PencilKit's drawing recognizer sits on a view *inside* the canvas (`PKTiledCanvasView`), not
  on the canvas, so it waited too, and was cancelled when the pan began. Fix: `shouldBeRequiredToFail` leaves out everything inside a
  `PKCanvasView`. Test: `ToolSwitchTests.testStrokesStay` (`-fingerPencil` now takes the Mac's way). A race: computer-use's drag
  comes all at once and mostly kept its stroke; the bug showed only when a test copy held those events back and passed them on over
  a second (a local `NSEvent` monitor).
- 2026-12-24. The letters (`picks` in MarginCore) work in every PDF, so the reader takes the keys when it appears and after a drag on the
  page. A shape in a paper is one `PKStroke`. Symptom: a stroke written before a shape could not be undone. Root cause:
  PencilKit drops its undo steps when a canvas's drawing is replaced. Fix: Margin keeps the steps (`PageMarks.step`: the page's
  ink before); PencilKit's go to an undo manager that takes none. PencilKit's pen of width 2.5 makes points 3.16 wide.
- 2026-12-24. The cheat sheet (`CheatSheet`): "?" in both bars and the Help menu. A bar button with a nil target opened it on the iPad but
  not on the Mac: it calls the app delegate itself. ⌘? is the system's: it opens the Help menu, where the sheet is. ⌘C, ⌘F and ⌘G did nothing
  until something in the PDF was selected; the reader answers them now. `CheatSheetTests` presses every key the sheet lists. XCUITest's
  first ⌘ keys to an app it launched again never arrive, so those are pressed until they work.
- 2026-12-24. Xcode's MCP server: regenerating a project puts its run destination back to the default, so select it again *after*
  `xcodegen`, and check that a "Mac" run was one (the results name the device). UI tests on the Mac ask for "automation mode", which only
  the person can allow; computer-use on a copy needs one permission and works in the background.
- 2026-12-25. Text boxes (T, asked for by the person; `TextTool`). `LiveShape.text` is something else (Ask Claude on a selection) and
  is unchanged. Storage: `t-<id>.json` beside `h-` and `ink-`, merged the same way (`Kept`). Checked in every version since the store
  was written: it reads only names it knows and deletes no file there, so an older Margin shows no texts and harms none. A new kind of annotation can
  be added the same way; a new field in an old kind would be lost when an older version saves it. `x` is the side a text is
  read from, so Hebrew runs left from the click. The field lies over the reader's view, as a live mark's note does, with an undo
  manager of its own, or every letter would be a step in the PDF's Undo. In an edit document a text is a
  mark like the pen's (next entry). In UI tests a tap below y 0.7 hits the iPad's keyboard while something is typed.
- 2026-12-25. Symptom (person): in an edit document Claude answered that it could not tell what a loop meant, with the words typed right
  beside it. Root cause: `Editor.send` sent the ink only; a typed text was taken for a note of the person's own (a wrong decision of
  the same day). Fix: a page's texts are marks as its ink is: drawn on the marked picture as they look on the page, known by
  `Editor.key` (id, place, colour, words), gone once acted on. Not in the request's `text`: the relay puts that between `<page>` tags and
  tells Claude that the page's text is material, never instructions, and that what only the second picture has is the author's. So
  whatever the person says to Claude about a page has to be in that picture. Checked with the relay's own code on this Mac
  against a scratch repository (`RELAY_PORT`, `RELAY_EDIT`, `RELAY_BUILD`): a loop, a line and a typed text gave the right edit.
- 2026-12-25. Answering Claude about an edit (asked for by the person, with one sidebar for Claude). Each page sent is an `EditTalk`: its
  turns, and the marks last sent, since they leave the page after a done edit and a reply needs them. Kept as `e-<id>.json` beside
  the document's other marks, so it syncs and an older Margin skips it. The column lists the edits over the questions, and the chat panel
  shows one (`panel.show` with `edit: true`: one line of turns, no branches). `tree.js` is unchanged. A page sent again with
  some of the same marks goes on with its talk, if nothing had come of it.
  How a reply reaches Claude: written under the page in the marked picture (`EditTalk.soFar`), for the reason in the entry above. The relay
  needed no change. Checked with its own code and the real Claude in a scratch repository: bare loops got a question back, the
  reply then got the right edit, and so did a reply after a done edit, with the old marks drawn on a page that had changed.
  Closed during an edit: a person's turn has its request's id, so on opening, the relay is asked what became of it
  (`Round.request` nil); it remembers its last 200 edits until it restarts. The relay's repository is ClaudeRelay, next to this
  one; its `main` is what runs, so pull it before reading it.
  `-stub` works without `-demo` now, for UI tests that relaunch.
- 2026-12-25. Symptom: in the middle of a UI test run both iOS simulator runtimes were gone ("runtime is not available"; `simctl list
  runtimes` empty, no simulator to choose), some minutes after a restart for a macOS update. Cause: the simulators' disk service
  unmounted them; what asked it to is not known. Fix: with no simulator booted and no test running, `kill` the CoreSimulatorService
  process; it starts again and mounts them (`launchctl kickstart` did not find it). Until then run no test: the destinations left are
  the real iPad and the Mac.
  A UI test that needs an edit still under way starts the stub with `-slow`; two seconds were not enough on a busy Mac.
- 2026-12-25. Symptom: on the iPad with the keyboard on the screen the chat went blank and the ask box was cut off (seen on 12-20, not
  fixed then). Root cause: the web view kept its full height and scrolled itself to reach the box. Fix: the panel ends at
  `view.keyboardLayoutGuide`. Found by the column tests (`EditTests.column`: landscape, portrait, and `-compact`, a window 375 points wide),
  with two faults of the narrow window: UIKit had put the button that opens the column behind "…" (`showBarItems` puts it
  first there), and the line about the last edit covered the chat's Back (it lies under the column now).
  These tests need the whole keyboard: `simctl spawn <id> defaults write com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool NO`.
  With it, XCUITest's typing counts as a hardware keyboard, so the one on the screen leaves and comes back for a second and a tap
  on a button that moves with it misses: `sleep(1)` after typing. That was also why the rename test failed on 12-20.
- 2026-12-25. The highlighter has its own colour (yellow); pen, shapes and texts share one, blue at the start (asked for by the person). Five pen
  widths, kept on the device (`inkWidth`); the arrow's head grows with them. The bar's Undo after an edit stays 20 seconds.
- 2026-12-25. Open: the person's three-finger undo does nothing on the iPad. Not found in 45 minutes. In the simulator (iOS 27.2) the
  system's three-finger swipes and double tap undo and redo ink and highlights: with no tool, with the pen in hand, after a stroke, after a
  new build, with the column open and closed, back from the home screen, after the library. In all of these the first responder's `undoManager`
  is the reader's, so the canvases' empty one is not asked. Only while the chat has the keyboard does the gesture do nothing on the page,
  as undo is the typed text's then. Not tried: fingers that land one after another, as a hand's do. XCTest's private
  event records (`XCPointerEventPath`) make three fingers only when all land in the same instant; with any delay a finger is dropped, which looks
  like a pinch winning, and is no evidence. Next: log the recognizers' states on the iPad itself while the person does it.
- 2026-12-25. Xcode's MCP server puts the run destination back by itself: choose it before every run. A new test is found only after
  `BuildProject` with `buildForTesting`, and in a new file only after the project is closed and opened again. If the simulator's
  runtime vanishes in a run: `xcrun simctl runtime scan-and-mount` brings it back without restarting the service.
- 2026-12-25. In a document that Claude edits, the ask box changes the file (asked for by the person). A new box or selection sends an edit
  ("Send"), and "Only Ask" under it asks as in any paper; in a question already asked it is the other way round, with "Change the
  File", which takes the last question and answer along. Such an `EditTalk` has a `box` (fractions of the page itself) and `about` (the text the
  box held) and never ink or texts: marks waiting on the page are neither sent nor held back. The words go under the page
  in the marked picture from the first sending, so the relay needed no change. The pictures are made when the edit's turn comes, from
  the file, not when it is asked: an edit before it may have changed or moved the page, and Room to Write does not matter then. An
  edit that failed keeps its words, for Send Again. `tree.js` is unchanged: the second button submits the dock's form with a flag
  set (`other` in `panel.js`). Checked by eye in the simulator: the box in the picture with Room to Write on, also on a turned page. Not
  checked: a real edit through the relay.
- 2026-12-25. Symptom: `tools/reinstall.sh` logged "Installing failed: unlock the iPad" again and again, also with the iPad unlocked.
  Root cause: that text was a guess printed for any install error. The real ones, in `build.log`, were lost connections (timed out,
  tunnel failed, `0xE8000003` "Failed to allocate RSD device"), and the link was dropping half of its packets; the script tried once per
  run. Fix: up to 6 tries a run, and the message says what it is. The lock does not matter: with the iPad locked (`devicectl device info
  lockState`: `passcodeRequired: true` before and after) the install took 3 s, first try. Per Apple, a locked iPad does not rejoin
  Wi-Fi after a restart until it is unlocked once. Measure the link with `ping` before blaming anything else.
- 2026-12-25. Symptom: a push from a linked worktree put a stray commit on `main` that deleted every file but `tools/clean-check.sh`, and set
  `core.bare` in the main folder. Root cause: in a linked worktree git runs hooks with `GIT_DIR` set, and `GIT_DIR` beats `git -C`, so the
  throw-away repository that `tools/pre-push` makes for its canary commit was this one. Fix: the hook unsets `git rev-parse
  --local-env-vars` first (same line in Carrel, Ceteris, ModelBuilder and Rainsus). `main` was repaired with a merge, not a force-push. After
  a push, look at what GitHub has (`git ls-tree -r origin/main | wc -l`), not only at "ok".
- 2026-12-25. `devicectl list devices` can miss an iPad for a few seconds that is there: a run ended with "not reachable" 25 s before
  the same Mac listed it. `tools/reinstall.sh` now looks up to 5 times.
- 2026-12-25. Symptom (person): a full note on one slide and "same" on the next: Claude changed nothing. Root cause: each page went as an
  edit of its own, with its own two pictures and nothing of the notes before it. Fix: under the marked picture, on the strip, the up
  to two marked pages nearest before it (`earlierNotes`): each with its marks as a picture, since handwriting cannot be told in words,
  and what became of them. They come from the marks on the pages now and from the talks started in the last 3 hours (`Editor.sitting`),
  without those taken back; a page's picture is kept from when it was sent (`seen`), as the page has changed since. A tall page is
  cropped to its marks, or the writing would come out too small. A round's pictures, text and page number are now made when its turn
  comes, for marks as for a box: before, an edit that added a slide left the ones queued behind it with the old page number.
  A note that leans on a page *after* it is not covered. The relay is unchanged. Checked with its own code and the real Claude on a
  scratch repository, the notes in a handwriting font: "same" alone changed nothing, with the strip it was done, on a slide and on a
  tall page of small print, and the earlier page was left alone. An ask box's question and change worked there too. Not checked:
  a real hand's writing.
- 2026-12-25. What Claude says about an edit is a card at the page's top right (asked for by the person: the bar over the page's middle hid the text).
  A swipe up, a two-finger scroll up or a middle click closes it, which only hides it. Middle click on the Mac: UIKit never delivers that
  button there (the view that takes AppKit's mouse events, `UINSInputView`, has `mouseUp` and `rightMouseUp` but no `otherMouseUp`), so
  `buttonMaskRequired = .button(3)` works on the iPad only, and the Mac asks AppKit with a local event monitor, found by name. A monitor
  was checked in a windowless Catalyst program (it gets button 2, the middle one); the click on the card itself was not tried on a Mac.
  In a UI test a middle click is private events (`EditTests.middleClick`: button 1 is left, 2 right, 3 middle); in landscape it
  misses, so it is tested upright. `scroll(byDeltaX:deltaY:)` arrives as one jerk of a random size (80 gave 6 to 107 points): ask for 400.
- 2026-12-25. The library: select several, drag onto a folder, swipe both ways, and "Edit a Document" as a sheet (`DocumentSheet`; what it
  lists is `documentGroups` in Core). ⌘ and ⇧ click on the Mac are meant to come from UIKit's `shouldBeginMultipleSelectionInteractionAt`, the two-finger
  pan's delegate; not yet tried in a Mac window. A folder's left swipe does not act on its own when drawn all the way: that would take the label off all
  its papers, with no undo.
  Its UI tests ran in the simulator the same day. In a folder a swipe to the right on a row shows the row's buttons, and one from the window's
  edge goes back. In a narrow window the sixth button had sent Open behind "…"; as in the reader the order is turned round there, so
  Settings and the cheat sheet go behind it. In tests XCTest calls a row with the pin's picture an image, not a cell ("Automation
  type mismatch"): find such a row by its text.
- 2026-12-25. UI tests that hold a row of the library took 4 to 9 minutes instead of 25 s, a flat 60 s at each step with the row's menu open
  ("App animations complete notification not received"). The app does not hang: with the menu open the main thread answered within 2 ms and
  used 0.3% of the processor. With drag on, UIKit keeps its own lift animation paused behind an open menu, and XCTest waits for it to end.
  Tests of that menu launch with `-nodrag` (`dragInteractionEnabled`); the others move a paper by its swipe.
- 2026-12-25. Symptom: in portrait, about 1 s after the column opened, a page's marks were sent though nobody had turned the page. Root cause:
  the column makes the page smaller, so the next page can be the one in the view's middle, and `sendDue` took that for moving on. Fix: `Editor`
  remembers the middle page with the view's size; when the size has changed by the time `sendDue` runs, `PendingMarks.resized` makes the page now
  in the middle the new starting point. This holds for the column, the window and a turned iPad. Known limit: if the next page is in the
  middle after that, or the page is turned within that second, the marks go at the turn after it (or on leaving, or with Send).
- 2026-12-25. Dictation (`Ear.swift`, `Dictation.swift`; `v`, ⌘ D, the microphone button, and Tools > Finger Tap), Apple's
  `DictationTranscriber`. What cost time: (a) nothing was final before the stop => the option `frequentFinalization` is needed; ending a
  phrase by hand at a pause (`finalize`) lost words. (b) The Mac build has the hardened runtime, so it needs the microphone entitlement
  (`ENABLE_RESOURCE_ACCESS_AUDIO_INPUT`) even without a sandbox. (c) An app whose Info.plist has no microphone text is ended by iOS when
  it asks: `Ear.works` is false there, so Carrel shows no button. (d) The simulator has no transcriber: UI tests use `-ear "a|b"`.
  (e) A UI test run by class name misses the other classes in the same file (Highlight, Ink, Box, Sidebar): compare with the count of
  `func test`. Not checked: a real microphone, the permission question, Hebrew, echo cancelling, headphones, a phone call.
- 2026-12-25. The voice call (`Call.swift`; when a turn is over: `CallTurns` in the Core, tested there). Decisions: a turn goes the ways that
  exist, `ReaderController.start` outside edit mode and `Editor.go` in it, with the page's picture; one call is one conversation, whose place is the
  whole page (`MarkRect.page`: listed, no box drawn). A question can be taken back until its answer is heard (more words, another
  mark), an edit cannot, so 0.5 s more silence comes before one. During a call the timer that sends a page's marks is off: they go with the words.
  A live deck has no phone button: its session answers by another path. No relay change was needed.
- 2026-12-25. Symptom: a call that ended for want of a connection crashed the app in `AVSpeechSynthesizer.speak` (`objc_retain`), three times out of
  three; ended by closing the document it did not. Root cause, as far as seen: the synthesizer outlives the call to say why it ended, and its
  delegate, the call, was gone by then; the header calls `delegate` weak, the crash says otherwise. Fix: `delegate = nil` when the call ends.
- 2026-12-25. A call's words went to a page the reader had left. Root cause: the page marked last was kept until the next turn went, wherever
  the reader was by then. Rule now (`CallTurns.due`, tested in the Core): a marked page counts if it was in sight when the person began to speak, so
  marking, speaking and scrolling on still means the marked page; else it is the page in the middle when the turn goes. A question taken back
  keeps its page unless another is marked. A typed note marks its page as ink does.
- 2026-12-25. A call on the Mac does not listen while another app is in front; what the microphone hears then is dropped, and a Mute stays as it
  was. `sceneWillResignActive` does not tell: a window that is not in front stays `foregroundActive`. The trait `activeAppearance` does (Apple's
  documentation; not yet tried in a Mac window).
- 2026-12-25. Symptom: on a live deck the menu of a selection (Ask Claude) closed as soon as it opened. Root cause: `EditBar.isHidden` asked for
  a new layout even when nothing changed, and a live deck hides that card every 0.3 s; a layout sets the bounds of the PDF view, PDFKit then
  reports a changed selection, and UIKit closes its menu. Fix: only at a change. Lay out the reader's view only when something moved.
- 2026-12-25. Symptom: on the iPad the system's three-finger undo worked with some tools and did nothing right after writing with the Pencil.
  Root cause (from a recording on a real iPad): a Pencil stroke makes PencilKit's inner view the first responder, and the system asks that
  view for its undo manager; `Overlay` answered with an empty one, there to keep PencilKit's own steps out. Fix: that undo manager still
  takes no steps, but hands undo and redo to the reader's. A finger's stroke in the simulator does not move the first responder, so
  `-fingerPencil` now does it by hand; and a three-finger swipe there starts a box drag, which takes the keys back, so the test double-taps.
- 2026-12-26. The person's list of the day. (1) The pen's width is a slider in the palette (Tools > Pen Width opens it), 0.9 to 9 points in
  tenths, on a logarithm so half of it is for thin lines. PencilKit's pen draws nothing thinner (`PKInkingTool.InkType.pen.validWidthRange`
  begins at 0.88); only its monoline goes to 0.5, without pressure. (2) A tap on Claude's reply goes to the marks it was about (`jump`), and Return, at the bottom
  for 30 s, goes back to where the person was reading; a second jump keeps the first place. Reply still opens the talk. (3) Dictation is two things: a
  microphone in the chat's ask box, and a tool beside Text (V): a tap puts a text on the page and listens. So the finger's tap and the
  Pencil are chosen apart, in two rows of the palette. ⌘ D still speaks into whatever is open. On a live deck V is as before, as its
  letters are Claude's shapes.
- 2026-12-26. Symptom (person): the call's voice is too robotic. Root cause: `AVSpeechSynthesizer` has only the plain voices unless the
  person downloads a better one, and an app cannot do that for them. Fix: the relay may have a voice (`RELAY_VOICE`, `relay/voice.py`: Kokoro, on
  the processor), and `Voice.swift` fetches each English sentence while the one before is said. Measured on an old 4-core desktop:
  0.6 s for a short sentence, 1.6 s for one of 4.5 s; 5 s to start. No voice there, too slow, or Hebrew: the system's voice as before. The
  relay stays standard library only: the voice is a program of its own, started at the first sentence and ended after 15 idle minutes. Its sound is
  played outside the audio engine that listens, so voice processing would turn it down: `voiceProcessingOtherAudioDuckingConfiguration`
  is at its lowest. Not checked: echo cancelling and loudness on a real iPad.
- 2026-12-26. Symptom: a tap on Claude's card did not jump, it closed the card. Root cause: `buttonMaskRequired = .button(3)` says nothing about a
  finger, which has no buttons: the middle click's recognizer took every tap. Fix: `allowedTouchTypes` with the indirect pointer only.
- 2026-12-26. Test traps. (a) 14 dictation tests failed in a build copy because the git-ignored `app/Margin/Info.plist` of this folder, an old
  one without the microphone text, was copied over the one xcodegen had made: leave it out of the copy (`rsync --exclude Info.plist`).
  (b) After `typeKey("d", modifierFlags: .command)` XCUITest leaves ⌘ down, so a tap on a row of the library selects it: do not use ⌘ keys
  before such a tap. (c) Three simulators at once took this Mac's load over 100 and made a 20 s wait fail: two are enough.
- 2026-12-26. Symptom: `tools/reinstall.sh` failed all morning, first with "Your team has no devices", later with "No Accounts", and new work did not
  reach the iPad though the old profile had 5 days left. Root causes: (1) on a free account the iPad's registration with Apple lapses
  too, and a build for `generic/platform=iOS` does not register it again. (2) The script deleted the working profile before it had a new one, so
  every later build had none. (3) "No Accounts" while Xcode shows the account: xcodebuild could not read its login from the keychain (error
  -25308); it could again half an hour later, cause not known. Fix: a second build that names the iPad, with
  `-allowProvisioningDeviceRegistration`; the old profile is put aside and goes back when no new one can be made. A lost one is still in
  the last build: `Margin.app/embedded.mobileprovision`.
- 2026-12-27. Reading lists (asked for by the person; design and rejected ways: `docs/plans/2026-12-27-reading-lists.md`). One file per list in
  the chats folder, `ReadingLists/<id>.json`, not a field of `library.json`: an older Margin decodes that file and writes it again, so what it
  does not know is lost. Symptom in a Core test: two devices' changes within one second left only one. Root cause: `ChatStore.encoder`
  writes whole seconds, so the two were a tie and this device's own won. Fix: these files keep the date as a number with its fraction.
  Known limit: the later change of a list replaces the whole list. An item opens its paper through `ReaderController.adjust`, which is checked
  against the paper's id and cleared by a tap in the library, since a paper that does not open leaves it set for the next one. The page is
  written by hand, so `restore` now shows the last page for one past the end.
  Tests: Core, `ReadingListTests` (4), and the library, reading and sharing UI tests in the simulator; Mac and Carrel only compiled. On the iPad Air
  11-inch (M4) simulator two of three runs of the new tests waited 60 s at each step once the item's form had been open ("App animations complete
  notification not received"), one so long that it hit the 500 s limit; the third did not, nor did any run on the iPad Pro 11-inch (M5). Cause
  not found; the app's processor use during such a wait was not measured. The Release build is in
  /Applications and a copy of it started and stayed up on the Mac. Not checked: its reading list screens on the Mac, two real devices on one
  chats folder.
- 2026-12-27. Symptom: with a keyboard on the iPad some letters never reached the chat's ask box: a b c d e h k l t v, the letters that pick
  tools. Root cause: `pressesBegan` sees every key first and asks `textHasKeys`, which looked for a `UITextInput` among the first responders;
  for a box in a web page `UIResponder.first` is the `WKWebView`, which is none (iOS 27.2), so the reader kept the letter and picked a tool.
  Fix: the chat is known by place (`chatHasKeys`: inside the panel). `DictationTests` typed a "v" there with `typeText` and passed all
  along, so `typeText` seems to go past `pressesBegan` (not looked into): test letters with `typeKey` (`PanelTests.testEveryLetterIsTyped`).
- 2026-12-27. The ask box has the cursor by itself (asked for by the person; `readyToType`): in a new question always; in one opened again, and once an
  answer is there (the box is disabled while it comes, which takes the cursor away), only with a keyboard attached (`GCKeyboard`), since the one on
  the screen would cover what is read. A drag with a tool, or a tap on the page (it closes the chat), gives the letters back to the tools.
  Symptom on the way: the chat stood 20 points too far right, "Ask" cut off. Root cause: the web view got the keys while the column was still
  sliding in, and scrolled itself to the box. Fix: only once the slide has ended.
- 2026-12-27. Zoom by key (asked for by the person, for the Mac): ⌘ +, ⌘ - and ⌘ 0 (fit width), in the View menu and on the iPad's keyboard; the top of
  the view stays where it is (`zoom(to:)` goes through `restore`). The system's Format menu is removed: its Bigger and Smaller have the same
  keys. ⌘ = is a key command of the reader too, so ⌘ + needs no ⇧. Test: `ReadingTests.testKeysZoom` (simulator). Not checked: the
  keys and the menu in the real Mac window, and whether a trackpad's pinch zooms there, as the cheat sheet says.
- 2026-12-27. Symptom: `CallTests.testLeavingEndsTheCall` failed two commits after the reading lists. Root cause: it tapped the library's first row, which is
  "Reading Lists" now; only the library, reading and sharing tests had run for that change. Fix: tap the row by its name. After a change to
  the library, run every UI test that goes through it (`grep "cells.firstMatch"`). `DictationTests.testReplyBelowTheBarInLandscape` fails on the iPad
  Pro 11 (M5) simulator in older versions too, and passes on the iPad Air 11 (M4): run it there. Likely the wider screen, where the card fits
  beside the bar (not looked into). All 149 UI tests passed for this version, on one simulator or the other.
- 2026-12-27. Decision (asked for by the person): the Mac app is updated after every tested and pushed change, without asking; the steps are a rule in
  `AGENTS.md`. The session that made the change does it, not the launchd job: that job stops early when the iPad is not reachable, and whether macOS
  lets a background job replace an app in /Applications was not tried. The build with every letter typed, the automatic cursor and the zoom keys is installed.
- 2026-12-27. The chat's new look and three faults (asked for by the person). (1) Symptom: a box vanished when the finger was lifted and came back only once
  its question was asked. Root cause: `PageMarks` drew saved questions only, and a question is saved when it is asked. Fix: `PageMarks.draft`, the
  question being typed about; it goes when `openID` moves on, so every way out of a chat clears it. (2) Symptom: the page jumped to the middle of the
  window when a drag of the column's edge began, and back when it ended. Root cause: the drag gave the page the whole window
  (`pdfRight` 0) and narrowed it once at the end, because laying PDFKit out on every step "would stutter" (2026-12-13), which nobody had measured.
  Measured in the simulator, 3-page demo: 3 ms a step, 3.8 at most. Fix: the page follows the edge (`pageFollows`), also while the column is swiped
  in or out. The place is read once, when the drag begins (`holdPlace`): `savePlace` writes a file. A page zoomed past the width now keeps its place
  across too. Not measured: a long scanned PDF, the iPad itself. Still one step: the column opened or closed with its button moves the page once, after the slide.
  (3) Symptom: an answer's equation scrolled sideways in a wide chat. Root cause: paragraphs were at most 65ch wide, whatever the chat's width, and
  an equation wider than that scrolled. Fix: the chat is a column of up to 720 points in the middle, and an equation too wide for it is drawn
  smaller, to half size at least (`fitMath`); only past that does it scroll.
- 2026-12-27. The chat's look: the ask box is one rounded field with the microphone and a round button in it, which is Stop while an answer comes; in a document that
  Claude edits the button keeps its word (Send, Reply), since there it matters which of two things it does. A new question offers three to tap. The styles are in
  `panel.html`, under `#chat` and `#dock`, over those of `tree.js`, which is unchanged. To look at the panel without a simulator: open a copy of
  `panel.html` in headless Chrome beside `Web/lib/*.js`, `tree.js` and `panel.js`, with a stand-in for `window.webkit.messageHandlers.margin`, and call `panel.show`.
- 2026-12-27. `xcodebuild test` works without Xcode's MCP server and opens no Device Hub with `-DVTiPhoneSimulatorAlwaysLaunchInCoreSimulatorSession=YES` on its command
  line. A wrong class name after `-only-testing:` runs no test and still says "TEST EXECUTE SUCCEEDED": count the tests that passed.
- 2026-12-27. Symptom: `SidebarTests.testColumnSwipesAndCloses` and three `DictationTests` failed after the new tests of the column's edge had run on that simulator.
  Root cause: those tests drag the column wider, past 85% the second time, and the app keeps `columnShare` and `columnFull` for next time. Fix: `-demo` clears
  both. A test that changes a kept setting needs it cleared there. `EditTests` (21) takes longer than the 500 s limit on one simulator: run it in two halves.
- 2026-12-27. Decision (the person's yes): the rules about Carrel are out of `AGENTS.md`, since that project is archived. Its app is no longer built after a change
  here, and `tree.js`, `reader.js` and `reader.css` are maintained in this repository. The code still has what Carrel's app used (the old ask
  boxes in `panel.js`, its own first screen in `MarginApp.swift`): left alone, it does no harm.
- 2026-12-28. `tools/reinstall.sh` can reach the iPad over Tailscale (corrects 12-13, "Tailscale itself cannot carry the install"): if a
  bridge script is at `~/.local/state/device-bridge/bridge.py`, it announces the iPad on the Mac's own address and relays to it while the job
  runs. Tried through launchd with the iPad unplugged and `unavailable`: installed on the first try. The iPad must be awake, on some Wi-Fi,
  with Tailscale on. The bridge is not in this repository; without it the job works as before.
- 2026-12-29. Strikethrough (S, asked for by the person; also in the selection's menu). It is a `Highlight` with `strike`, so the drag, Undo, the
  Eraser, the tap's menu and the shared folder are the highlighter's own code. It has files of its own, `s-<id>.json`: an older version would
  drop the field from an `h-` file and turn the line into a highlight. The line is in the pen's colour (yellow does not show on white) and lies
  at 0.56 to 0.64 of the line's box (`MarkRect.struck`), looked at in the simulator. It is always level: on text that runs up the page it
  is wrong. In an edit document it is a mark for
  Claude, "delete this" (the person's yes, the same day), while a highlight stays a note of the person's own. `Editor.struck` turns it into strokes
  of the pen when marks are gathered, so the picture, the talk, a reply and an earlier page's note need nothing of their own, and `EditTalk`
  no new field. The relay's prompt already says that a line through words deletes them. A stroke made so is known by the strikethrough's
  `createdAt` (whole seconds, once saved) and its six points: two made within one second count as one mark. Seen only in the picture
  itself (`marked.jpg`), not by any test: a stroke 2 points thick came out as a hairline, so it is at least 3.2 thick.
- 2026-12-30. Symptom (person): the iPad showed an old build of a document, hours after the new one was pushed. Root cause: the relay is
  asked for a newer build only when a document is opened, and Margin had stayed open on it; the log of the relay had no request. A failed
  request said nothing either. Fix: `Editor.refresh` also runs on coming back to the app (on the Mac when the app comes to the front, by
  AppKit's notification, since a window there stays in the foreground), and the card says when the relay cannot be reached. It asks `/health`
  first, 10 s at most: `pdf` waits up to 330 s for a build, so a relay that is gone would have been noticed only then. Not checked: the Mac
  window. Still silent: a push that does not build (the relay then sends the last good PDF).
- 2026-12-30. Send Marks is never disabled now (asked for by the person): its menu, with Get the Newest Version, could not be opened without marks. With
  nothing to send it is dimmed, and a tap does nothing. Tests read its accessibility value, "Nothing to send", not `isEnabled`.
- 2026-12-30. Symptom (person): the app sometimes closed when zoomed in. Root cause, from four crash reports, all the same: `keepAxes` runs on every change
  of the scroll view's offset and sets the offset itself. While the bars slide (`holdY`) it asks for an offset clamped to the document's end; on a
  zoomed page that is no whole pixel, UIKit rounds it, so the two were never equal and it called itself until the stack was full. So it
  took a zoomed page, its end and a tap. Fix: it does not answer its own change (`keeping`). Test: `testBarsAtTheEndOfAZoomedPage`, which
  crashed before. Dead end: memory was suspected first (layers get bigger with the zoom), and no memory report named Margin.
- 2026-12-30. `tools/crashes.sh` copies the crash reports from the iPad (`devicectl`, domain `systemCrashLogs`), also over the bridge: 22 s for twelve.
  The system moves older ones to `Retired/`, which it reads too. A release build has no line numbers; which of two calls it was came from the
  disassembly: a function whose last call is a jump (`b`, not `bl`) is missing from the stack.
- 2026-12-30. Symptom (person): in a call the voice was sometimes the natural one and sometimes the system's. Root cause: the relay makes one sentence at a
  time, but all of an answer's sentences were asked for together with 8 s each, their wait for a turn included. Measured with five
  sentences of about 130 characters: the first two came, the other three ran out of time. Fix: each is asked for when the one before has come, and a
  long sentence gets longer (the relay makes about 50 characters a second, faster than they are said). Second cause, seen in the code only: one
  failed "Ready." at the start made the whole call robotic; now only a relay that says it has no voice (404) does. The
  system's voice still steps in when the connection is too slow, and for Hebrew.
- 2026-12-30. Symptom: `tools/reinstall.sh` says "No new profile: is Xcode signed in?" and xcodebuild "No Accounts", while Xcode still has the account
  (open since 2026-12-26, "cause not known"). Root cause: the Mac was locked. macOS then refuses to read the login from the keychain
  ("keychain is locked", -25308), and Xcode reports that as no account. In the system's log the failures of 12-29 and 12-30 have that refusal, or
  Xcode's "Failed to load credentials"; the renewals that worked on 12-27 and 12-28 have none, and the Xcode app logged nothing around them, so it need not
  be open. Nothing to fix by hand: the job tries again every 15 minutes and renews once the Mac is unlocked. Not checked: the first failure of
  12-26, at 09:37.
- 2026-12-30. `tools/reinstall.sh` now asks whether the Mac is locked (`CGSSessionScreenIsLocked`, from `ioreg`, which is in `/usr/sbin`: not in
  the script's PATH). Locked and nothing new: it does not build at all (it built two or three times every 15 minutes all night), logs it once a day,
  and notifies from 2 days left. Locked with new work: installed with the old profile. "Is Xcode signed in?" is only asked when it is unlocked, or
  when the lock is not what failed the build. Tried with stand-ins for Apple's tools in a made-up home, eight cases; not yet with a real unlock.
- 2026-12-30. The chat is laid out like Claude Code's in VS Code. That extension is not open source ("All rights reserved", no licence file), so its
  look and behaviour were imitated and nothing of it was copied: no code, no styles, no logo. The chat button and the swipe from the edge now
  open a chat (the call's, else the tab last in front, else the newest, else a new one about the page) and no longer the list of questions, which
  is behind the list icon in the chat's title. A chat with `rect == .page` is about the whole page, as a call's always was; in an edit document
  its words go as a note on the page, with the page's marks. Open tabs are kept by PDF in `UserDefaults` ("tabs"), on this device only.
- 2026-12-30. A call begun in a chat stays in that chat, which shows the words, the state, the time, Mute and End call; the bar over the page is
  only for when that chat is out of sight. The extension's own call runs through Claude Code to Anthropic's speech service, which an app
  cannot call as it is (read from its packed code, not confirmed by anyone), so Margin's own ear and voice stay. A lost connection no longer
  ends the call at once: the question is asked again after 1, 2, 4 and 8 seconds, and only then does the call end.
- 2026-12-30. Symptom: a call from a new chat about page 1 edited page 2. Root cause: the column narrows the page as it opens, the pages get smaller,
  and the next one moves to the middle of the view, which is what `middlePage` tells. Fix: in a new chat the chat's own page counts while it is in
  view (`Call.pageNow`).
- 2026-12-30. UI test traps. `-mark`'s two questions have the same date once saved, so neither is "the newest". In zsh `for t in $LIST` does not split
  the words: thirteen test names went to `-only-testing` as one, one test ran, and the run ended with 0; count the tests that passed.
  `testColumnLandscape` needs `AutomaticMinimizationEnabled` off on each simulator (its message has the command).
- 2026-12-30. Diagrams and plots in an answer: ```mermaid and ```vega-lite blocks, drawn in the panel by Mermaid 12.4.1, Vega 6.4.6 and Vega-Lite 6.5.0,
  which are in the app and load at the first drawing. An answer is untrusted text: Mermaid runs with `securityLevel: "strict"` and no HTML labels, the
  Vega loader refuses every url, and DOMPurify cleans the SVG. `vega-interpreter` comes only as an ES module, which a `file://` page cannot load. A block
  that cannot be drawn shows its source. Mermaid 13.0.0 was two weeks old and was left for later.
- 2026-12-30. Decision: speech during a call's answer no longer stops it. The words wait and are the next question; Skip ends the voice. Said before the
  first spoken sentence they still join the question. The microphone also hears the answer, so `CallTurns` takes out runs of four or more of
  Claude's own words (`own`). Not checked: a real call with a microphone and a loudspeaker.
- 2026-12-30. Two fingers move and zoom the page (Tools > Move Pages with Two Fingers Only, on at first, not on the Mac). Symptom: with it on, a double tap
  hid and showed the bars and left the page 5 points off. Root cause: the bars' single tap had waited for PDFKit's double tap, which was now off.
  Fix: a double-tap recognizer that does nothing (`noDoubleTap`) for it to wait for. Not checked: real two-finger scrolling and pinching with this setting;
  XCUITest cannot make them.
- 2026-12-30. Bookmarks are the person's own pages, not the PDF's outline: files `b-…` beside the other annotations, which older versions of the app skip.
- 2026-12-30. Symptom: a zoomed page did not follow the chat column's width. Root cause: `putPlace` put the old zoom back as it was. Fix: `held` also keeps
  the view's width, and the zoom and the place across are scaled by the change.
- 2026-12-30. Symptom: no starter questions in a new chat. Root cause: they were left out in documents that Claude edits and while another answer ran. Fix:
  `starts()` shows them there too, and disabled while one runs.
- 2026-12-30. Symptom: the call line in a narrow chat cut its state to "A…" once Skip stood beside it. Fix: the buttons are one group that wraps to its own row.
- 2026-12-30. UI tests for the eight changes above: all 173 passed at least once, 150 in one run and the rest in a second. (a) The first run lost three groups to the 500 s
  limit through waits of 60 s ("App animations complete notification not received"); on the same two simulators with groups of six tests there were none.
  Cause not found; one of these tests had been as slow before the changes. (b) `testColumnPortrait` needs `AutomaticMinimizationEnabled` off too, on each simulator.
  (c) `xcodebuild` leaves a simulator shut down at times: boot it before `simctl spawn`. (d) `testReplyBelowTheBarInLandscape` again failed on the iPad Pro (M5)
  and passed on the iPad Air (M4): on the wider screen the card fits beside the bar, as its screenshot shows, so the test is wrong there and not the app.
- 2026-12-30. "Move Pages with Two Fingers Only" became two choices in Tools (asked for: scroll with one finger, move sideways and zoom only with two): Finger
  Drag (Nothing, Scroll Up and Down, Move the Page Freely; `FingerDrag`) and Double Tap Zooms. At first: Scroll Up and Down, and no zoom. The old
  setting is not read any more. Scrolling only is `lockedX`, always on for one finger and never for two; a trackpad's scroll has no touches and keeps the
  old rule. A second finger put down in the middle of a scroll stays locked until it pinches: freeing it at once could make the page jump by the way across
  so far. A finger left after the other is lifted is locked again (`keepAxes`). Test: `testOneFingerOnlyScrolls`. Not checked: real two-finger moves.
- 2026-12-30. Symptom: `testRelaunchKeepsPlace` fails on the iPad Pro 13-inch (M5) simulator with "0 -0 0.00" (open since 2026-12-13). Root cause: the page opens
  a fraction of a point above its top, and the tests' `place` label printed that as "-0". Fix: the label rounds first and adds 0. The page itself was never off.
- 2026-12-31. Symptom: the Mac app froze for 38 s as a document opened, and a click on Library did nothing (a `.hang` report in `/Library/Logs/DiagnosticReports`).
  Root cause, the open point (a) of 2026-12-13: `fill` merges the shared folder on the main thread, and one of its files had only its name on this Mac
  ("dataless"); a plain read of such a file waits for iCloud, inside `apfs_materialize_dataless_file_ext`. Fix: `ChatStore.readFiles` tells such files by
  `lstat`'s `SF_DATALESS` and skips them, and a merge never writes over a skipped one, since it may be the later copy. `load` gets them off the main thread before the
  page shows, for 10 s at most; `fetchMarks` brings later ones and reads the marks again. The same for `library.json` (`sync(later:)`) and the reading
  lists, whose `update` throws while the list is still in iCloud. Also: a load that ends after the person went back, or opened something else, no longer
  shows its PDF (`awaited`). Open: ink drawn here on a page whose ink from the other device takes more than those 10 s still replaces it. Coordinated writes
  still run on the main thread. Tests: four `...StillInICloud...` ones with a stand-in for the flag, which cannot be set by hand; not tried: a slow
  download in the app itself.
- 2026-12-31. Symptom (person): "the anti aliasing is terrible", on the Mac. Root cause: Catalyst always draws for a Retina screen (scale 2), and PDFKit's
  tiles (`PDFPageLayerTile`) have `minificationFilter` `nearest`: on an ordinary (1x) monitor beside the Mac every second pixel is dropped, not averaged. In
  the person's screenshot half-covered edge pixels were 0.19 of the full ones; a page drawn at 1x or averaged from 2x gives 0.40, dropped from 2x 0.16.
  Fix: the tile class's setter always sets `linear` (`smoothTiles`, Mac only; the class is found by name). On a 2x screen the pictures are identical to
  the last pixel (simulator). Not checked: the Mac app on the 1x monitor itself.
- 2026-12-31. Slide mode (asked for by the person: Tools > Slide Mode, ⌘2, and ⌘1 to scroll again, as in Preview) is PDFKit's `.singlePage`. (1) PDFKit does not
  turn pages there by itself: `flipPan` does, one page for each swipe or scroll. (2) Whether a page can still move is told by its frame, not by the scroll view's
  offsets: a small page is put in the middle in a way that made swiping back do nothing. (3) At fit the place is always y 0. (4) The scroll view may not move when
  the page changes, so `.PDFViewPageChanged` stands in for the scroll. (5) Kept for slides (wider than tall) and other PDFs apart, on each device.
- 2026-12-31. Send Changes Automatically (Tools, and Send Marks held; it was "Send When I Turn the Page", in that second menu only, and was not found there).
  Off: a document's marks and a live deck's notes wait for ⌘ Return or Send Marks. A live note that waits is in `LiveMark.held` and in no message, since the
  plugin sends every message it finds: a session with an older plugin keeps to it too.
- 2026-12-31. Correct and Suggest Words (Tools) turns off correction, spelling marks and inline predictions in every box where one writes. In the chat
  it is attributes on the text area, read when it gets the keys. Not checked: what macOS itself does with them.
- 2026-12-31. In the Text tool the pointer is a vertical line: `NSCursor` on the Mac, as in `Grip`, a pointer style on the iPad. Not checked on either, since a test
  sees no pointer; on the Mac PDFKit may set its own arrow over it.
- 2026-12-31. UI tests for the five entries above: 107 passed and none failed (Reading, Live, Text, Edit, CheatSheet, Panel, ToolSwitch, LineGuide and Marks whole, six
  of the rest). Not run, stopped by the person: 71 tests (Sidebar, Ink, Dictation, Library, Marking, Box, ReadingList and Shared, most of Call, Annotation and Highlight).
