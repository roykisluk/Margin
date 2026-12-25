#!/bin/bash
# Sets up the relay on this Mac, with your own Claude Code login and your own Tailscale.
#   relay/setup-mac.sh          check what is needed, then install and start (safe to run again, and to update)
#   relay/setup-mac.sh --undo   take it all back, except the folders with documents
# It asks for no password or key, reads none and stores none: Claude Code and Tailscale each keep their own login.
# RELAY_PORT=8791 relay/setup-mac.sh uses another port on this Mac than 8790; it is remembered after that.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
label=app.margin.relay
base=$HOME/.local/share/claude-relay   # not in Downloads or Documents: macOS keeps background jobs out of those
plist=$HOME/Library/LaunchAgents/$label.plist
log=$HOME/Library/Logs/claude-relay.log
old=$(plutil -extract EnvironmentVariables.RELAY_PORT raw -o - "$plist" 2>/dev/null) || old=8790   # from the last time
port=${RELAY_PORT:-$old}
target=http://127.0.0.1:$port
job=gui/$(id -u)/$label
python=/usr/bin/python3

stop() { printf '%s\n' "$@" >&2; exit 1; }
[ "$(id -u)" != 0 ] || stop "Run this without sudo: it sets up your own account only."
tailscale=$(command -v tailscale || echo /Applications/Tailscale.app/Contents/MacOS/Tailscale)

# What `tailscale serve` has on https port 443: "free", "ours" (only this relay) or "other".
served() {
  "$tailscale" serve status --json | "$python" -c '
import json, sys
s = json.load(sys.stdin) or {}
web = [w.get("Handlers") or {} for at, w in (s.get("Web") or {}).items() if at.endswith(":443")]
tcp = (s.get("TCP") or {}).get("443") or {}
paths = {p: h.get("Proxy") for w in web for p, h in w.items()}
print("ours" if set(paths) == {"/"} and paths["/"] in sys.argv[1:] else "other" if paths or tcp.get("TCPForward") else "free")' "$target" "http://127.0.0.1:$old"
}

if [ "${1:-}" = --undo ]; then
  launchctl bootout "$job" 2>/dev/null || true
  rm -f "$plist" "$base/relay.py" "$log"
  rm -rf "$HOME/.cache/claude-relay"   # the built PDFs
  if [ -x "$tailscale" ]; then
    if [ "$(served)" = ours ]; then "$tailscale" serve --https=443 --set-path=/ off
    else echo "Tailscale's port 443 does not lead to this relay, so it was left as it is."; fi
  fi
  echo "The relay is removed."
  [ ! -d "$base" ] || echo "Your documents were kept, since edits may exist only there. Delete the folder yourself when you do not need it: $base"
  exit
