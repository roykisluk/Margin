# The relay

A small program on your Mac that lets Margin on the iPad ask Claude. The app sends it a question, it runs your own Claude Code
(`claude -p`) with your own login, and the answer streams back. There is no API key and no bill per question: questions count
against your Claude plan. One Python file, nothing to install for it.

It is for you and your own devices. Do not let others ask through it: Anthropic does not allow that with a personal login.

| Works without the relay | Needs the relay |
|---|---|
| Reading, Pencil marks, highlights, typed notes | Asking Claude about a selection, and follow-ups |
| The library, and the chats you already have | Edit a Document: Claude changes a Typst or LaTeX source from your marks |
| Live Typst slides in the Mac app (see `plugin/`) | A paper's Repository menu: Claude also looks things up in a code repository |

## Set it up on a Mac

You need Xcode (it brings Python and git), [Claude Code](https://code.claude.com/docs), signed in with `claude auth login`, and
[Tailscale](https://tailscale.com/download), signed in to the same account on the Mac and the iPad. To edit documents, also
`brew install typst`, or a TeX installation with `latexmk`.

    relay/setup-mac.sh

It says what is missing, if anything. Otherwise it starts the relay, now and at every login, and prints the line for
`app/Local.xcconfig`. It asks for no password and stores none. Run it again after `git pull` to update the relay.

What it makes: the folder `~/.local/share/claude-relay`, the job `~/Library/LaunchAgents/app.margin.relay.plist`, the log
`~/Library/Logs/claude-relay.log`, and one `tailscale serve` entry on https port 443.

Who gets in: the relay listens on this Mac only, `tailscale serve` passes your devices' requests on with your Tailscale login, and
the relay refuses every other login (`RELAY_ALLOW` in the job). Programs running on this Mac can use it too. Never open it to the
internet with `tailscale funnel`. If you start `relay.py` by hand, set `RELAY_ALLOW` yourself: empty lets in anyone who reaches it.

Tailscale's HTTPS puts the Mac's name (`my-mac.example-net.ts.net`) in a public list of certificates. If the name says something
you want to keep to yourself, rename the Mac in Tailscale before you run the script.

**A sleeping Mac answers nothing.** You can still read and mark on the iPad; ask again when the Mac is awake. To keep a plugged-in
Mac awake, open System Settings, search for "sleeping", and turn on "Prevent automatic sleeping when the display is off". A laptop
with its lid closed sleeps anyway.

## Check it

1. The code, with stand-ins for Claude and Tailscale: `python3 relay/test_relay.py` and `python3 relay/test_setup.py` end with `ok`.
2. The relay: `curl http://127.0.0.1:8790/health` on the Mac, and `https://<your Mac's name in Tailscale>/health` in the iPad's
   Safari, both show `{"ok": true}`.
3. Claude: select a paragraph in Margin on the iPad and ask. If an error comes back, look at the end of the log. "Not logged in"
   means `claude auth login` on the Mac, then `relay/setup-mac.sh` again.

## Your own documents

Edit a Document lists what is in `~/.local/share/claude-relay/edit`: at first only `Example/talk.typ`, an invented talk to try on.
Add a repository of yours with `git clone <address> ~/.local/share/claude-relay/edit/<Name>`.

- **Each edit is one commit, and is pushed to the branch checked out there.** For a branch of its own:
  `git switch -c edits && git push -u origin edits`. A repository without a remote keeps its commits on the Mac.
- `git commit` and `git push` must work there without a question, so set `user.name` and `user.email`, and use a key or a stored
  login that asks for nothing.
- Work in your own copy, not in this one: changes that are not committed here stop the edits.
- Claude can change `.typ`, `.tex` and `.bib` files in that folder and nothing else, and runs no commands. An edit that does not
  build is taken back. LaTeX is built without shell escape and without a `latexmkrc`.
- Undo in the app is `git revert` of that commit.

Repositories Claude may only read go into `~/.local/share/claude-relay/repos`. The relay resets those to their remote before each
question, so never put a folder there that you work in. A mark like "use the latest plot" also looks there, in each repository's
`figures/`, and copies the plot into the document's own folder whose name begins with `fig`.

## A natural voice for calls

In a call Margin speaks with the device's own voice, which is plain unless you downloaded a better one (on the iPad: Settings >
Accessibility > Read & Speak > Voices). The relay can speak English more naturally, with the open model
[Kokoro](https://huggingface.co/hexgrad/Kokoro-82M), on the processor; no graphics card is needed. Install
[uv](https://docs.astral.sh/uv/), run `uv run --script relay/voice.py "Hello."` once (it fetches about 400 MB and writes `hello.wav`), and
give the relay `RELAY_VOICE="uv run --script <this folder>/relay/voice.py"`, with the full path of `uv`. Hebrew stays with the device's voice.

## Remove it

    relay/setup-mac.sh --undo

This stops the job and removes it, the log, the built PDFs and the `tailscale serve` entry. Your documents stay, since an edit may
exist only there; the script says which folder to delete.

## Calls

`POST /v1/messages` is Claude's Messages API, streaming or not. Without: tools, prefill, sampling parameters, `max_tokens`.

| Call | What it does |
|---|---|
| `GET /v1/repositories` | The names in `repos`; the header `X-Relay-Repository: <name>` on a question lets Claude read that one |
| `GET /v1/documents` | The documents: Typst files that no other one imports, LaTeX files with a `\documentclass` |
| `GET /v1/documents/pdf?document=<name>` | The built PDF, brought up to date first |
| `POST /v1/edits` | `{id, document, page, text, model, images: [page, page with marks]}` or `{id, document, undo: commit}` |
| `GET /v1/edits/<id>` | `{state, note, commit}`; state is `queued`, `working`, `done`, `unchanged` or `failed` |
| `GET /v1/edits?document=<name>` | The edits that can be undone, newest first |
| `POST /v1/speech` | `{text}`: the sentence as a WAV file, with `RELAY_VOICE` only |

Settings, as environment variables: the top of `relay.py`.
