#!/bin/bash
# Rebuilds Margin from main on GitHub and installs it on the iPad, so the free account's 7-day profile never runs out.
# Run daily by launchd. When the iPad can't be reached (it needs the cable, or a network where the Mac can see it) it
# fails quietly, until 2 days or less are left: then it notifies.
# `tools/reinstall.sh --install` (run from the repository) copies this script, app/Local.xcconfig and a clone of the
# repository to ~/.local/state/margin/ and writes the launchd job, which runs that copy: launchd may not read the
# Downloads folder. Run --install again after changing this script or Local.xcconfig. The iPad's UDID goes in
# ~/.config/margin/device.
set -uo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin
CONF=~/.config/margin STATE=~/.local/state/margin
SRC=$STATE/src
APP=$SRC/app/build.noindex/Build/Products/Release-iphoneos/Margin.app
PLIST=~/Library/LaunchAgents/app.margin.reinstall.plist
mkdir -p "$CONF" "$STATE"

if [ "${1:-}" = --install ]; then   # daily at 11:00; launchd runs a time missed in sleep on wake
  REPO=$(cd "$(dirname "$0")/.." && pwd)
  cp "$0" "$STATE/reinstall.sh" && cp "$REPO/app/Local.xcconfig" "$CONF/" || exit 1
  [ -d "$SRC" ] || git clone -q "$(git -C "$REPO" remote get-url origin)" "$SRC" || exit 1
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>app.margin.reinstall</string>
  <key>ProgramArguments</key><array><string>$STATE/reinstall.sh</string></array>
  <key>StartCalendarInterval</key><dict><key>Hour</key><integer>11</integer><key>Minute</key><integer>0</integer></dict>
  <key>StandardOutPath</key><string>$STATE/launchd.log</string>
  <key>StandardErrorPath</key><string>$STATE/launchd.log</string>
</dict></plist>
EOF
  launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null
  launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "launchd job installed: daily at 11:00"
  exit
fi

log() { echo "$(date '+%F %T') $*" >> "$STATE/reinstall.log"; }
secs() { TZ=UTC date -j -f %Y-%m-%dT%H:%M:%SZ "$1" +%s; }   # a profile's ExpirationDate
days_left() { local e; e=$(cat "$STATE/expiry" 2>/dev/null) && echo $(( ($(secs "$e") - $(date +%s)) / 86400 )) || echo 0; }
fail() {
  local left; left=$(days_left)
  log "failed ($left days left): $1"
  if [ "$left" -le 2 ]; then
    osascript -e "display notification \"$1\" with title \"Margin expires in $left day$([ "$left" = 1 ] || echo s)\" subtitle \"The weekly reinstall failed\""
  fi
  exit 1
}
profile() { security cms -D -i "$APP/embedded.mobileprovision" 2>/dev/null | plutil -extract "$1" raw - 2>/dev/null; }
build() {
  (cd "$SRC" && xcodegen -s app/project.yml && xcodebuild -project app/Margin.xcodeproj -scheme Margin \
    -destination generic/platform=iOS -configuration Release -allowProvisioningUpdates -derivedDataPath app/build.noindex build) \
    >> "$STATE/build.log" 2>&1
}

DEVICE=$(cat "$CONF/device" 2>/dev/null) || fail "No iPad set: put its UDID in ~/.config/margin/device"
xcrun devicectl list devices 2>/dev/null | grep "$DEVICE" | grep -qwE "connected|available" \
  || fail "The iPad was not reachable: plug in the cable, or join a network where the Mac can see it"

# Build main as pushed, never half-done work in the repository's own folder.
git -C "$SRC" fetch -q origin && git -C "$SRC" checkout -q --detach origin/main || fail "Could not fetch main from GitHub"
cp "$CONF/Local.xcconfig" "$SRC/app/" || fail "Local.xcconfig is missing: run tools/reinstall.sh --install"

build || fail "The build failed (see ~/.local/state/margin/build.log)"
# Xcode may reuse a profile made days ago: delete it and build again, so each install gets the full 7 days.
if [ $(( $(secs "$(profile ExpirationDate)") - $(date +%s) )) -lt $((6 * 86400)) ]; then
  log "profile $(profile UUID) expires $(profile ExpirationDate): making a new one"
  rm -f ~/Library/Developer/Xcode/UserData/Provisioning\ Profiles/"$(profile UUID)".mobileprovision
  build || fail "The build failed (see ~/.local/state/margin/build.log)"
fi
expiry=$(profile ExpirationDate)
xcrun devicectl device install app --device "$DEVICE" "$APP" >> "$STATE/build.log" 2>&1 \
  || fail "Installing failed: unlock the iPad"
echo "$expiry" > "$STATE/expiry"
log "installed main $(git -C "$SRC" rev-parse --short HEAD); the app now runs until $expiry"
