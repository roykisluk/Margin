# Reading lists: design and plan

Approved 2026-12-27.

**Goal.** Plans the person writes to themselves: what to read, in which order, which pages of each, and why.

**What it does**
- The library's first row, Reading Lists, leads to several lists. A list has a name and what it is for. Its items have an order, pages, a
  note and a tick for "read"; the list says "2 of 5 read".
- An item is a paper of the library or a title typed by hand (no PDF yet); that one can get its PDF later. The same paper may be there twice.
- A paper's menu in the library has Add to Reading List; for one paper it then asks for the pages and the note.
- A tap opens the paper at the first page written. Pages are the PDF's own count, as the library shows it ("page 12").
- Lists are shared through the chats folder.

**Not in it:** due dates, reminders, the note beside the page while reading.

**Approaches**
- *Lists of their own* (picked): papers, folders and PDFs stay as they are, and one paper can be in several lists.
- Order and note as fields of a paper or folder: a paper is in one folder only, and there is no place for what has no PDF.
- One free text: quickest to write, but nothing to tap or tick.

**Storage.** One file per list, `<chats folder>/ReadingLists/<id>.json`, here and in the shared folder, merged as the chats are: the later
`updatedAt` wins, a deleted list stays as a tombstone. Not in `library.json`: an older Margin writes that file again without fields it does not
know. Known limit: when two devices change the same list before they sync, the later change replaces the whole list.

## Plan

1. `MarginCore/ReadingLists.swift` + `ReadingListsTests`: `ReadingItem`, `ReadingList`, `firstPage(_:)`,
   `ReadingLists(local:shared:)` with `load()`, `save(_:)`, `update(_:_:)`, `delete(_:)`.
2. `Margin/ReadingListViews.swift` (SwiftUI, in hosting controllers): the lists, one list, the two forms. `LibraryController`: the row and
   the menu. `ReaderController`: open at a page (`adjust`), a page past the end shows the last one.
3. `UITests/ReadingListTests.swift`: make a list, add a paper with pages, add a title without a PDF, tick, reorder, open at the page, relaunch.
4. README, `LESSONS.md`, build Carrel, push.

**Review focus:** pages past the end; pages that are not a number ("chapter 4"); a paper removed from the library; a list deleted on one device
and still on the other; a paper whose PDF has not arrived, where the page asked for must not go to the next PDF opened.
