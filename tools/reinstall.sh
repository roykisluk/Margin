#!/bin/bash
# Rebuilds Margin from main on GitHub and installs it on the iPad, so the free account's 7-day profile never runs out.
# Run every 15 minutes by launchd; it does something only when main has a commit the iPad lacks, or the profile has
# under 6 days left. When the iPad can't be reached then (it needs the cable, or a network where the Mac can see it),
# it tries again 15 minutes later, logging once a day, and notifies once a day when 2 days or less are left.
# `tools/reinstall.sh --install` (run from the repository) copies this script, app/Local.xcconfig and a clone of the
# repository to ~/.local/state/margin/ and writes the launchd job, which runs that copy: launchd may not read the
# Downloads folder. Run --install again after changing this script or Local.xcconfig. The iPad's UDID goes in
# ~/.config/margin/device.
set -uo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin
CONF=~/.config/margin STATE=~/.local/state/margin
SRC=$STATE/src
APP=$SRC/app/build.noindex/Build/Products/Release-iphoneos/Margin.app
# Optional: a script that makes a device visible over Tailscale while this one runs (Xcode finds devices only on its own network;
# how: https://dev.to/kvnpt/how-to-remotely-iterate-deploy-your-sideloaded-ios-apps-over-tailnet-jak). Without it, nothing changes.
BRIDGE=~/.local/state/device-bridge/bridge.py
PLIST=~/Library/LaunchAgents/app.margin.reinstall.plist
mkdir -p "$CONF" "$STATE"

if [ "${1:-}" = --install ]; then
  REPO=$(cd "$(dirname "$0")/.." && pwd)
  cp "$0" "$STATE/reinstall.sh" && cp "$REPO/app/Local.xcconfig" "$CONF/" || exit 1
  [ -d "$SRC" ] || git clone -q "$(git -C "$REPO" remote get-url origin)" "$SRC" || exit 1
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>app.margin.reinstall</string>
  <key>ProgramArguments</key><array><string>$STATE/reinstall.sh</string></array>
  <key>StartInterval</key><integer>900</integer>
  <key>StandardOutPath</key><string>$STATE/launchd.log</string>
  <key>StandardErrorPath</key><string>$STATE/launchd.log</string>
</dict></plist>
EOF
  launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null
  launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "launchd job installed: every 15 minutes"
  exit
fi

# While the Mac is locked, macOS does not let Xcode read its login from the keychain: it says "No Accounts", and can make no new profile.
locked() { /usr/sbin/ioreg -n Root -d1 -a | grep -A1 CGSSessionScreenIsLocked | grep -q '<true/>'; }
LOCKED="The Mac is locked, so Xcode cannot make a new profile: unlock it, and it is made within 15 minutes"
log() { echo "$(date '+%F %T') $*" >> "$STATE/reinstall.log"; }
secs() { TZ=UTC date -j -f %Y-%m-%dT%H:%M:%SZ "$1" +%s; }   # a profile's ExpirationDate
days_left() { local e; e=$(cat "$STATE/expiry" 2>/dev/null) && echo $(( ($(secs "$e") - $(date +%s)) / 86400 )) || echo 0; }
fail() {
  local left today; left=$(days_left) today=$(date +%F)
  [ "$(cat "$STATE/failed" 2>/dev/null)" = "$today $1" ] && exit 1   # said already today; try again quietly
  echo "$today $1" > "$STATE/failed"
  log "failed ($left days left): $1"
  if [ "$left" -le 2 ]; then
    osascript -e "display notification \"$1\" with title \"Margin expires in $left day$([ "$left" = 1 ] || echo s)\" subtitle \"The weekly reinstall failed\""
  fi
  exit 1
}
# a build that failed: because of the lock, or for a reason of its own?
no_login() { locked && tail -n 300 "$STATE/build.log" | grep -q "No Accounts"; }
fail_build() { no_login && fail "$LOCKED"; fail "$1"; }
profile() { security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | plutil -extract "$1" raw - 2>/dev/null; }
build_for() {
  (cd "$SRC" && xcodegen -s app/project.yml && xcodebuild -project app/Margin.xcodeproj -scheme Margin -destination "$1" \
    -configuration Release -allowProvisioningUpdates -allowProvisioningDeviceRegistration -derivedDataPath app/build.noindex build) \
    >> "$STATE/build.log" 2>&1
}
# On a free account the iPad's registration lapses too ("Your team has no devices"): a build that names it registers it again.
build() { build_for generic/platform=iOS || build_for "id=$DEVICE"; }

