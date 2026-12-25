#!/bin/zsh
# Opens each named screen in turn and puts pictures of them side by side.
# Usage: tools/shots.sh <output.png> "name:--arguments" ...   WAIT=<seconds before each picture>
cd "$(dirname "$0")/.." || exit 1
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}; P=${PHONE:-booted}; OUT=$1; shift
D=$(mktemp -d); list=()
for s in "$@"; do
  n=${s%%:*}; a=(${=s#*:})
  xcrun simctl launch --terminate-running-process "$P" local.chalk.phone $a > /dev/null
  sleep ${WAIT:-7}
  xcrun simctl io "$P" screenshot "$D/$n.png" > /dev/null 2>&1; list+=("$D/$n.png")
done
swift tools/side-by-side.swift "$OUT" $list
