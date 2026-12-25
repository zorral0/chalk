#!/bin/zsh
# Builds Chalk for your own iPhone (and Apple Watch, if it can be seen) and installs it.
# First: sign in to Xcode (Settings, Apple Accounts), plug the phone in, unlock it, and turn on Developer Mode on both.
# Usage: tools/install-phone.sh   NO_WATCH=1 leaves the Watch app out. TEAM=<team id> picks a team. DRY=1 only builds, without signing.
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
mkdir -p build
# A Watch app left over from an earlier build would otherwise stay inside.
rm -rf .build-phone/Build/Products/Release-iphoneos/Chalk.app
PROJECT=iOS/Chalk.xcodeproj
if [ -n "$NO_WATCH" ]; then
  PROJECT=iOS/ChalkNoWatch.xcodeproj; rm -rf $PROJECT; cp -R iOS/Chalk.xcodeproj $PROJECT; rm -rf $PROJECT/xcuserdata $PROJECT/project.xcworkspace/xcuserdata
  trap 'rm -rf iOS/ChalkNoWatch.xcodeproj' EXIT
  python3 -I tools/without-watch.py $PROJECT/project.pbxproj || exit 1
fi

# make <scheme> <destination> <more settings...>
make() {
  local scheme=$1 to=$2; shift 2
  xcodebuild -project $PROJECT -scheme $scheme -destination "$to" -derivedDataPath .build-phone -configuration Release "$@" build > build/install.log 2>&1 && return 0
  grep -E "error:" build/install.log | sort -u | head -20; echo "The whole story is in build/install.log"; exit 1
}

if [ -n "$DRY" ]; then make Chalk 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO; ls -d .build-phone/Build/Products/Release-*/*.app; exit 0; fi

xcrun devicectl list devices --json-output build/devices.json > /dev/null 2>&1
device() { python3 -I - "$1" <<'PY'
import json, sys
for d in json.load(open("build/devices.json"))["result"]["devices"]:
    h = d["hardwareProperties"]
    # A watch that's asleep or away is listed too, but nothing can be put on it.
    if d.get("connectionProperties", {}).get("tunnelState") == "unavailable": continue
    if h.get("platform") == sys.argv[1] and h.get("reality") == "physical" and h.get("udid"): print(h["udid"]); break
PY
}
P=$(device iOS); W=$([ -z "$NO_WATCH" ] && device watchOS); rm -f build/devices.json
[ -n "$P" ] || { echo "No iPhone found. Plug it in and unlock it."; exit 1; }
TEAM=${TEAM:-$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null | grep -oE 'teamID = "?[A-Z0-9]{10}' | grep -oE '[A-Z0-9]{10}$' | head -1)}
[ -n "$TEAM" ] || { echo "Xcode isn't signed in yet. Open Xcode, Settings, Apple Accounts."; exit 1; }
# A new number every time, the same for phone and watch, so that the phone can tell the Watch app inside it is newer than the one on the watch.
SIGN=(-allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM="$TEAM" CURRENT_PROJECT_VERSION=$(date +%y%m%d.%H%M))

# The watch goes first, so that it's on the list of devices the Watch app may run on.
[ -n "$W" ] && make ChalkWatch "platform=watchOS,id=$W" $SIGN
make Chalk "id=$P" $SIGN
xcrun devicectl device install app --device "$P" .build-phone/Build/Products/Release-iphoneos/Chalk.app 2>&1 | grep -E "bundleID|rror"
if [ -n "$W" ]; then xcrun devicectl device install app --device "$W" .build-phone/Build/Products/Release-watchos/ChalkWatch.app 2>&1 | grep -E "bundleID|rror"
elif [ -z "$NO_WATCH" ]; then echo "The watch can't be reached now. The phone may pass the new version on by itself. To be sure, run this again with the watch awake and unlocked."; fi
