# Annotation: handoff (2026-12-15)

Read `AGENTS.md` (rules + lesson log), then `docs/plans/2026-12-15-annotation-design.md` and
`docs/plans/2026-12-15-annotation-plan.md`. Both are approved by the person. Carry the plan out from **Task 2**, in
order, committing and pushing (`git sync`) after each task whose tests pass, and add a lesson-log entry as you go.

Done: Task 0 (scroll fix landed, `b3037d7`), Task 1 (`Annotations.swift` + 6 tests, `007cf25`; Core suite 36 green).

Notes:
- Use `superpowers:executing-plans` (native, this session). Subagents, if any: model `opus`, set explicitly.
- Task 2 onward touches `ReaderController.swift`/`PageMarks.swift`: `git pull --rebase --autostash` first; if reader files
  are modified by someone else, stop and ask.
- Core tests: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path app/Core`.
- UI tests need an iPad simulator id (`xcrun simctl list devices available`), `timeout 900`, and `xcodegen -s
  app/project.yml` after new Swift files. Build outside Downloads (rsync both repos to the scratchpad, keep the sibling
  layout) if actool fails with "Operation not permitted".
- The Pencil cannot be driven by XCUITest: at the end say exactly what only the iPad confirms (plan Tasks 4-6, plus
  held-still-to-select and no scroll jumps with the canvas on). Do not ask the person to test what the simulator can.
- Build Carrel after (command in the sibling Carrel repository's `AGENTS.md`).
- Separate, not started: a richer library (books, categories, priorities, a reading queue). The person wants it after
  annotation; it needs its own brainstorm (ask how they pick what to read next, and whether books are PDF or EPUB).