DEVICE=$(cat "$CONF/device" 2>/dev/null) || fail "No iPad set: put its UDID in ~/.config/margin/device"
git -C "$SRC" fetch -q origin || fail "Could not fetch main from GitHub"
# Nothing to do: the iPad has main, and the profile has 6 days or more, or can't be renewed now.
if [ "$(cat "$STATE/installed" 2>/dev/null)" = "$(git -C "$SRC" rev-parse origin/main)" ]; then
  [ "$(days_left)" -ge 6 ] && exit 0
  locked && fail "$LOCKED"
fi
[ ! -f "$BRIDGE" ] || /usr/bin/python3 "$BRIDGE" start "$DEVICE" $$ >> "$STATE/build.log" 2>&1
# The Mac can miss a device for a few seconds, so look up to 5 times.
for try in 1 2 3 4 5; do
  xcrun devicectl list devices 2>/dev/null | grep "$DEVICE" | grep -qwE "connected|available" && break
  [ $try = 5 ] && fail "The iPad was not reachable: plug in the cable, or join a network where the Mac can see it"
  sleep 5
done

# Build main as pushed, never half-done work in the repository's own folder.
git -C "$SRC" checkout -q --detach origin/main || fail "Could not check out main"
cp "$CONF/Local.xcconfig" "$SRC/app/" || fail "Local.xcconfig is missing: run tools/reinstall.sh --install"

build || fail_build "The build failed (see ~/.local/state/margin/build.log)"
# Xcode may reuse a profile made days ago: put it aside and build again, so each install gets the full 7 days. When no new one
# can be made (Xcode is signed out, say), the old one goes back, and new work is still installed with it. The same while the Mac is locked.
if [ $(( $(secs "$(profile ExpirationDate)") - $(date +%s) )) -lt $((6 * 86400)) ] && ! locked; then
  old=~/Library/Developer/Xcode/UserData/Provisioning\ Profiles/$(profile UUID).mobileprovision
  log "profile $(profile UUID) expires $(profile ExpirationDate): making a new one"
  mv "$old" "$STATE/old.mobileprovision"
  if ! build; then
    mv "$STATE/old.mobileprovision" "$old"
    [ "$(cat "$STATE/installed" 2>/dev/null)" = "$(git -C "$SRC" rev-parse HEAD)" ] && fail_build "No new profile: is Xcode signed in? (see ~/.local/state/margin/build.log)"
    log "no new profile: installing with the old one"
    build || fail "The build failed (see ~/.local/state/margin/build.log)"
  fi
fi
expiry=$(profile ExpirationDate)
# On weak Wi-Fi most tries fail at once and a later one goes through, so try up to 6 times.
for try in 1 2 3 4 5 6; do
  xcrun devicectl device install app --device "$DEVICE" "$APP" --timeout 120 >> "$STATE/build.log" 2>&1 && break
  [ $try = 6 ] && fail "Installing failed 6 times: move the iPad closer to the router (see ~/.local/state/margin/build.log)"
  sleep 5
done
echo "$expiry" > "$STATE/expiry"
git -C "$SRC" rev-parse HEAD > "$STATE/installed"
rm -f "$STATE/failed"
log "installed main $(git -C "$SRC" rev-parse --short HEAD) on try $try; the app now runs until $expiry"
