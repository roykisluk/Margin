"""python3 test_relay.py — the request checks and how a conversation becomes one user message (no claude needed)."""
import http.client, json, os, socket, stat, subprocess, sys, tempfile, threading, time
import relay
from relay import answer_only, check, command, lines, pull, repositories, user_message

img = {"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": "x"}}
one = [{"role": "user", "content": [img, {"type": "text", "text": "what?"}]}]
assert user_message(one) == one[0]["content"]   # a single turn goes as it is

three = one + [{"role": "assistant", "content": [{"type": "text", "text": "red"}]}, {"role": "user", "content": "sure?"}]
m = user_message(three)
assert m[1] is img and m[0]["text"] == '<turn role="user">'   # the first turn, picture included, stays in front
assert m[-1] == {"type": "text", "text": "sure?"} and any(b.get("text") == "red" for b in m)

assert check({"messages": one}) is None
assert check({"messages": three[:2]}) and check({"messages": one, "tools": [{}]}) and check({})
cmd = command({"model": "claude-opus-5-6", "output_config": {"effort": "medium"}}, "/s")
assert cmd[cmd.index("--effort") + 1] == "medium" and "--model" in cmd and cmd[cmd.index("--tools") + 1] == ""
assert "--effort" not in command({"output_config": {"effort": "bogus"}}, "/s")

# a repository: read-only tools, and only then
cmd = command({}, "/s", "/r")
assert cmd[cmd.index("--tools") + 1] == "Read,Grep,Glob" and cmd[cmd.index("--permission-mode") + 1] == "dontAsk"
assert "--permission-mode" not in command({}, "/s")

# only the last step reaches the app; pings and errors always do
def step(text, why):
    return [{"type": "message_start"}, {"type": "content_block_delta", "delta": {"text": text}},
            {"type": "message_delta", "delta": {"stop_reason": why}}, {"type": "message_stop"}]
ping, err = {"type": "ping"}, {"type": "error"}
assert list(answer_only(step("Let me look", "tool_use") + [ping] + step("It is 5", "end_turn"))) == [ping] + step("It is 5", "end_turn")
assert list(answer_only(step("a", "tool_use")[:2] + [err])) == [err]

p = subprocess.Popen(["sh", "-c", "echo a; sleep 0.5; echo b"], stdout=subprocess.PIPE, text=True)
got = list(lines(p, wait=0.2))
assert got[0] == "a\n" and got[-1] == "b\n" and None in got
p.wait(); p.stdout.close()

# the clone follows its remote, and stays readable when the remote is gone
with tempfile.TemporaryDirectory() as d:
    def git(*a): subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", *a], check=True, capture_output=True)
    up, relay.REPOS = d + "/up", d + "/repos"
    git("init", "-b", "main", up); open(up + "/f", "w").write("1"); git("-C", up, "add", "."); git("-C", up, "commit", "-m", "1")
    os.mkdir(relay.REPOS); os.mkdir(relay.REPOS + "/not-a-clone"); git("clone", up, relay.REPOS + "/R")
    assert repositories() == ["R"]
    open(up + "/f", "w").write("2"); git("-C", up, "commit", "-am", "2")
    first = pull(relay.REPOS + "/R")
    assert open(relay.REPOS + "/R/f").read() == "2" and " of 20" in first
    os.rename(up, up + "-gone")
    assert pull(relay.REPOS + "/R") == first

