#!/bin/bash
# Copies Margin's crash reports from the iPad to ~/.local/state/margin/crashes and says what each new one shows; nothing to tap on
# the iPad, which must be awake and in reach (cable, the same network, or the bridge of `reinstall.sh`). `--all` lists the old ones too.
# JetsamEvent reports count only if the system ended Margin for its memory. The iPad's own copies stay.
set -uo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin
STATE=~/.local/state/margin OUT=~/.local/state/margin/crashes BRIDGE=~/.local/state/device-bridge/bridge.py
DEVICE=$(cat ~/.config/margin/device 2>/dev/null) || { echo "No iPad set: put its UDID in ~/.config/margin/device"; exit 1; }
mkdir -p "$OUT"
[ ! -f "$BRIDGE" ] || /usr/bin/python3 "$BRIDGE" start "$DEVICE" $$
for try in 1 2 3 4 5; do
  list=$(xcrun devicectl device info files --device "$DEVICE" --domain-type systemCrashLogs --timeout 30 2>/dev/null) && break
  [ $try = 5 ] && { echo "The iPad was not reachable: wake it, and check its Wi-Fi and Tailscale"; exit 1; }
  sleep 3
done
new=()
while read -r f; do
  to="$OUT/$(basename "$f")"
  [ -s "$to" ] && continue
  xcrun devicectl device copy from --device "$DEVICE" --domain-type systemCrashLogs --source "$f" --destination "$to" --timeout 60 >/dev/null 2>&1 </dev/null \
    && new+=("$to") || echo "not copied: $f"
done < <(grep -oE '(Retired/)?(Margin|JetsamEvent)-[0-9-]+(\.[0-9]+)?\.ips' <<< "$list" | sort -u)
[ "${1:-}" = --all ] && new=("$OUT"/*.ips)
echo "${#new[@]} report(s) to read, in $OUT"
[ ${#new[@]} = 0 ] || /usr/bin/python3 -I - "${new[@]}" <<'PY'
import json, os, sys
for path in sys.argv[1:]:
    head, body = open(path, encoding="utf-8").read().split("\n", 1)
    b, name = json.loads(body), os.path.basename(path)
    if name.startswith("Jetsam"):
        mb = b["memoryStatus"]["pageSize"] / 2**20
        for p in b["processes"]:
            if p.get("name") == "Margin" and p.get("reason"):
                print(f"\n{name}: ended for its memory ({p['reason']}), {p['rpages'] * mb:.0f} MB, {', '.join(p.get('states', []))}")
        continue
    images, e = b["usedImages"], b.get("exception", {})
    frames = b.get("lastExceptionBacktrace") or b["threads"][b.get("faultingThread", 0)]["frames"]
    print(f"\n{name}: {e.get('type')} {e.get('subtype', '')} {b.get('asi') or ''}")
    seen = set()   # a loop is said once
    for f in frames:
        line = f"{images[f['imageIndex']].get('name', '?')}  {f.get('symbol', hex(f['imageOffset']))}"
        if line not in seen and len(seen) < 30: print("   ", line[:150])
        seen.add(line)
    if len(frames) > 1.5 * len(seen): print(f"    ({len(frames)} frames, {len(seen)} different: a loop)")
PY