fi
[ $# = 0 ] || stop "Usage: relay/setup-mac.sh [--undo]"

# --- What is needed. Everything that is missing is said at once, after Python and git, which the checks themselves use.
"$python" -c '' 2>/dev/null </dev/null && git --version >/dev/null 2>&1 ||
  stop "Xcode's tools are missing: open Xcode once, accept its licence, let it finish installing, then run this again."
missing=()
if claude=$(command -v claude); then
  # What the job will find: launchd gives it almost no PATH. No quotes or variables of your shell get in.
  path=$(dirname "$claude"):$(dirname "$(command -v typst || echo /opt/homebrew/bin/typst)")
  path=$path:/opt/homebrew/bin:/usr/local/bin:/Library/TeX/texbin:/usr/bin:/bin:/usr/sbin:/sbin
  env -i HOME="$HOME" USER="$(id -un)" PATH="$path" claude auth status >/dev/null 2>&1 </dev/null ||
    missing+=("Claude Code is not signed in: run  claude auth login  and sign in with your own account.")
else
  missing+=("Claude Code: install it as https://code.claude.com/docs says, then run  claude auth login")
fi
if [ -x "$tailscale" ]; then
  # Your login (the relay answers nobody else) and this Mac's name.
  who=$("$tailscale" status --json 2>/dev/null | "$python" -c '
import json, sys
s = json.load(sys.stdin)
me = s["Self"]
if s["BackendState"] == "Running" and not me.get("Tags"):
    print(s["User"][str(me["UserID"])]["LoginName"], me["DNSName"].rstrip("."))' 2>/dev/null) || who=
  read -r login host <<<"$who"
  [ -n "${login:-}" ] && [ -n "${host:-}" ] ||
    missing+=("Tailscale is not connected with a personal login: open the Tailscale app, sign in and switch it on.")
else
  missing+=("Tailscale: install it from https://tailscale.com/download, sign in and switch it on.")
fi
[ ${#missing[@]} = 0 ] || stop "Not set up yet. Still needed:" "${missing[@]/#/  - }" "Then run this again."
on443=$(served) || stop "Tailscale did not say what it serves on this Mac. Try  tailscale serve status"
[ "$on443" != other ] ||
  stop "Tailscale already serves something else on this Mac at https://$host, and this would replace it." \
       "See it with  tailscale serve status  and take it off first if you do not need it."
command -v typst >/dev/null || command -v latexmk >/dev/null ||
  echo "Note: neither typst nor latexmk is installed. Asking works without; to edit documents, run  brew install typst  and then this again."

# --- The files: the relay, the folders for clones, and an example document to edit.
mkdir -p "$base/edit" "$base/repos" "$(dirname "$plist")" "$(dirname "$log")"
cp "$here/relay.py" "$base/relay.py"
example=$base/edit/Example
if ! git --git-dir="$example/.git" rev-parse -q --verify HEAD >/dev/null 2>&1; then
  mkdir -p "$example"
  cp "$here/example/talk.typ" "$example/"
  git -C "$example" init -q
  git -C "$example" config user.name "Margin relay"   # for this folder only
  git -C "$example" config user.email relay@example.com
  git -C "$example" config commit.gpgsign false
  git -C "$example" add talk.typ
  git -C "$example" commit -q -m "An example to edit"
fi

# --- The job: starts now and at every login, and again if it stops.
launchctl bootout "$job" 2>/dev/null || true
for try in 1 2 3 4 5 6; do   # the old one needs a moment to go
  "$python" -c 'import socket, sys; socket.create_server(("127.0.0.1", int(sys.argv[1])))' "$port" 2>/dev/null && break
  [ $try != 6 ] || stop "Another program on this Mac uses port $port. Choose another one: RELAY_PORT=8791 relay/setup-mac.sh"
  sleep 1
done
"$python" - "$plist" "$label" "$python" "$base" "$log" "$path" "$port" "$login" <<'PY'
import plistlib, sys
plist, label, python, base, log, path, port, login = sys.argv[1:]
with open(plist, "wb") as f:
    plistlib.dump({"Label": label, "ProgramArguments": [python, base + "/relay.py"], "RunAtLoad": True, "KeepAlive": True,
                   "StandardOutPath": log, "StandardErrorPath": log,
                   "EnvironmentVariables": {"PATH": path, "RELAY_PORT": port, "RELAY_ALLOW": login,
                                            "RELAY_EDIT": base + "/edit", "RELAY_REPOS": base + "/repos"}}, f)
PY
for try in 1 2 3; do
  launchctl bootstrap "${job%/*}" "$plist" && break
  [ $try != 3 ] || stop "macOS did not start the job. Try again in a minute."
  sleep 2
done
echo "Starting (up to a minute the first time)..."
curl -s -o /dev/null -f --retry 60 --retry-delay 1 --retry-connrefused "$target/health" ||
  stop "The relay did not start. What it said is in $log"

# --- Your own devices reach it through Tailscale, and nobody else.
echo "If Tailscale shows a link now, open it and allow HTTPS; this goes on by itself after that."
"$tailscale" serve --bg --https=443 "$target"

cat <<END

The relay runs, for $login only.
1. On the iPad, with Tailscale on, open https://$host/health in Safari: it shows {"ok": true}.
2. Put this line in app/Local.xcconfig, in place of the empty one, and build the app:
MARGIN_RELAY = https:/\$()/$host
END