# --- editing documents, with a stand-in for claude (does what "$FAKE" says to talk.typ) and for typst (copies the source)
# Asked without tools it answers $QUICK, which by default sends the relay on to the way with tools.
FAKE_CLAUDE = """#!/bin/sh
case "$*" in *"--tools  --"*)
  cat > "$OUT/quick.json"; for a; do [ "$last" = --system-prompt-file ] && cp "$a" "$OUT/quick.txt"; last=$a; done
  eval "$MEANWHILE"
  python3 -c 'import json, os; print(json.dumps({"type": "result", "is_error": False, "result": os.environ.get("QUICK") or "NEEDS FILES"}))'
  sleep 5; exit;;   # the relay does not wait for it to leave
esac
cat > "$OUT/asked.json"; echo "$*" > "$OUT/args"
for a; do [ "$last" = --system-prompt-file ] && cp "$a" "$OUT/slow.txt"; last=$a; done
n=$(cat "$OUT/runs" 2>/dev/null || echo 0); n=$((n+1)); echo $n > "$OUT/runs"
eval "$FAKE"
python3 -c 'import json, os; print(json.dumps({"type": "result", "is_error": False, "result": os.environ.get("ANSWER") or "Cut the second point."}))'
"""
FAKE_TYPST = """#!/bin/sh
for new; do prev=$last; last=$new; done
if grep -q BROKEN "$prev"; then echo "talk.typ:1:1: error: unclosed delimiter" >&2; exit 1; fi
cp "$prev" "$last"
"""
with tempfile.TemporaryDirectory() as d:
    d = os.path.realpath(d)
    os.environ.update(OUT=d, GIT_CONFIG_GLOBAL=d + "/gitconfig", GIT_CONFIG_NOSYSTEM="1")
    open(d + "/gitconfig", "w").write("[user]\nname = t\nemail = t@example.com\n[init]\ndefaultBranch = main\n")
    for name, body in (("claude", FAKE_CLAUDE), ("typst", FAKE_TYPST)):
        open(f"{d}/{name}", "w").write(body); os.chmod(f"{d}/{name}", stat.S_IRWXU)
    relay.CLAUDE, relay.TYPST, relay.EDIT, relay.BUILD = d + "/claude", d + "/typst", d + "/edit", d + "/build"
    def sh(*a): return subprocess.run(a, check=True, capture_output=True, text=True).stdout.strip()
    sh("git", "init", "--bare", d + "/up.git"); os.mkdir(relay.EDIT)
    sh("git", "clone", d + "/up.git", d + "/mine"); mine, repo = d + "/mine", relay.EDIT + "/Talks"
    files = {"talk.typ": '#import "lib/theme.typ": *\none\ntwo\na\nb\nc\nd\n', "lib/theme.typ": "#let x = 1\n", "notes/paper.tex": "\\documentclass{article}\n",
             "notes/part.tex": "% \\documentclass{article}\ntext\n"}
    for f, t in files.items():
        os.makedirs(os.path.dirname(f"{mine}/{f}"), exist_ok=True); open(f"{mine}/{f}", "w").write(t)
    sh("git", "-C", mine, "add", "."); sh("git", "-C", mine, "commit", "-m", "1"); sh("git", "-C", mine, "push", "-u", "origin", "main")
    sh("git", "clone", d + "/up.git", repo)

    # main files only: not the imported theme, nor a part whose \documentclass is commented out
    assert relay.documents() == ["Talks/notes/paper.tex", "Talks/talk.typ"]
    for bad in ("Talks/../x.typ", "Talks/lib/theme.typ", "", "Talks"):
        try: relay.locate(bad); assert False, bad
        except relay.Problem: pass
    assert relay.current_pdf("Talks/talk.typ").decode() == files["talk.typ"]

    def edit(fake, **more):
        os.environ["FAKE"] = fake
        if os.path.exists(d + "/runs"): os.remove(d + "/runs")
        done = relay.run_edit({"document": "Talks/talk.typ", "page": 3, "model": "sonnet", "images": ["QQ==", "Qg=="], **more})
        relay.publish(repo)
        return done
    def fails(words, fake, **more):
        head = sh("git", "-C", repo, "rev-parse", "HEAD")
        try: edit(fake, **more); assert False, "should have failed"
        except relay.Problem as e: assert words in str(e), str(e)
        assert relay.clean(repo) and head == sh("git", "-C", repo, "rev-parse", "HEAD")   # as it was
    upstream = lambda f: sh("git", "-C", d + "/up.git", "show", "main:" + f)

    # an edit: built, committed, pushed; both pictures went to Claude
    state, note, commit = edit("sed -i.bak /two/d talk.typ && rm talk.typ.bak")
    assert (state, note) == ("done", "Cut the second point.") and "two" not in upstream("talk.typ")
    assert relay.current_pdf("Talks/talk.typ") == open(repo + "/talk.typ", "rb").read()
    sent = json.load(open(d + "/asked.json"))["message"]["content"]
    assert [b["source"]["data"] for b in sent if b["type"] == "image"] == ["QQ==", "Qg=="]
    assert [(e["commit"], e["page"], e["note"]) for e in relay.history(repo, "talk.typ")] == [(commit, 3, "Cut the second point.")]

    # nothing changed: no commit
    assert edit(":")[0] == "unchanged" and len(relay.history(repo, "talk.typ")) == 1
    # does not build: Claude gets the error once and fixes it; if it cannot, everything is taken back
    assert edit("[ $n = 1 ] && echo BROKEN >> talk.typ || sed -i.bak s/BROKEN/fixed/ talk.typ; rm -f talk.typ.bak")[0] == "done"
    assert "unclosed delimiter" in json.load(open(d + "/asked.json"))["message"]["content"][-1]["text"]
    assert open(d + "/runs").read().strip() == "2" and "fixed" in upstream("talk.typ")
    fails("did not build", "echo BROKEN >> talk.typ; touch new.typ")
    assert b"BROKEN" not in relay.current_pdf("Talks/talk.typ")

    # work pushed from elsewhere comes in first, and stays
    sh("git", "-C", mine, "pull", "--rebase"); open(mine + "/lib/theme.typ", "a").write("#let y = 2\n")
    sh("git", "-C", mine, "commit", "-am", "theme"); sh("git", "-C", mine, "push")
    assert edit("echo three >> talk.typ")[0] == "done" and "y = 2" in upstream("lib/theme.typ") and "three" in upstream("talk.typ")

    # undo: the first edit comes back out, the later ones stay; an undone edit leaves the list; not twice
    assert edit("", undo=commit)[0] == "done"
    now = upstream("talk.typ")
    assert "two" in now and "three" in now and "fixed" in now
    assert commit not in [e["commit"] for e in relay.history(repo, "talk.typ")]
    fails("no longer there", "", undo=commit)
    first = edit("sed -i.bak s/one/uno/ talk.typ; rm talk.typ.bak")[2]
    assert edit("sed -i.bak s/uno/eins/ talk.typ; rm talk.typ.bak")[0] == "done"
    fails("Undo that one first", "", undo=first)

    # someone's own uncommitted work stops an edit; what a killed edit left behind is taken back
    open(repo + "/talk.typ", "a").write("mine\n")
    try: edit("echo x >> talk.typ"); assert False
    except relay.Problem as e: assert "not committed" in str(e)
    assert "mine" in open(repo + "/talk.typ").read()
    open(relay.BUILD + "/Talks.editing", "w").close()
    assert edit("echo four >> talk.typ")[0] == "done" and "mine" not in upstream("talk.typ")

    # the quick way: the whole source goes along, one answer comes back, and the relay makes the replacements
    def quick(answer, meanwhile="", **more):
        os.environ.update(QUICK=answer, MEANWHILE=meanwhile)
        try: return edit("echo SLOW >> talk.typ", **more)
        finally: os.environ.update(QUICK="", MEANWHILE="")
    swap = lambda f, old, new: f"<<<<<<< {f}\n{old}\n=======\n{new}>>>>>>>\n"
    started, before = time.time(), upstream("talk.typ")
    got = quick(swap("talk.typ", "a\nb", "A\nb\n") + swap("lib/theme.typ", "#let x = 1", "#let x = 7\n") + "Two changes.")
    assert got[:2] == ("done", "Two changes.") and time.time() - started < 4
    assert upstream("talk.typ") == before.replace("a\nb\n", "A\nb\n") and "x = 7" in upstream("lib/theme.typ")
    system = open(d + "/quick.txt").read()
    assert '<file path="talk.typ">' in system and '<file path="lib/theme.typ">' in system and "paper.tex" not in system
    # a whole line goes without an empty one in its place; words inside a line go alone
    assert quick(swap("talk.typ", "c", "") + "Cut c.")[0] == "done" and "b\nd\n" in upstream("talk.typ")
    # changed elsewhere while Claude reads: taken in first, and kept
    sh("git", "-C", mine, "pull", "--rebase")
    assert quick(swap("talk.typ", "b\nd", "b\nD\n") + "Capital.", f"cd {mine} && echo '#let z = 3' >> lib/theme.typ && git commit -qam z && git push -q")[0] == "done"
    assert "z = 3" in upstream("lib/theme.typ") and "\nD\n" in upstream("talk.typ") and "SLOW" not in upstream("talk.typ")
    # only words: nothing is changed
    assert quick("I cannot read that mark.")[:2] == ("unchanged", "I cannot read that mark.")
    # what does not fit goes the way with tools, with nothing half done: not there, twice there, another file, a cut-off answer
    for wrong in (swap("talk.typ", "D", "E\n") + swap("talk.typ", "nowhere", "x\n"), swap("talk.typ", "e", "x\n"),
                  swap("notes/paper.tex", "\\documentclass{article}", "x\n"), swap("../x.typ", "a", "b\n"), "<<<<<<< talk.typ\nD\n=======\nE"):
        assert quick(wrong)[0] == "done" and upstream("talk.typ").endswith("SLOW") and "\nD\n" in upstream("talk.typ"), wrong
    assert relay.pulled_in("a/m.tex", "\\input{one} % \\input{no}\n\\include{ch/two.tex}", "a/m.tex") == ["a/one.tex", "a/ch/two.tex"]
    # a push that finds newer work moves the edit; the app still knows it by its old commit
    os.environ["FAKE"] = "echo moved >> talk.typ"
    moved = relay.run_edit({"document": "Talks/talk.typ", "page": 3, "model": "sonnet", "images": ["QQ==", "Qg=="]})[2]
    sh("git", "-C", mine, "pull", "--rebase"); open(mine + "/lib/theme.typ", "a").write("#let w = 4\n")
    sh("git", "-C", mine, "commit", "-am", "w"); sh("git", "-C", mine, "push")
    relay.publish(repo)
    assert "moved" in upstream("talk.typ") and moved != sh("git", "-C", repo, "rev-parse", "HEAD")
    assert edit("", undo=moved)[0] == "done" and "moved" not in upstream("talk.typ")

    # no research repository: neither prompt speaks of one, and a figure asked for all the same is refused
    figure = lambda source, to: f"<<<<<<< FIGURE\n{source}\n=======\n{to}\n>>>>>>>\n"
    def answers(answer, run=edit, *args, **more):
        os.environ["ANSWER"] = answer
        try: return run(*args, **more)
        finally: os.environ["ANSWER"] = ""
    assert relay.repositories() == [] and edit(":")[0] == "unchanged" and "--add-dir" not in open(d + "/args").read()
    assert "FIGURE" not in open(d + "/slow.txt").read() and "research" not in open(d + "/quick.txt").read()
    answers(figure("Lab/figures/7_v2.pdf", "figures/7_v2.pdf"), fails, "not put in", "echo x >> talk.typ")

    # figures from a research repository: Claude names them, the relay copies them
    relay.REPOS = d + "/repos"; lab = d + "/lab"; os.makedirs(lab + "/figures/sub"); os.mkdir(relay.REPOS)
    for f, t in {"figures/7_v1.pdf": "old", "figures/sub/8.PNG": "eight", "figures/7_v2.txt": "Caption", "data.pdf": "data",
                 "figures/big.pdf": "x" * (relay.LARGEST + 1)}.items(): open(f"{lab}/{f}", "w").write(t)
    os.symlink("../data.pdf", lab + "/figures/link.pdf"); os.symlink("..", lab + "/figures/up")
    sh("git", "init", lab); sh("git", "-C", lab, "add", "."); sh("git", "-C", lab, "commit", "-m", "1"); sh("git", "clone", lab, relay.REPOS + "/Lab")
    open(lab + "/figures/7_v2.pdf", "wb").write(b"%PDF\xff\r\nnew"); sh("git", "-C", lab, "add", "."); sh("git", "-C", lab, "commit", "-m", "2")
    # the quick way hands over and leaves the clone alone; the way with tools brings it up to date first
    assert quick(swap("talk.typ", "D", "E\n") + "Quick.")[0] == "done" and not os.path.exists(relay.REPOS + "/Lab/figures/7_v2.pdf")
    assert "Lab" in open(d + "/quick.txt").read()
    got = answers(figure("Lab/figures/7_v2.pdf", "figures/7_v2.pdf") + "Put in 7_v2.", edit, "echo pic >> talk.typ")
    assert got[:2] == ("done", "Put in 7_v2.") and f"--add-dir {relay.REPOS}/Lab" in open(d + "/args").read()
    assert "<<<<<<< FIGURE" in open(d + "/slow.txt").read()
    assert sh("git", "-C", repo, "show", "--name-only", "--format=%B").split("\n")[-2:] == ["figures/7_v2.pdf", "talk.typ"]   # one commit
    assert open(repo + "/figures/7_v2.pdf", "rb").read() == b"%PDF\xff\r\nnew" and "FIGURE" not in sh("git", "-C", repo, "log", "-1", "--format=%B")
    # one that takes the place of another; undo gives the first one back, then takes that one out too
    over = answers(figure("Lab/figures/7_v1.pdf", "figures/7_v2.pdf") + "Old one.", edit, ":")
    assert over[0] == "done" and open(repo + "/figures/7_v2.pdf").read() == "old"
    assert edit("", undo=over[2])[0] == "done" and open(repo + "/figures/7_v2.pdf", "rb").read() == b"%PDF\xff\r\nnew"
    assert edit("", undo=got[2])[0] == "done" and not os.path.exists(repo + "/figures") and "pic" not in upstream("talk.typ")
    assert answers(figure("Lab/figures/sub/8.PNG", "archive/figures-old/a/8.png") + "Deep.", edit, ":")[0] == "done"
    # refused, each with nothing left behind, not even the good figure before it
    open(relay.REPOS + "/Lab/figures/untracked.pdf", "w").write("x")
    os.symlink("lib", repo + "/figs"); os.mkdir(repo + "/figures-x"); os.symlink("../talk.typ", repo + "/figures-x/link.pdf"); open(repo + "/.gitignore", "w").write("*_build/\n")
    sh("git", "-C", repo, "add", "."); sh("git", "-C", repo, "commit", "-m", "links")
    good = figure("Lab/figures/7_v2.pdf", "figures/7_v2.pdf")
    for source in ("Lab/data.pdf", "Lab/figures/../data.pdf", "Lab/figures/link.pdf", "Lab/figures/up/data.pdf", "Lab/figures/untracked.pdf",
                   "Lab/figures/big.pdf", "Lab/figures/none.pdf", "Lab/figures/sub", "Lab/figures", "Other/figures/7_v2.pdf", "../repos/Lab/figures/7_v2.pdf",
                   lab + "/figures/7_v2.pdf", "Lab/figures/7_v2.txt", "Lab/figures/*.pdf"):
        answers(good + figure(source, "figures/new.pdf"), fails, "not put in", "echo x >> talk.typ")
    answers(good + figure("Lab/figures/7_v2.txt", "figures/7.txt"), fails, "not put in", ":")
    for to in ("7.pdf", "lib/7.pdf", "../figures/7.pdf", "figures/../7.pdf", "/figures/7.pdf", d + "/figures/7.pdf", "figs/7.pdf", "figures-x/link.pdf", "figures/7.typ", "figures/7.png",
               ".git/figures/7.pdf", "figures/.git/7.pdf", "figures/a_build/7.pdf", "figures/a\nb.pdf", "fig.pdf", ""):
        answers(good + figure("Lab/figures/7_v2.pdf", to), fails, "not put in", "echo x >> talk.typ")
    answers("Done.\n<<<<<<< FIGURE\nLab/figures/7_v2.pdf\n", fails, "could not be read", "echo x >> talk.typ")
    try: relay.bring(repo, "notes/paper.tex", "Lab/figures/7_v2.pdf", "figures/7.pdf"); assert False   # another document's folder
    except relay.Problem: pass
    assert not os.path.exists(d + "/figures") and sh("git", "-C", relay.REPOS + "/Lab", "status", "--porcelain", "-uno") == ""
    # does not build, or the relay is killed: no stray figure
    answers(good + "Put in.", fails, "did not build", "echo BROKEN >> talk.typ")
    relay.bring(repo, "talk.typ", "Lab/figures/7_v2.pdf", "figures/stray.pdf"); open(relay.BUILD + "/Talks.editing", "w").close()
    assert edit("echo six >> talk.typ")[0] == "done" and not os.path.exists(repo + "/figures")

    # over HTTP: queued, worked on in the background, the same id is the same edit; only JSON is taken
    server = relay.ThreadingHTTPServer(("127.0.0.1", 0), type("Quiet", (relay.Handler,), {"log_message": lambda *a: None}))
    threading.Thread(target=server.serve_forever, daemon=True).start(); threading.Thread(target=relay.work, daemon=True).start()
    def call(method, path, body=None, kind="application/json", **headers):
        c = http.client.HTTPConnection("127.0.0.1", server.server_port)
        c.request(method, path, json.dumps(body) if body else None, {"Content-Type": kind, **headers})
        r = c.getresponse(); data = r.read(); c.close()
        return r.status, json.loads(data) if "json" in r.getheader("Content-Type") else data
    assert call("GET", "/v1/documents") == (200, {"documents": ["Talks/notes/paper.tex", "Talks/talk.typ"]})
    assert call("GET", "/v1/documents/pdf?document=Talks%2Ftalk.typ") == (200, open(repo + "/talk.typ", "rb").read())
    assert call("GET", "/v1/documents/pdf?document=nope")[0] == 409
    os.environ["FAKE"] = "sleep 0.3; echo five >> talk.typ"
    job = {"id": "abcdefgh1", "document": "Talks/talk.typ", "page": 1, "model": "opus", "text": "", "images": ["QQ==", "Qg=="]}
    assert call("POST", "/v1/edits", job, kind="text/plain")[0] == 415
    assert call("POST", "/v1/edits", {**job, "model": "x"})[0] == 400 and call("POST", "/v1/edits", {**job, "images": []})[0] == 400
    assert call("POST", "/v1/edits", job)[0] == 202 and call("POST", "/v1/edits", job)[0] == 202
    for _ in range(100):
        got = call("GET", "/v1/edits/abcdefgh1")[1]
        if got["state"] not in ("queued", "working"): break
        time.sleep(0.1)
    assert got["state"] == "done", got
    for _ in range(100):   # the push comes after the answer
        if "five" in upstream("talk.typ"): break
        time.sleep(0.1)
    assert upstream("talk.typ").count("five") == 1
    assert call("POST", "/v1/edits", {**job, "id": "abcdefgh2", "undo": "--output=x"})[0] == 400
    assert call("GET", "/v1/edits?document=Talks%2Ftalk.typ")[1]["edits"][0]["commit"] == got["commit"]
    assert call("GET", "/v1/edits/unknown99")[0] == 404
    # the list: what was pushed from elsewhere is in it, and only this request goes to the remote
    listed = lambda: call("GET", "/v1/documents")[1]["documents"]
    head = lambda: sh("git", "-C", repo, "rev-parse", "HEAD")
    def elsewhere(f, text="hello\n"):
        sh("git", "-C", mine, "pull", "--rebase"); open(f"{mine}/{f}", "w").write(text)
        sh("git", "-C", mine, "add", "."); sh("git", "-C", mine, "commit", "-m", f); sh("git", "-C", mine, "push")
    elsewhere("new1.typ")
    assert "Talks/new1.typ" not in relay.documents() and "Talks/new1.typ" in listed()
    # an edit that fetches at the same moment as the list still gets what is new
    elsewhere("lib/more.typ"); got = []
    both = [threading.Thread(target=lambda: got.append(relay.fetch(repo))) for _ in range(2)]
    for t in both: t.start()
    for t in both: t.join()
    assert got == [True, True]
    # an edit in progress: not waited for, not touched
    os.environ["FAKE"] = "touch $OUT/busy; while [ -e $OUT/busy ]; do sleep 0.05; done; echo seven >> talk.typ"
    assert call("POST", "/v1/edits", {**job, "id": "abcdefgh3"})[0] == 202
    while not os.path.exists(d + "/busy"): time.sleep(0.05)
    elsewhere("new2.typ"); at, started = head(), time.time()
    assert "Talks/new2.typ" not in listed() and time.time() - started < 2 and head() == at
    os.remove(d + "/busy")
    for _ in range(100):
        if "seven" in upstream("talk.typ"): break
        time.sleep(0.1)
    assert call("GET", "/v1/edits/abcdefgh3")[1]["state"] == "done" and "Talks/new2.typ" in listed() and "seven" in upstream("talk.typ")
    # changes not committed: left alone. An edit not pushed yet: kept, on top of the new work
    elsewhere("new3.typ"); open(repo + "/talk.typ", "a").write("mine\n"); at = head()
    assert "Talks/new3.typ" not in listed() and head() == at and open(repo + "/talk.typ").read().endswith("mine\n")
    sh("git", "-C", repo, "commit", "-am", "not pushed")
    assert "Talks/new3.typ" in listed() and open(repo + "/talk.typ").read().endswith("mine\n")
    # one that cannot be merged, and one with no remote: both listed as they stand
    elsewhere("talk.typ"); at = head(); sh("git", "init", relay.EDIT + "/Alone"); open(relay.EDIT + "/Alone/a.typ", "w").write("a\n")
    sh("git", "-C", relay.EDIT + "/Alone", "add", "."); sh("git", "-C", relay.EDIT + "/Alone", "commit", "-m", "1")
    assert {"Alone/a.typ", "Talks/talk.typ", "Talks/new3.typ"} <= set(listed()) and head() == at and relay.clean(repo)
    # remotes that take the call and never answer: in time all the same, two no later than one
    silent = socket.create_server(("127.0.0.1", 0))
    for r in ("Talks", "Alone"):
        sh("git", "clone", "--quiet", d + "/up.git", f"{relay.EDIT}/{r}2"); sh("git", "-C", f"{relay.EDIT}/{r}2", "remote", "set-url", "origin", f"git://127.0.0.1:{silent.getsockname()[1]}/x")
    started = time.time()
    assert {"Alone2/new3.typ", "Talks2/new3.typ", "Talks/talk.typ"} <= set(listed()) and time.time() - started < 8
    silent.close()
    # the voice: none unless it is set; one program for all sentences, started again when it has ended
    assert call("POST", "/v1/speech", {"text": "Hello."})[0] == 404
    open(d + "/voice.py", "w").write("""import json, os, sys
for line in sys.stdin:
    text = json.loads(line)
    if text == "end": sys.exit()
    wav = b"" if text == "?" else f"{os.getpid()} {text}".encode()
    sys.stdout.buffer.write(len(wav).to_bytes(4, "big") + wav); sys.stdout.flush()
""")
    relay.VOICE = f"{sys.executable} {d}/voice.py"
    say = lambda text: call("POST", "/v1/speech", {"text": text})
    first, second = say("One."), say("Zwei,\nßß.")
    assert first[0] == second[0] == 200 and second[1].decode().endswith("Zwei,\nßß.") and first[1].split()[0] == second[1].split()[0]
    assert say("?")[0] == 502 and say("Two.")[1].split()[0] == first[1].split()[0]   # a sentence it cannot say does not end it
    relay.SPEAKER.p.kill(); relay.SPEAKER.p.wait()
    assert say("Three.")[1].endswith(b"Three.")
    assert say("end")[0] == 502 and say(" ")[0] == 400 and say(7)[0] == 400 and say("x" * 2001)[0] == 400
    relay.VOICE = "/nowhere/voice"; relay.SPEAKER.p = None
    assert say("One.")[0] == 502
    relay.ALLOW = {"me@example.com"}
    assert say("One.")[0] == 403
    assert call("POST", "/v1/edits", job)[0] == 403 and call("GET", "/v1/documents")[0] == 403
    assert call("GET", "/v1/documents", **{"Tailscale-User-Login": "me@example.com"})[0] == 200
    server.shutdown(); server.server_close()
print("ok")
