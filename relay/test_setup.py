"""python3 test_setup.py — setup-mac.sh in a temporary home, with stand-ins for claude, tailscale and launchctl. The relay it
installs really runs, started from the job's own settings, on a free port."""
import http.client, json, os, pathlib, plistlib, socket, subprocess, tempfile

SETUP = pathlib.Path(__file__).resolve().parent / "setup-mac.sh"
CLAUDE = """#!/bin/sh
[ "$1 $2" = "auth status" ] && exec test -e "$HOME/signed-in"
cat > "$HOME/asked.json"
echo '{"type": "stream_event", "event": {"type": "message_stop"}}'
"""
TAILSCALE = """#!/usr/bin/python3
import json, os, sys
state, a = os.environ["HOME"] + "/tailscale.json", sys.argv[1:]
s = json.load(open(state))
if a == ["status", "--json"]:
    print(json.dumps({"BackendState": s["state"], "Self": {"UserID": 7, "DNSName": "my-mac.example-net.ts.net."},
                      "User": {"7": {"LoginName": "friend@example.com"}}}))
elif a == ["serve", "status", "--json"]:
    print(json.dumps({"TCP": {"443": {"HTTPS": True}}, "Web": {"my-mac.example-net.ts.net:443": {"Handlers": {"/": {"Proxy": s["serve"]}}}}} if s["serve"] else {}))
elif a[:3] == ["serve", "--bg", "--https=443"] or a == ["serve", "--https=443", "--set-path=/", "off"]:
    s["serve"] = None if a[-1] == "off" else a[3]
    json.dump(s, open(state, "w"))
else:
    sys.exit("unexpected: " + " ".join(a))
"""
# as launchd does it: the job gets its own settings and almost nothing else
LAUNCHCTL = """#!/usr/bin/python3
import os, plistlib, signal, subprocess, sys
pid = os.environ["HOME"] + "/job.pid"
if sys.argv[1] == "bootout":
    if not os.path.exists(pid): sys.exit("no such job")
    os.kill(int(open(pid).read()), signal.SIGTERM); os.remove(pid)
else:
    if os.path.exists(pid): sys.exit("already loaded")
    job = plistlib.load(open(sys.argv[3], "rb"))
    env = {"HOME": os.environ["HOME"], "USER": "friend", **job["EnvironmentVariables"]}
    p = subprocess.Popen(job["ProgramArguments"], env=env, cwd="/", stdin=subprocess.DEVNULL, stdout=open(job["StandardOutPath"], "a"),
                         stderr=subprocess.STDOUT, start_new_session=True)
    open(pid, "w").write(str(p.pid))
"""

with tempfile.TemporaryDirectory() as d:
    home, tools = pathlib.Path(d, "home"), pathlib.Path(d, "bin")
    home.mkdir(); tools.mkdir()
    for name, body in (("claude", CLAUDE), ("tailscale", TAILSCALE), ("launchctl", LAUNCHCTL), ("typst", "#!/bin/sh\nexit 1\n")):
        (tools / name).write_text(body); (tools / name).chmod(0o755)
    with socket.create_server(("127.0.0.1", 0)) as s:
        port = s.getsockname()[1]
    plist, base = home / "Library/LaunchAgents/app.margin.relay.plist", home / ".local/share/claude-relay"
    talk, target = base / "edit/Example/talk.typ", f"http://127.0.0.1:{port}"

    def tailscale(state="Running", serve=None):
        (home / "tailscale.json").write_text(json.dumps({"state": state, "serve": serve}))
    def serves():
        return json.loads((home / "tailscale.json").read_text())["serve"]
    def setup(*args, **env):
        r = subprocess.run([SETUP, *args], env={"HOME": str(home), "PATH": f"{tools}:/usr/bin:/bin:/usr/sbin:/sbin", **env},
                           stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        return r.returncode, r.stdout
    def call(method, path, body=None, login="friend@example.com"):
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=20)
        c.request(method, path, body, {"Content-Type": "application/json", "Tailscale-User-Login": login})
        r = c.getresponse()
        return r.status, r.read().decode()

    try:
        # all that is missing is said at once, and nothing is made
        tailscale("Stopped")
        code, said = setup(RELAY_PORT=str(port))
        assert code == 1 and "not signed in" in said and "Tailscale is not connected" in said, said
        # another program already served by Tailscale is left alone
        (home / "signed-in").touch(); tailscale(serve="http://127.0.0.1:3000")
        code, said = setup(RELAY_PORT=str(port))
        assert code == 1 and "something else" in said and serves() == "http://127.0.0.1:3000", said
        assert not base.exists() and not plist.exists()

        tailscale()
        code, said = setup(RELAY_PORT=str(port))
        assert code == 0 and "MARGIN_RELAY = https:/$()/my-mac.example-net.ts.net\n" in said and serves() == target, said
        subprocess.run(["plutil", "-lint", "-s", plist], check=True)
        assert plistlib.loads(plist.read_bytes())["EnvironmentVariables"]["RELAY_ALLOW"] == "friend@example.com"
        assert call("GET", "/health", login="") == (200, '{"ok": true}')
        for other in ("", "someone@example.com"):
            assert call("GET", "/v1/documents", login=other)[0] == 403 and call("POST", "/v1/messages", "{}", login=other)[0] == 403
        assert json.loads(call("GET", "/v1/documents")[1]) == {"documents": ["Example/talk.typ"]}
        ask = json.dumps({"stream": True, "system": "é", "messages": [{"role": "user", "content": "why 5 ≥ 3?"}]}, ensure_ascii=False).encode()
        assert call("POST", "/v1/messages", ask) == (200, 'event: message_stop\ndata: {"type":"message_stop"}\n\n')
        assert json.loads((home / "asked.json").read_text())["message"]["content"][0]["text"] == "why 5 ≥ 3?"

        # again: the port is remembered, the job is replaced, and what was edited stays
        talk.write_text("mine\n"); first = (home / "job.pid").read_text()
        code, said = setup()
        assert code == 0 and serves() == target and talk.read_text() == "mine\n" and (home / "job.pid").read_text() != first, said
        assert call("GET", "/health")[0] == 200

        # undo, twice: everything but the documents goes, and what Tailscale serves for another program stays
        code, said = setup("--undo")
        assert code == 0 and serves() is None and not plist.exists() and not (base / "relay.py").exists() and talk.exists(), said
        try: call("GET", "/health"); assert False, "still running"
        except ConnectionError: pass
        tailscale(serve="http://127.0.0.1:3000")
        assert setup("--undo")[0] == 0 and serves() == "http://127.0.0.1:3000"
    finally:
        subprocess.run([tools / "launchctl", "bootout"], env={"HOME": str(home)}, stderr=subprocess.DEVNULL)
print("ok")
