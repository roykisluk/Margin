# margin-live

The Claude Code half of Margin's live slides: marks you make on a Typst deck in Margin (Mac) reach the Claude Code session open in
the deck's repository, and its answers go back to the marks. It needs Claude Code 2.1.357 or later and `typst` on the path.

Start Claude Code in the deck's repository with the plugin:

    claude --plugin-dir <path to this folder>

- `/live talk/main.typ`: Claude finds how the deck is built and starts it. Open it in Margin: Edit a Document, first in the list.
- `/live stop`: ends it once Claude has answered the marks it has (typed twice: at once), and asks Claude to commit the changes as the repository's rules say.

After Escape, marks wait until you write something in the session. One session per deck. Pictures and text of the marked pages go to
Claude; the files both sides share are in `~/Library/Application Support/Margin/Live/`, readable by you only.

Tests: `claude plugin test plugin`. The files' formats are in `app/Core/Sources/MarginCore/Live.swift`.
